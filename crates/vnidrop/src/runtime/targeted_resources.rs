use std::{
    collections::{HashMap, HashSet},
    sync::{Arc, Mutex},
};

use futures::future::BoxFuture;
use iroh_blobs::store::fs::FsStore;
use tokio::sync::Mutex as TokioMutex;

use super::{targeted_tag_name, ActiveTransfer};
use crate::{
    access_policy::AccessPolicy,
    error::VnidropError,
    targeted_transfer::{TargetedTransferRow, TransferResources},
};

pub(super) struct LiveTransfers {
    pub(super) active: Arc<Mutex<HashMap<String, ActiveTransfer>>>,
    pub(super) hashes: Arc<TokioMutex<HashMap<String, HashSet<u64>>>>,
    pub(super) policy: Arc<AccessPolicy>,
    pub(super) store: FsStore,
}

impl TransferResources for LiveTransfers {
    fn revoke<'a>(&'a self, row: &'a TargetedTransferRow) -> BoxFuture<'a, ()> {
        Box::pin(async move {
            let cancel = self
                .active
                .lock()
                .expect("active_targeted_transfers")
                .get_mut(&row.id)
                .and_then(|active| active.cancel.take());
            if let Some(cancel) = cancel {
                let _ = cancel.send(());
            }
            self.policy.remove_transfer(row.protocol_transfer_id).await;
            self.hashes.lock().await.retain(|_, owners| {
                owners.remove(&row.protocol_transfer_id);
                !owners.is_empty()
            });
        })
    }

    fn release_payload<'a>(&'a self, id: &'a str) -> BoxFuture<'a, Result<(), VnidropError>> {
        Box::pin(async move {
            self.store
                .tags()
                .delete(targeted_tag_name(id))
                .await
                .map_err(VnidropError::transfer)?;
            Ok(())
        })
    }
}
