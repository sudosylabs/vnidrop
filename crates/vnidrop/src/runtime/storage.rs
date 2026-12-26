use std::{
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    time::Duration,
};

use iroh_blobs::store::{GcConfig, ProtectOutcome};

use anyhow::Result;

use super::CoreInner;
use crate::api::CoreStorageUsage;

/// Short mobile sessions rarely reach the old 30-minute first pass.
/// Let the blob store trace tags, including shared and partial collections.
/// A failed restoration cannot authorize an automatic sweep.
pub(super) fn cache_collection(restored: Arc<AtomicBool>) -> GcConfig {
    GcConfig {
        interval: Duration::from_secs(60),
        add_protected: Some(Arc::new(move |_| {
            let ready = restored.load(Ordering::Acquire);
            Box::pin(async move {
                if ready {
                    ProtectOutcome::Continue
                } else {
                    ProtectOutcome::Abort
                }
            })
        })),
    }
}

impl CoreInner {
    pub(super) async fn storage_usage(&self) -> Result<CoreStorageUsage> {
        let app_data_dir = self.app_data_dir.clone();
        tokio::task::spawn_blocking(move || scan_storage(&app_data_dir)).await?
    }
}

fn scan_storage(app_data_dir: &Path) -> Result<CoreStorageUsage> {
    let blob_store_bytes = directory_size(&app_data_dir.join("blobs"))?;
    let logs_bytes = directory_size(&app_data_dir.join("logs"))?;
    let previews_bytes = directory_size(&app_data_dir.join("ui").join("previews"))?;
    let database_bytes = [
        "vnidrop.sqlite3",
        "vnidrop.sqlite3-wal",
        "vnidrop.sqlite3-shm",
    ]
    .into_iter()
    .try_fold(0u64, |total, name| {
        Ok::<_, std::io::Error>(total.saturating_add(file_size(&app_data_dir.join(name))?))
    })?;
    let total = directory_size(app_data_dir)?;
    let classified = blob_store_bytes
        .saturating_add(logs_bytes)
        .saturating_add(previews_bytes)
        .saturating_add(database_bytes);
    Ok(CoreStorageUsage {
        blob_store_bytes,
        database_bytes,
        logs_bytes,
        previews_bytes,
        other_core_bytes: total.saturating_sub(classified),
    })
}

fn directory_size(path: &Path) -> Result<u64> {
    if !path.exists() {
        return Ok(0);
    }
    let mut total = 0u64;
    let mut pending = vec![PathBuf::from(path)];
    while let Some(directory) = pending.pop() {
        for entry in std::fs::read_dir(directory)? {
            let entry = entry?;
            let metadata = entry.metadata()?;
            if metadata.is_dir() {
                pending.push(entry.path());
            } else if metadata.is_file() {
                total = total.saturating_add(metadata.len());
            }
        }
    }
    Ok(total)
}

fn file_size(path: &Path) -> std::io::Result<u64> {
    match std::fs::metadata(path) {
        Ok(metadata) if metadata.is_file() => Ok(metadata.len()),
        Ok(_) => Ok(0),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(0),
        Err(error) => Err(error),
    }
}

#[tokio::test]
async fn collection_reclaims_an_orphan_but_preserves_a_pinned_member_across_restart() -> Result<()>
{
    use iroh_blobs::{
        format::collection::Collection,
        store::fs::{options::Options, FsStore},
    };
    let dir = tempfile::tempdir()?;
    let db = dir.path().join("blobs.db");
    let store = FsStore::load_with_opts(db.clone(), Options::new(dir.path())).await?;
    let orphan = store.blobs().add_slice(b"obsolete").temp_tag().await?;
    let member = store.blobs().add_slice(b"resumable").temp_tag().await?;
    let keep = member.hash();
    let remove = orphan.hash();
    let collection: Collection = [("one".to_owned(), keep)].into_iter().collect();
    let root = collection.store(&store).await?;
    store
        .tags()
        .set(super::targeted_tag_name("resume"), root.hash_and_format())
        .await?;
    drop((member, orphan, root));
    store.shutdown().await?;
    drop(store);
    let restored = Arc::new(AtomicBool::new(false));
    let mut options = Options::new(dir.path());
    let mut gc = cache_collection(restored.clone());
    assert!(gc.interval <= Duration::from_secs(60));
    assert!(matches!(
        gc.add_protected.as_ref().unwrap()(&mut Default::default()).await,
        ProtectOutcome::Abort
    ));
    gc.interval = Duration::from_millis(100);
    options.gc = Some(gc);
    let store = FsStore::load_with_opts(db, options).await?;
    assert!(store.blobs().has(remove).await?);
    restored.store(true, Ordering::Release);
    tokio::time::timeout(Duration::from_secs(5), async {
        while store.blobs().has(remove).await.unwrap() {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
    })
    .await?;
    assert!(store.blobs().has(keep).await?);
    store.shutdown().await?;
    Ok(())
}
