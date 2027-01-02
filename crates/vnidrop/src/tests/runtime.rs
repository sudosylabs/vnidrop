use std::{sync::Arc, time::Duration};

use data_encoding::HEXLOWER;
use iroh::SecretKey;
use iroh_blobs::{
    provider::{
        events::{RequestUpdate, TransferCompleted},
        TransferStats,
    },
    Hash,
};

use crate::{
    invitation::{PendingDeliveryReceiptInsert, Repository, TransferUpsert},
    runtime::{consume_request_updates, CoreInner, IdentityMode, RequestStreamOutcome},
    secure_secret::{
        install_platform_secret_store_for_test, lock_profile, FaultInjectingSecretStore,
    },
    transfer_state::{TransferDirection, TransferStatus},
    CoreEvent, CoreEventSink, CoreLimits, CoreRelayMode, VnidropCore, VnidropError,
};

struct TestSink;

impl CoreEventSink for TestSink {
    fn on_event(&self, _event: CoreEvent) {}
}

fn install_protected_test_store(path: &std::path::Path) {
    let canonical = std::fs::canonicalize(path).unwrap();
    install_platform_secret_store_for_test(
        &canonical,
        Arc::new(FaultInjectingSecretStore::default()),
    );
}

#[test]
fn provider_request_stream_distinguishes_success_from_silent_abort() {
    let runtime = tokio::runtime::Runtime::new().unwrap();
    runtime.block_on(async {
        let (completed_tx, completed_rx) = irpc::channel::mpsc::channel(1);
        completed_tx
            .send(RequestUpdate::Completed(TransferCompleted {
                stats: Box::new(TransferStats {
                    payload_bytes_sent: 5,
                    other_bytes_sent: 0,
                    other_bytes_read: 0,
                    duration: Duration::ZERO,
                }),
            }))
            .await
            .unwrap();
        drop(completed_tx);
        assert_eq!(
            consume_request_updates(completed_rx, |_| {}).await,
            RequestStreamOutcome::TerminalUpdateReceived
        );

        let (aborted_tx, aborted_rx) = irpc::channel::mpsc::channel::<RequestUpdate>(1);
        drop(aborted_tx);
        assert_eq!(
            consume_request_updates(aborted_rx, |_| {}).await,
            RequestStreamOutcome::Aborted
        );
    });
}

#[test]
fn initializes_and_reports_endpoint() {
    let temp = tempfile::tempdir().unwrap();
    install_protected_test_store(temp.path());
    let core = VnidropCore::initialize(
        temp.path().to_string_lossy().to_string(),
        Arc::new(TestSink),
    )
    .unwrap();

    assert!(!core.status().endpoint_id.is_empty());
    core.shutdown();
}

#[test]
fn all_standard_constructors_migrate_and_restart_one_protected_identity() {
    let temp = tempfile::tempdir().unwrap();
    let canonical = std::fs::canonicalize(temp.path()).unwrap();
    let store = Arc::new(FaultInjectingSecretStore::default());
    install_platform_secret_store_for_test(&canonical, store);
    let original = SecretKey::generate();
    let legacy = temp.path().join("iroh.secret");
    std::fs::write(&legacy, HEXLOWER.encode(&original.to_bytes())).unwrap();
    let path = temp.path().to_string_lossy().into_owned();
    let network = || crate::CoreNetworkConfig {
        mode: CoreRelayMode::LocalOnly,
        relay_urls: Vec::new(),
    };

    type Constructor = Box<dyn FnOnce() -> Result<Arc<VnidropCore>, VnidropError>>;
    let constructors: Vec<Constructor> = vec![
        Box::new({
            let path = path.clone();
            move || VnidropCore::initialize(path, Arc::new(TestSink))
        }),
        Box::new({
            let path = path.clone();
            move || {
                VnidropCore::initialize_with_limits(path, Arc::new(TestSink), CoreLimits::default())
            }
        }),
        Box::new({
            let path = path.clone();
            move || VnidropCore::initialize_with_network_config(path, Arc::new(TestSink), network())
        }),
        Box::new(move || {
            VnidropCore::initialize_with_limits_and_network_config(
                path.clone(),
                Arc::new(TestSink),
                CoreLimits::default(),
                network(),
            )
        }),
    ];
    for constructor in constructors {
        let core = constructor().unwrap();
        assert_eq!(core.status().endpoint_id, original.public().to_string());
        assert!(!legacy.exists());
        core.shutdown();
        drop(core);
    }
}

