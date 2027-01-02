use std::path::Path;
#[cfg(unix)]
use std::{io::Read, os::fd::AsRawFd};

use crate::{
    api::{CoreLimits, ShareSource, SourceKind},
    filesystem::{
        collect_import_files, collect_import_files_with_limits, default_collection_name,
        path_to_string, percent_decode_file_url_path, validated_relative_string, AtomicOutputFile,
    },
};

#[test]
fn path_validation_rejects_unsafe_paths() {
    assert!(path_to_string(Path::new("../escape"), true).is_err());
    assert!(path_to_string(Path::new("/absolute"), true).is_err());
    #[cfg(unix)]
    assert!(validated_relative_string("bad\\name").is_err());
    assert!(validated_relative_string("").is_err());
}

#[cfg(windows)]
#[test]
fn windows_relative_paths_normalize_separators_and_reject_roots() {
    assert_eq!(
        validated_relative_string("folder\\file.txt").unwrap(),
        "folder/file.txt"
    );
    for path in [
        "C:\\file.txt",
        "C:file.txt",
        "\\\\server\\share\\file.txt",
        "folder\\..\\file.txt",
    ] {
        assert!(validated_relative_string(path).is_err(), "accepted {path}");
    }
}

#[test]
fn file_url_decodes_spaces() {
    assert_eq!(
        percent_decode_file_url_path("/tmp/My%20File.txt").unwrap(),
        "/tmp/My File.txt"
    );
}

#[cfg(unix)]
#[test]
fn file_descriptor_source_duplicates_and_streams() {
    let mut temp = tempfile::tempfile().unwrap();
    std::io::Write::write_all(&mut temp, b"fd-backed import").unwrap();
    std::io::Seek::rewind(&mut temp).unwrap();

    let files = collect_import_files(vec![ShareSource {
        kind: SourceKind::FileDescriptor,
        value: temp.as_raw_fd().to_string(),
        display_name: Some("from-fd.txt".to_string()),
        is_directory: false,
    }])
    .unwrap();

    let mut imported = files.into_iter().next().unwrap().source.open(None).unwrap();
    let mut content = String::new();
    imported.read_to_string(&mut content).unwrap();
    assert_eq!(content, "fd-backed import");
}

#[cfg(unix)]
#[test]
fn file_descriptor_source_rejects_invalid_values() {
    for value in ["not-an-fd", "-1"] {
        assert!(collect_import_files(vec![ShareSource {
            kind: SourceKind::FileDescriptor,
            value: value.to_string(),
            display_name: Some("from-fd.txt".to_string()),
            is_directory: false,
        }])
        .is_err());
    }
}

#[cfg(unix)]
#[test]
fn file_descriptor_source_rejects_directory_fds() {
    let temp = tempfile::tempdir().unwrap();
    let dir = std::fs::File::open(temp.path()).unwrap();
    use std::os::fd::AsRawFd;
    let error = collect_import_files(vec![ShareSource {
        kind: SourceKind::FileDescriptor,
        value: dir.as_raw_fd().to_string(),
        display_name: Some("folder".to_string()),
        is_directory: false,
    }])
    .unwrap_err()
    .to_string();
    assert!(
        error.contains("regular file"),
        "directory fd must be rejected: {error}"
    );
}

#[test]
fn android_content_uri_must_be_opened_by_platform_code() {
    let error = collect_import_files(vec![ShareSource {
        kind: SourceKind::AndroidContentUri,
        value: "content://media/item".to_string(),
        display_name: Some("from-uri.txt".to_string()),
        is_directory: false,
    }])
    .unwrap_err()
    .to_string();
    assert!(error.contains("ParcelFileDescriptor"));
}

#[test]
fn rejects_two_source_files_with_the_same_destination_name() {
    let temp = tempfile::tempdir().unwrap();
    let mut sources = Vec::new();
    for folder in ["first", "second"] {
        let parent = temp.path().join(folder);
        std::fs::create_dir(&parent).unwrap();
        let path = parent.join("report.txt");
        std::fs::write(&path, folder).unwrap();
        sources.push(ShareSource {
            kind: SourceKind::Path,
            value: path.to_str().unwrap().to_string(),
            display_name: None,
            is_directory: false,
        });
    }

    let error = collect_import_files(sources).unwrap_err();
    assert!(matches!(
        error.downcast_ref::<crate::error::VnidropError>(),
        Some(crate::error::VnidropError::InvalidInput { .. })
    ));
}

