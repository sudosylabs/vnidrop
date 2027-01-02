use std::{
    io::{self, Write},
    sync::{Arc, Mutex},
};

use data_encoding::HEXLOWER;
use iroh::SecretKey;

use crate::{
    persistence,
    secure_secret::{
        lock_profile, scope_store, CustodyCrashPoint, FaultInjectingSecretStore,
        ReferenceStoreFailure, SecretCustody, SecretKind, SecretMaterial, SecureSecretStore,
    },
    VnidropError,
};

#[derive(Clone, Default)]
struct CapturedOutput(Arc<Mutex<Vec<u8>>>);

struct CapturedWriter(CapturedOutput);

impl Write for CapturedWriter {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.0 .0.lock().unwrap().extend_from_slice(bytes);
        Ok(bytes.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

#[test]
fn a_profile_allows_only_one_protected_core_mutator() {
    let temp = tempfile::tempdir().unwrap();
    let first = lock_profile(temp.path()).unwrap();

    assert!(matches!(
        lock_profile(temp.path()),
        Err(VnidropError::SecureStorageUnavailable { reason })
            if reason.contains("already using this profile")
    ));

    drop(first);
    assert!(lock_profile(temp.path()).is_ok());
}

#[test]
fn profile_lock_maps_contention_not_generic_io_failures() {
    // Regression: Android's std File::try_lock returns Unsupported; lock_profile
    // must use flock and only treat WouldBlock as "already using this profile".
    let temp = tempfile::tempdir().unwrap();
    let held = lock_profile(temp.path()).unwrap();
    match lock_profile(temp.path()) {
        Err(VnidropError::SecureStorageUnavailable { reason }) => {
            assert!(
                reason.contains("already using this profile"),
                "unexpected reason: {reason}"
            );
        }
        Ok(_) => panic!("expected contended lock to fail"),
        Err(other) => panic!("expected SecureStorageUnavailable, got {other:?}"),
    }
    drop(held);
}

#[tokio::test]
async fn reconciliation_is_scoped_to_one_application_profile() {
    let root = tempfile::tempdir().unwrap();
    let first_dir = root.path().join("first");
    let second_dir = root.path().join("second");
    std::fs::create_dir_all(&first_dir).unwrap();
    std::fs::create_dir_all(&second_dir).unwrap();
    let shared_platform_store = Arc::new(FaultInjectingSecretStore::default());
    let first_store = scope_store(&first_dir, shared_platform_store.clone());
    let second_store = scope_store(&second_dir, shared_platform_store);
    let first_stores = persistence::open_all(&first_dir).await.unwrap();
    let second_stores = persistence::open_all(&second_dir).await.unwrap();
    let first = SecretCustody::new(first_stores.secrets.clone(), first_store.clone());
    let second = SecretCustody::new(second_stores.secrets.clone(), second_store.clone());
    let first_handle = first
        .protect(
            SecretKind::RelationshipGrant,
            SecretMaterial::new(vec![0x31; 32]).unwrap(),
            None,
        )
        .await
        .unwrap();
    let second_handle = second
        .protect(
            SecretKind::RelationshipGrant,
            SecretMaterial::new(vec![0x42; 32]).unwrap(),
            None,
        )
        .await
        .unwrap();

    drop(first);
    let (restarted, summary) = SecretCustody::start(first_stores.secrets.clone(), first_store)
        .await
        .unwrap();

    assert_eq!(summary.orphans_deleted, 0);
    assert_eq!(
        restarted.load(&first_handle).await.unwrap(),
        SecretMaterial::new(vec![0x31; 32]).unwrap()
    );
    assert_eq!(
        second.load(&second_handle).await.unwrap(),
        SecretMaterial::new(vec![0x42; 32]).unwrap()
    );
}

#[tokio::test]
async fn a_moved_profile_keeps_its_identity_and_grants() {
    // Regression: iOS moves the app data container on every reinstall and
    // update. Keychain names came from the container path, so the identity
    // looked missing and saved devices were disabled. `keep_scope_file: false`
    // is a profile created before the scope file existed.
    for keep_scope_file in [true, false] {
        let root = tempfile::tempdir().unwrap();
        let before = root.path().join("container-a");
        let after = root.path().join("container-b");
        std::fs::create_dir_all(&before).unwrap();
        let shared_platform_store = Arc::new(FaultInjectingSecretStore::default());
        let legacy_path = before.join("iroh.secret");

        let stores = persistence::open_all(&before).await.unwrap();
        let (custody, _) = SecretCustody::start(
            stores.secrets.clone(),
            scope_store(&before, shared_platform_store.clone()),
        )
        .await
        .unwrap();
        let identity = custody
            .initialize_endpoint_identity(&legacy_path)
            .await
            .unwrap();
        let grant = custody
            .protect(
                SecretKind::RelationshipGrant,
                SecretMaterial::new(vec![0x31; 32]).unwrap(),
                None,
            )
            .await
            .unwrap();
        drop(custody);
        stores.close().await;
        if !keep_scope_file {
            std::fs::remove_file(before.join("protected-secrets.scope")).unwrap();
        }
        std::fs::rename(&before, &after).unwrap();

        let stores = persistence::open_all(&after).await.unwrap();
        let (custody, summary) = SecretCustody::start(
            stores.secrets.clone(),
            scope_store(&after, shared_platform_store.clone()),
        )
        .await
        .unwrap();

        assert_eq!(summary.disabled, 0, "keep_scope_file: {keep_scope_file}");
        assert_eq!(
            summary.orphans_deleted, 0,
            "keep_scope_file: {keep_scope_file}"
        );
        assert_eq!(
            custody
                .initialize_endpoint_identity(&after.join("iroh.secret"))
                .await
                .unwrap(),
            identity
        );
        assert_eq!(
            custody.load(&grant).await.unwrap(),
            SecretMaterial::new(vec![0x31; 32]).unwrap()
        );
        drop(custody);
        stores.close().await;

        // The recovered scope is saved, so later starts need no search.
        let stores = persistence::open_all(&after).await.unwrap();
        let (custody, _) = SecretCustody::start(
            stores.secrets.clone(),
            scope_store(&after, shared_platform_store),
        )
        .await
        .unwrap();
        assert_eq!(
            custody.load(&grant).await.unwrap(),
            SecretMaterial::new(vec![0x31; 32]).unwrap()
        );
    }
}

#[tokio::test]
async fn custody_maps_reference_store_failures_to_typed_core_errors() {
    let temp = tempfile::tempdir().unwrap();
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let store = Arc::new(FaultInjectingSecretStore::default());
    let custody = SecretCustody::new(stores.secrets.clone(), store.clone());
    let secret = SecretMaterial::new(vec![0x5a; 32]).unwrap();
    let handle = custody
        .protect(SecretKind::RelationshipGrant, secret.clone(), None)
        .await
        .unwrap();

    assert_eq!(custody.load(&handle).await.unwrap(), secret);

    store.fail_with(Some(ReferenceStoreFailure::Locked));
    assert!(matches!(
        custody.load(&handle).await,
        Err(VnidropError::SecureStorageLocked { .. })
    ));

    store.fail_with(Some(ReferenceStoreFailure::Unavailable));
    assert!(matches!(
        custody.load(&handle).await,
        Err(VnidropError::SecureStorageUnavailable { .. })
    ));

    store.fail_with(None);
    store.remove_for_test(&handle);
    assert!(matches!(
        custody.load(&handle).await,
        Err(VnidropError::SecureStorageMissing { .. })
    ));

    let corrupted_handle = custody
        .protect(SecretKind::RelationshipGrant, secret, None)
        .await
        .unwrap();
    store.corrupt_for_test(&corrupted_handle);
    assert!(matches!(
        custody.load(&corrupted_handle).await,
        Err(VnidropError::SecureStorageCorrupted { .. })
    ));
}

#[tokio::test]
async fn reconciliation_repairs_staged_metadata_and_disables_unusable_secrets() {
    let temp = tempfile::tempdir().unwrap();
    let mut stores = persistence::open_all(temp.path()).await.unwrap();
    let store = Arc::new(FaultInjectingSecretStore::default());
    let custody = SecretCustody::new(stores.secrets.clone(), store.clone());

    custody.crash_once_at(CustodyCrashPoint::StoreWrite);
    assert!(custody
        .protect(
            SecretKind::PairingEligibility,
            SecretMaterial::new(vec![0x11; 32]).unwrap(),
            None,
        )
        .await
        .is_err());
    drop(custody);
    drop(stores);
    stores = persistence::open_all(temp.path()).await.unwrap();
    let (custody, summary) = SecretCustody::start(stores.secrets.clone(), store.clone())
        .await
        .unwrap();
    assert_eq!(summary.orphans_deleted, 1);
    assert_eq!(summary.staged_activated, 0);

    custody.crash_once_at(CustodyCrashPoint::MetadataStage);
    assert!(custody
        .protect(
            SecretKind::PairingEligibility,
            SecretMaterial::new(vec![0x22; 32]).unwrap(),
            None,
        )
        .await
        .is_err());
    let staged_handle = store.only_handle_for_test();
    drop(custody);
    drop(stores);
    stores = persistence::open_all(temp.path()).await.unwrap();
    let (custody, summary) = SecretCustody::start(stores.secrets.clone(), store.clone())
        .await
        .unwrap();
    assert_eq!(summary.staged_activated, 1);
    assert_eq!(
        custody.load(&staged_handle).await.unwrap(),
        SecretMaterial::new(vec![0x22; 32]).unwrap()
    );

    store.remove_for_test(&staged_handle);
    drop(custody);
    drop(stores);
    stores = persistence::open_all(temp.path()).await.unwrap();
    let (custody, summary) = SecretCustody::start(stores.secrets.clone(), store.clone())
        .await
        .unwrap();
    assert_eq!(summary.disabled, 1);
    assert!(matches!(
        custody.load(&staged_handle).await,
        Err(VnidropError::SecureStorageMissing { .. })
    ));

    let corrupted = custody
        .protect(
            SecretKind::RelationshipGrant,
            SecretMaterial::new(vec![0x33; 32]).unwrap(),
            None,
        )
        .await
        .unwrap();
    store.corrupt_for_test(&corrupted);
    drop(custody);
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let (custody, summary) = SecretCustody::start(stores.secrets.clone(), store.clone())
        .await
        .unwrap();
    assert_eq!(summary.disabled, 1);
    assert!(matches!(
        custody.load(&corrupted).await,
        Err(VnidropError::SecureStorageMissing { .. })
    ));
}

#[test]
fn custody_and_grant_material_zeroize_on_drop() {
    fn assert_zeroizes_on_drop<T: zeroize::ZeroizeOnDrop>() {}
    assert_zeroizes_on_drop::<SecretMaterial>();
    assert_zeroizes_on_drop::<crate::grant::GrantSecret>();
}

#[tokio::test]
async fn reconciliation_removes_disabled_metadata_only_after_store_deletion() {
    let temp = tempfile::tempdir().unwrap();
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let store = Arc::new(FaultInjectingSecretStore::default());
    let custody = SecretCustody::new(stores.secrets.clone(), store.clone());
    let handle = custody
        .protect(
            SecretKind::RelationshipGrant,
            SecretMaterial::new(vec![0x47; 32]).unwrap(),
            None,
        )
        .await
        .unwrap();

    store.fail_with(Some(ReferenceStoreFailure::Locked));
    assert!(matches!(
        custody.remove(&handle).await,
        Err(VnidropError::SecureStorageLocked { .. })
    ));
    assert!(matches!(
        custody.load(&handle).await,
        Err(VnidropError::SecureStorageUnavailable { .. })
    ));
    assert_eq!(store.stored_value_count_for_test(), 1);

    store.fail_with(None);
    custody.reconcile().await.unwrap();
    assert_eq!(store.stored_value_count_for_test(), 0);
    assert!(matches!(
        custody.load(&handle).await,
        Err(VnidropError::SecureStorageMissing { .. })
    ));
}

#[tokio::test]
async fn endpoint_migration_preserves_identity_across_crash_and_rejects_replacement() {
    let temp = tempfile::tempdir().unwrap();
    let legacy_path = temp.path().join("iroh.secret");
    let original = SecretKey::generate();
    std::fs::write(&legacy_path, HEXLOWER.encode(&original.to_bytes())).unwrap();
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let store = Arc::new(FaultInjectingSecretStore::default());
    let custody = SecretCustody::new(stores.secrets.clone(), store.clone());

    custody.crash_once_at(CustodyCrashPoint::MetadataActivation);
    assert!(custody
        .migrate_legacy_endpoint_identity(&legacy_path)
        .await
        .is_err());
    assert!(
        legacy_path.exists(),
        "legacy key must survive before activation"
    );

    drop(custody);
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let (custody, summary) = SecretCustody::start(stores.secrets.clone(), store.clone())
        .await
        .unwrap();
    assert_eq!(summary.staged_activated, 0);
    let handle = custody
        .migrate_legacy_endpoint_identity(&legacy_path)
        .await
        .unwrap();
    assert!(!legacy_path.exists());
    assert_eq!(
        custody.load(&handle).await.unwrap(),
        SecretMaterial::new(original.to_bytes().to_vec()).unwrap()
    );

    let replacement = SecretKey::generate();
    std::fs::write(&legacy_path, HEXLOWER.encode(&replacement.to_bytes())).unwrap();
    assert!(matches!(
        custody.migrate_legacy_endpoint_identity(&legacy_path).await,
        Err(VnidropError::SecureStorageCorrupted { .. })
    ));
    assert!(legacy_path.exists());
    assert_eq!(
        custody.load(&handle).await.unwrap(),
        SecretMaterial::new(original.to_bytes().to_vec()).unwrap()
    );

    let missing = temp.path().join("missing.secret");
    let empty_store = Arc::new(FaultInjectingSecretStore::default());
    let other_dir = temp.path().join("other");
    std::fs::create_dir(&other_dir).unwrap();
    let other_stores = persistence::open_all(&other_dir).await.unwrap();
    let empty_custody = SecretCustody::new(other_stores.secrets.clone(), empty_store);
    assert!(matches!(
        empty_custody
            .migrate_legacy_endpoint_identity(&missing)
            .await,
        Err(VnidropError::SecureStorageMissing { .. })
    ));
}

#[tokio::test]
async fn first_install_identity_is_protected_once_and_never_silently_replaced() {
    let temp = tempfile::tempdir().unwrap();
    let legacy_path = temp.path().join("iroh.secret");
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let store = Arc::new(FaultInjectingSecretStore::default());
    let (custody, _) = SecretCustody::start(stores.secrets.clone(), store.clone())
        .await
        .unwrap();

    let original = custody
        .initialize_endpoint_identity(&legacy_path)
        .await
        .unwrap();
    assert!(!legacy_path.exists());
    let handle = store.only_handle_for_test();
    drop(custody);

    let stores = persistence::open_all(temp.path()).await.unwrap();
    let (custody, _) = SecretCustody::start(stores.secrets.clone(), store.clone())
        .await
        .unwrap();
    assert_eq!(
        custody
            .initialize_endpoint_identity(&legacy_path)
            .await
            .unwrap(),
        original
    );

    store.remove_for_test(&handle);
    drop(custody);
    let stores = persistence::open_all(temp.path()).await.unwrap();
    assert!(matches!(
        SecretCustody::start(stores.secrets.clone(), store.clone()).await,
        Err(VnidropError::SecureStorageMissing { .. })
    ));
    assert!(store.list_handles().unwrap().is_empty());
}

#[tokio::test]
async fn concurrent_first_starts_converge_on_one_protected_endpoint_identity() {
    let temp = tempfile::tempdir().unwrap();
    let legacy_path = temp.path().join("iroh.secret");
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let store = Arc::new(FaultInjectingSecretStore::default());
    let first = SecretCustody::new(stores.secrets.clone(), store.clone());
    let second = SecretCustody::new(stores.secrets.clone(), store.clone());

    let (first_identity, second_identity) = tokio::join!(
        first.initialize_endpoint_identity(&legacy_path),
        second.initialize_endpoint_identity(&legacy_path),
    );

    assert_eq!(first_identity.unwrap(), second_identity.unwrap());
    assert_eq!(store.list_handles().unwrap().len(), 1);
}

#[tokio::test]
async fn protected_material_is_absent_from_database_and_diagnostics() {
    let temp = tempfile::tempdir().unwrap();
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let store = Arc::new(FaultInjectingSecretStore::default());
    let custody = SecretCustody::new(stores.secrets.clone(), store.clone());
    let raw = (0u8..32).map(|value| value + 1).collect::<Vec<_>>();
    let encoded = HEXLOWER.encode(&raw);
    let material = SecretMaterial::new(raw.clone()).unwrap();

    let handle = custody
        .protect(SecretKind::RelationshipGrant, material.clone(), None)
        .await
        .unwrap();

    assert!(handle
        .as_str()
        .starts_with("vnidrop/v1/relationship-grant/"));
    assert_eq!(format!("{material:?}"), "SecretMaterial(redacted)");
    store.corrupt_for_test(&handle);
    let error = custody.load(&handle).await.unwrap_err().to_string();
    assert!(!error.contains(&encoded));

    let captured = CapturedOutput::default();
    let writer_output = captured.clone();
    let subscriber = tracing_subscriber::fmt()
        .without_time()
        .with_writer(move || CapturedWriter(writer_output.clone()))
        .finish();
    let _subscriber = tracing::subscriber::set_default(subscriber);
    tracing::info!(material = ?material, error, "custody diagnostic");
    let diagnostics = String::from_utf8(captured.0.lock().unwrap().clone()).unwrap();
    assert!(!diagnostics.contains(&encoded));

    let repository = stores.invitation.clone();
    assert!(repository.list_events(None, 500).await.unwrap().is_empty());

    let mut persisted = Vec::new();
    for entry in std::fs::read_dir(temp.path()).unwrap() {
        let path = entry.unwrap().path();
        if path.is_file() {
            persisted.extend(std::fs::read(path).unwrap());
        }
    }
    assert!(!persisted.windows(raw.len()).any(|window| window == raw));
    assert!(!persisted
        .windows(encoded.len())
        .any(|window| window == encoded.as_bytes()));
}