#[tokio::test]
async fn protected_runtime_restart_preserves_identity_without_plaintext_fallback() {
    let temp = tempfile::tempdir().unwrap();
    let store = Arc::new(FaultInjectingSecretStore::default());
    let first = CoreInner::start(
        temp.path().to_path_buf(),
        Arc::new(TestSink),
        CoreLimits::default(),
        CoreRelayMode::LocalOnly,
        Vec::new(),
        IdentityMode::Protected {
            store: store.clone(),
            profile_lock: lock_profile(temp.path()).unwrap(),
            test_loopback: true,
        },
    )
    .await
    .unwrap();
    let endpoint_id = first.endpoint.id();
    first.shutdown().await;
    drop(first);

    let occupied = std::net::UdpSocket::bind("0.0.0.0:0").unwrap();
    let port = occupied.local_addr().unwrap().port();
    std::fs::write(temp.path().join("direct-port"), port.to_string()).unwrap();
    let restarted = CoreInner::start(
        temp.path().to_path_buf(),
        Arc::new(TestSink),
        CoreLimits::default(),
        CoreRelayMode::LocalOnly,
        Vec::new(),
        IdentityMode::Protected {
            store,
            profile_lock: lock_profile(temp.path()).unwrap(),
            test_loopback: true,
        },
    )
    .await
    .unwrap();

    assert_eq!(restarted.endpoint.id(), endpoint_id);
    assert!(!restarted
        .endpoint
        .bound_sockets()
        .iter()
        .any(|addr| addr.is_ipv4() && addr.port() == port));
    assert!(!temp.path().join("iroh.secret").exists());
    restarted.shutdown().await;
}

#[test]
fn invalid_receive_ticket_is_typed_and_persisted_as_event() {
    let temp = tempfile::tempdir().unwrap();
    install_protected_test_store(temp.path());
    let core = VnidropCore::initialize(
        temp.path().to_string_lossy().to_string(),
        Arc::new(TestSink),
    )
    .unwrap();

    let error = core
        .receive(
            "not-a-ticket".to_string(),
            temp.path().to_string_lossy().to_string(),
            None,
        )
        .unwrap_err();
    assert!(matches!(error, VnidropError::Ticket { .. }));

    let events = core.list_events(None).unwrap();
    assert!(events
        .iter()
        .any(|event| event.phase == "error" && event.kind == "invalid-ticket"));
    core.shutdown();
}

#[test]
fn startup_recovers_interrupted_transfer_and_persists_event() {
    let temp = tempfile::tempdir().unwrap();
    install_protected_test_store(temp.path());
    let preparation_runtime = tokio::runtime::Runtime::new().unwrap();
    preparation_runtime.block_on(async {
        let repository = Repository::open(temp.path()).await.unwrap();
        repository
            .insert_transfer(TransferUpsert {
                transfer_id: 91,
                peer_id: None,
                direction: TransferDirection::Receive,
                status: TransferStatus::Receiving,
                transfer_name: Some("interrupted"),
                sender_name: None,
                content_hash: Some("hash"),
                ticket: None,
                file_count: 1,
                total_size: 5,
                access_mode: "approval_required",
            })
            .await
            .unwrap();
    });
    drop(preparation_runtime);

    let core = VnidropCore::initialize(
        temp.path().to_string_lossy().to_string(),
        Arc::new(TestSink),
    )
    .unwrap();
    let transfer = core
        .list_transfers()
        .unwrap()
        .into_iter()
        .find(|transfer| transfer.transfer_id == 91)
        .unwrap();
    assert_eq!(transfer.status, "failed");

    let events = core.list_events(Some(91)).unwrap();
    assert!(events.iter().any(|event| {
        event.phase == "recovery"
            && event.kind == "interrupted-transfer-failed"
            && event.data_json.contains("receiving")
    }));
    core.shutdown();
}