#[test]
fn directory_sources_preserve_safe_relative_names() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("picked");
    std::fs::create_dir_all(root.join("nested")).unwrap();
    std::fs::write(root.join("nested").join("a.txt"), b"a").unwrap();
    std::fs::write(root.join("b.txt"), b"b").unwrap();

    let mut files = collect_import_files(vec![ShareSource {
        kind: SourceKind::Path,
        value: root.to_string_lossy().to_string(),
        display_name: Some("Album".to_string()),
        is_directory: true,
    }])
    .unwrap();
    files.sort_by(|a, b| a.collection_name.cmp(&b.collection_name));

    assert_eq!(default_collection_name(&files), "Album");
    assert_eq!(files[0].collection_name, "Album/b.txt");
    assert_eq!(files[1].collection_name, "Album/nested/a.txt");
}

#[test]
fn atomic_output_takes_a_numbered_name_instead_of_overwriting() {
    let output = tempfile::tempdir().unwrap();
    for (content, expected) in [
        (&b"first"[..], "nested/file.txt"),
        (&b"second"[..], "nested/file 2.txt"),
        (&b"third"[..], "nested/file 3.txt"),
    ] {
        let (pending, mut file) =
            AtomicOutputFile::create(output.path(), "nested/file.txt").unwrap();
        std::io::Write::write_all(&mut file, content).unwrap();
        drop(file);
        assert_eq!(pending.commit().unwrap(), output.path().join(expected));
    }

    assert_eq!(
        std::fs::read(output.path().join("nested/file.txt")).unwrap(),
        b"first"
    );
    assert_eq!(
        std::fs::read(output.path().join("nested/file 2.txt")).unwrap(),
        b"second"
    );
}

#[test]
fn atomic_output_fails_once_every_numbered_name_is_taken() {
    let output = tempfile::tempdir().unwrap();
    std::fs::write(output.path().join("full.txt"), b"held").unwrap();
    for attempt in 2..=1000 {
        std::fs::write(output.path().join(format!("full {attempt}.txt")), b"held").unwrap();
    }

    let (pending, file) = AtomicOutputFile::create(output.path(), "full.txt").unwrap();
    drop(file);
    let error = pending.commit().unwrap_err();

    assert!(error
        .downcast_ref::<std::io::Error>()
        .is_some_and(|error| error.kind() == std::io::ErrorKind::AlreadyExists));
    assert!(!output.path().join("full 1001.txt").exists());
}

#[test]
fn numbered_output_names_keep_the_extension() {
    use crate::filesystem::numbered_output_path;
    use std::path::Path;

    let cases = [
        ("dir/photo.jpg", 1, "dir/photo.jpg"),
        ("dir/photo.jpg", 2, "dir/photo 2.jpg"),
        ("README", 3, "README 3"),
        ("archive.tar.gz", 2, "archive.tar 2.gz"),
        (".env", 2, ".env 2"),
    ];
    for (path, attempt, expected) in cases {
        assert_eq!(
            numbered_output_path(Path::new(path), attempt),
            Path::new(expected)
        );
    }
}

#[test]
fn atomic_output_commit_does_not_clobber_existing_peer() {
    let output = tempfile::tempdir().unwrap();
    let target = output.path().join("peer.txt");
    std::fs::write(&target, b"original").unwrap();

    let (pending, mut file) = AtomicOutputFile::create(output.path(), "other.txt").unwrap();
    std::io::Write::write_all(&mut file, b"new").unwrap();
    drop(file);
    pending.commit().unwrap();

    // Existing peer must stay intact while a different file commits.
    assert_eq!(std::fs::read(&target).unwrap(), b"original");
    assert_eq!(
        std::fs::read(output.path().join("other.txt")).unwrap(),
        b"new"
    );
}

#[test]
fn dropped_atomic_output_removes_partial_file() {
    let output = tempfile::tempdir().unwrap();
    let (pending, mut file) = AtomicOutputFile::create(output.path(), "partial.txt").unwrap();
    std::io::Write::write_all(&mut file, b"partial").unwrap();
    drop(file);
    drop(pending);

    assert!(!output.path().join("partial.txt").exists());
    assert!(std::fs::read_dir(output.path()).unwrap().all(|entry| !entry
        .unwrap()
        .file_name()
        .to_string_lossy()
        .contains(".part")));
}

#[cfg(unix)]
#[test]
fn atomic_output_rejects_symlinked_parent() {
    use std::os::unix::fs::symlink;

    let output = tempfile::tempdir().unwrap();
    let outside = tempfile::tempdir().unwrap();
    symlink(outside.path(), output.path().join("link")).unwrap();

    assert!(AtomicOutputFile::create(output.path(), "link/nested/escape.txt").is_err());
    assert!(!outside.path().join("nested").exists());
}

#[cfg(unix)]
#[test]
fn atomic_output_never_replaces_symlink_destination() {
    use std::os::unix::fs::symlink;

    let output = tempfile::tempdir().unwrap();
    let outside = tempfile::NamedTempFile::new().unwrap();
    std::fs::write(outside.path(), b"outside").unwrap();
    symlink(outside.path(), output.path().join("target.txt")).unwrap();

    let (pending, mut file) = AtomicOutputFile::create(output.path(), "target.txt").unwrap();
    std::io::Write::write_all(&mut file, b"received").unwrap();
    drop(file);

    assert_eq!(
        pending.commit().unwrap(),
        output.path().join("target 2.txt")
    );
    assert_eq!(std::fs::read(outside.path()).unwrap(), b"outside");
    assert!(std::fs::symlink_metadata(output.path().join("target.txt"))
        .unwrap()
        .file_type()
        .is_symlink());
}

#[test]
fn output_preserves_long_names_and_unowned_partial_files() {
    let output = tempfile::tempdir().unwrap();
    let unrelated = output.path().join(".file.vnidrop-old.part");
    std::fs::write(&unrelated, b"user data").unwrap();
    let name = "a".repeat(224);
    let (output_file, mut stream) = AtomicOutputFile::create(output.path(), &name).unwrap();
    std::io::Write::write_all(&mut stream, b"payload").unwrap();
    drop(stream);
    output_file.commit().unwrap();
    assert_eq!(std::fs::read(&unrelated).unwrap(), b"user data");
    assert_eq!(std::fs::read(output.path().join(name)).unwrap(), b"payload");
}

#[test]
fn receive_staging_reclaims_only_unlocked_owned_payloads() {
    use crate::output_staging::{inspect_or_reclaim, OutputStaging};

    let profile = tempfile::tempdir().unwrap();
    let output = tempfile::tempdir().unwrap();
    let output_dir = output.path().canonicalize().unwrap();
    let (staging, mut file) = OutputStaging::create(&output_dir, Some(profile.path())).unwrap();
    std::io::Write::write_all(&mut file, b"owned").unwrap();
    let owned_directory = staging.path.parent().unwrap().to_path_buf();
    let unrelated = output_dir.join(".file.vnidrop-ignored.part");
    std::fs::write(&unrelated, b"user data").unwrap();
    assert_eq!(inspect_or_reclaim(profile.path(), true).unwrap(), 0);
    drop(file);
    drop(staging);

    let id = uuid::Uuid::new_v4();
    let nonce = uuid::Uuid::new_v4().to_string();
    let stale = output_dir.join(format!(".vnidrop-{id}"));
    std::fs::create_dir(&stale).unwrap();
    std::fs::write(stale.join("owner"), &nonce).unwrap();
    std::fs::write(stale.join("payload"), b"owned").unwrap();
    let record = profile.path().join("receive-staging").join(id.to_string());
    std::fs::write(&record, serde_json::to_vec(&(&stale, &nonce)).unwrap()).unwrap();

    assert_eq!(inspect_or_reclaim(profile.path(), false).unwrap(), 5);
    assert_eq!(inspect_or_reclaim(profile.path(), true).unwrap(), 5);
    assert_eq!(inspect_or_reclaim(profile.path(), true).unwrap(), 0);
    assert_eq!(std::fs::read(&unrelated).unwrap(), b"user data");
    assert!(!owned_directory.exists());
    assert!(!stale.exists());
    assert!(!record.exists());
}