#[test]
fn startup_processes_persisted_delivery_receipts() {
    let temp = tempfile::tempdir().unwrap();
    install_protected_test_store(temp.path());
    let preparation_runtime = tokio::runtime::Runtime::new().unwrap();
    preparation_runtime.block_on(async {
        let repository = Repository::open(temp.path()).await.unwrap();
        for (id, request) in [(94, "request-94"), (95, "request-95")] {
            repository
                .start_receive(TransferUpsert {
                    transfer_id: id,
                    peer_id: None,
                    direction: TransferDirection::Receive,
                    status: TransferStatus::Receiving,
                    transfer_name: Some("completed receive"),
                    sender_name: None,
                    content_hash: Some("hash"),
                    ticket: None,
                    file_count: 1,
                    total_size: 5,
                    access_mode: "approval_required",
                })
                .await
                .unwrap();
            repository
                .complete_receive_with_pending_receipt(PendingDeliveryReceiptInsert {
                    local_transfer_id: id,
                    sender_blob_ticket: "invalid-ticket",
                    request_id: request,
                    sender_transfer_id: 49,
                    token: "receipt-token",
                    failure_reason: None,
                })
                .await
                .unwrap();
        }
        let options =
            sqlx::sqlite::SqliteConnectOptions::new().filename(temp.path().join("vnidrop.sqlite3"));
        let pool = sqlx::SqlitePool::connect_with(options).await.unwrap();
        sqlx::query(
            "UPDATE pending_delivery_receipts SET created_at = 0 WHERE request_id = 'request-95'",
        )
        .execute(&pool)
        .await
        .unwrap();
    });
    drop(preparation_runtime);

    let core = VnidropCore::initialize(
        temp.path().to_string_lossy().to_string(),
        Arc::new(TestSink),
    )
    .unwrap();
    let started = std::time::Instant::now();
    loop {
        let processed = core.list_events(Some(94)).unwrap().iter().any(|event| {
            event.phase == "delivery"
                && event.kind == "receipt-rejected"
                && event.data_json.contains("invalid-sender-ticket")
        });
        let expired = core
            .list_events(Some(95))
            .unwrap()
            .iter()
            .any(|event| event.phase == "delivery" && event.kind == "receipt-expired");
        if processed && expired {
            break;
        }
        assert!(
            started.elapsed() < std::time::Duration::from_secs(2),
            "startup did not process the persisted delivery receipt"
        );
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
    assert!(core
        .list_transfers()
        .unwrap()
        .iter()
        .any(|transfer| transfer.transfer_id == 95 && transfer.status == "done"));
    core.shutdown();
    tokio::runtime::Runtime::new().unwrap().block_on(async {
        let repository = Repository::open(temp.path()).await.unwrap();
        assert!(repository
            .list_pending_delivery_receipts()
            .await
            .unwrap()
            .is_empty());
    });
}

#[test]
fn startup_fails_persisted_share_when_root_blob_is_missing() {
    let temp = tempfile::tempdir().unwrap();
    install_protected_test_store(temp.path());
    let preparation_runtime = tokio::runtime::Runtime::new().unwrap();
    preparation_runtime.block_on(async {
        let repository = Repository::open(temp.path()).await.unwrap();
        let missing_hash = Hash::new([42; 32]).to_string();
        repository
            .insert_transfer(TransferUpsert {
                transfer_id: 92,
                peer_id: None,
                direction: TransferDirection::Send,
                status: TransferStatus::Sharing,
                transfer_name: Some("missing blob"),
                sender_name: None,
                content_hash: Some(&missing_hash),
                ticket: Some("ticket"),
                file_count: 1,
                total_size: 5,
                access_mode: "approval_required",
            })
            .await
            .unwrap();
    });
    drop(preparation_runtime);

    let core = VnidropCore::initialize(
        temp.path().to_string_lossy().to_string(),
        Arc::new(TestSink),
    )
    .unwrap();
    let transfer = core
        .list_transfers()
        .unwrap()
        .into_iter()
        .find(|transfer| transfer.transfer_id == 92)
        .unwrap();
    assert_eq!(transfer.status, "failed");
    assert_eq!(core.status().active_shares, 0);
    assert!(core.list_events(Some(92)).unwrap().iter().any(|event| {
        event.phase == "recovery" && event.kind == "share-root-missing-or-corrupt"
    }));
    core.shutdown();
}