#[test]
fn exclusive_rename_preserves_a_concurrently_created_destination() {
    let root = tempfile::tempdir().unwrap();
    let from = root.path().join("from");
    let to = root.path().join("to");
    std::fs::write(&from, b"replacement").unwrap();
    std::fs::write(&to, b"existing").unwrap();
    assert!(crate::filesystem::rename_no_replace(&from, &to).is_err());
    assert_eq!(std::fs::read(&from).unwrap(), b"replacement");
    assert_eq!(std::fs::read(&to).unwrap(), b"existing");
}

#[cfg(unix)]
#[test]
fn published_output_verification_accepts_bounded_stream_descriptors() {
    use std::{io::Write, net::Shutdown, os::fd::IntoRawFd, os::unix::net::UnixStream};

    for data in [
        b"payload".as_slice(),
        b"payload-with-extra-bytes".as_slice(),
    ] {
        let (mut sender, receiver) = UnixStream::pair().unwrap();
        sender.write_all(data).unwrap();
        sender.shutdown(Shutdown::Write).unwrap();
        assert_eq!(
            crate::filesystem::verify_owned_descriptor(
                receiver.into_raw_fd(),
                iroh_blobs::Hash::new(b"payload"),
                7,
                std::time::Duration::from_secs(1),
            )
            .unwrap(),
            data == b"payload",
        );
    }
    let (mut sender, receiver) = UnixStream::pair().unwrap();
    sender.write_all(b"payload").unwrap();
    let error = crate::filesystem::verify_owned_descriptor(
        receiver.into_raw_fd(),
        iroh_blobs::Hash::new(b"payload"),
        7,
        std::time::Duration::from_millis(20),
    )
    .unwrap_err();
    assert_eq!(error.kind(), std::io::ErrorKind::TimedOut);
}

#[test]
fn import_collection_limits_are_enforced_before_streaming() {
    let temp = tempfile::tempdir().unwrap();
    std::fs::write(temp.path().join("one.txt"), b"one").unwrap();
    std::fs::write(temp.path().join("two.txt"), b"two").unwrap();
    let source = ShareSource {
        kind: SourceKind::Path,
        value: temp.path().to_string_lossy().to_string(),
        display_name: Some("folder".to_string()),
        is_directory: true,
    };

    let file_limits = CoreLimits {
        max_collection_files: 1,
        ..CoreLimits::default()
    };
    assert!(collect_import_files_with_limits(vec![source.clone()], &file_limits).is_err());

    let size_limits = CoreLimits {
        max_collection_files: 10,
        max_total_bytes: 5,
        ..CoreLimits::default()
    };
    assert!(collect_import_files_with_limits(vec![source], &size_limits).is_err());

    let path_limits = CoreLimits {
        max_path_bytes: 4,
        ..CoreLimits::default()
    };
    let file = temp.path().join("long-name.txt");
    std::fs::write(&file, b"x").unwrap();
    assert!(collect_import_files_with_limits(
        vec![ShareSource {
            kind: SourceKind::Path,
            value: file.to_string_lossy().to_string(),
            display_name: Some("long-name.txt".to_string()),
            is_directory: false,
        }],
        &path_limits,
    )
    .is_err());
}

#[test]
fn generated_relative_paths_never_accept_traversal_components() {
    for prefix in ["", "folder/", "a/b/"] {
        for traversal in ["..", "../escape", "..\\escape"] {
            let candidate = format!("{prefix}{traversal}");
            assert!(
                validated_relative_string(&candidate).is_err(),
                "{candidate}"
            );
        }
    }
    assert!(validated_relative_string(".").is_err());
    assert!(validated_relative_string("/absolute").is_err());
}

#[cfg(unix)]
#[test]
fn one_tree_can_exceed_the_picker_limit_without_opening_all_documents() {
    use std::{
        os::fd::IntoRawFd,
        sync::atomic::{AtomicUsize, Ordering},
    };
    struct Documents(AtomicUsize);
    impl crate::AndroidDocuments for Documents {
        fn open_file(&self, _: String) -> Result<i32, crate::VnidropError> {
            self.0.fetch_add(1, Ordering::SeqCst);
            Ok(tempfile::tempfile().unwrap().into_raw_fd())
        }
    }
    let documents = Documents(AtomicUsize::new(0));
    let collect = |limit| {
        crate::filesystem::collect_import_files_with_cancellation(
            (0..129)
                .map(|i| ShareSource {
                    kind: SourceKind::AndroidContentUri,
                    value: format!("content://doc/{i}"),
                    display_name: Some(format!("Folder/item{i}")),
                    is_directory: false,
                })
                .collect(),
            &CoreLimits {
                max_sources: 1,
                max_collection_files: limit,
                ..Default::default()
            },
            Some(&documents),
            &|| Ok(()),
        )
    };
    assert!(collect(128).is_err());
    let mut files = collect(129).unwrap();
    assert_eq!(files.len(), 129);
    assert_eq!(documents.0.load(Ordering::SeqCst), 0);
    let last = files.pop().unwrap();
    assert_eq!(last.collection_name, "Folder/item128");
    last.source.open(Some(&documents)).unwrap();
    assert_eq!(documents.0.load(Ordering::SeqCst), 1);
}

#[tokio::test]
async fn destination_check_leaves_no_files_and_preserves_existing_content() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("owned");
    std::fs::write(&path, b"preserve").unwrap();
    crate::filesystem::prepare_destination(dir.path())
        .await
        .unwrap();
    assert!(crate::filesystem::prepare_destination(&path).await.is_err());
    assert_eq!(std::fs::read(path).unwrap(), b"preserve");
    assert_eq!(dir.path().read_dir().unwrap().count(), 1);
}

#[cfg(unix)]
#[test]
fn directory_import_does_not_silently_drop_links() {
    let dir = tempfile::tempdir().unwrap();
    std::fs::write(dir.path().join("ordinary"), b"keep").unwrap();
    std::os::unix::fs::symlink("ordinary", dir.path().join("alias")).unwrap();
    let error = collect_import_files(vec![ShareSource {
        kind: SourceKind::Path,
        value: dir.path().to_string_lossy().into_owned(),
        display_name: None,
        is_directory: true,
    }])
    .unwrap_err();
    assert!(error.to_string().contains("unsupported entry"));
}

#[tokio::test]
async fn failed_writer_reports_storage_error_after_channel_closes() {
    use crate::filesystem::{wait_for_writer, write_stream_to_blocking_writer};
    use std::io::{self, Write};
    struct Full;
    impl Write for Full {
        fn write(&mut self, _: &[u8]) -> io::Result<usize> {
            Err(io::Error::from(io::ErrorKind::StorageFull))
        }
        fn flush(&mut self) -> io::Result<()> {
            Ok(())
        }
    }
    let (tx, rx) = async_channel::bounded(1);
    let writer = std::thread::spawn(move || write_stream_to_blocking_writer(Full, rx));
    tx.send(bytes::Bytes::from_static(b"payload"))
        .await
        .unwrap();
    tx.closed().await;
    assert!(tx.send(bytes::Bytes::new()).await.is_err());
    let result = wait_for_writer(writer).await.unwrap();
    assert!(matches!(result, Err(error) if error.kind() == io::ErrorKind::StorageFull));
}

#[test]
fn windows_destination_validation_catches_reserved_components() {
    use crate::filesystem::validate_windows_destination;
    for name in [
        "aux.dat",
        "ok/cOn.txt",
        "NUL .pdf",
        "x:stream",
        "COM1",
        "LPT².log",
        "x?",
        "a./b",
        "foo ",
    ] {
        assert!(validate_windows_destination(name).is_err(), "{name}");
    }
    for name in [
        "AUXILIARY",
        "COM10",
        "report 2026.pdf",
        "ok/name.txt",
        "LPT",
    ] {
        validate_windows_destination(name).unwrap();
    }
}
