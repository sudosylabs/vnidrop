use std::{path::Path, sync::Arc};

use iroh::{endpoint::presets, protocol::Router, Endpoint};

use crate::{
    access_policy::AccessPolicy,
    api::{CoreEvent, CoreEventSink, DevicePlatform, TransferAccessMode, TransferMetadata},
    approval::ApprovalService,
    event_hub::EventHub,
    handshake::{
        legacy_request_for_test, HandshakeResponse, HandshakeService, LegacyHandshakeResponse,
        LegacyRequestTransfer,
    },
    invitation::{Repository, TransferUpsert},
    persistence,
    transfer_state::{TransferDirection, TransferStatus},
};

#[test]
fn malformed_handshake_response_is_rejected() {
    for payload in [
        r#"{"Approved":{"token":7,"expires_at":"later"}}"#,
        r#"{"Denied":{}}"#,
        r#"{"Unknown":{"reason":"no"}}"#,
        "not-json",
    ] {
        assert!(serde_json::from_str::<HandshakeResponse>(payload).is_err());
    }
}

struct DiscardSink;

impl CoreEventSink for DiscardSink {
    fn on_event(&self, _event: CoreEvent) {}
}

const TRANSFER_ID: u64 = 42;
const TRANSFER_HASH: &str = "hash";

/// A sender with one public share, reporting itself as a Mac.
async fn public_sender(path: &Path) -> (ApprovalService, Repository, Arc<EventHub>) {
    let stores = persistence::open_all(path).await.unwrap();
    let hub = Arc::new(EventHub::start(
        stores.invitation.clone(),
        Arc::new(DiscardSink),
        64,
        100,
    ));
    let policy = AccessPolicy::new([]);
    policy
        .set_mode(TRANSFER_ID, TransferAccessMode::Public)
        .await;
    stores
        .invitation
        .insert_transfer(TransferUpsert {
            transfer_id: TRANSFER_ID,
            peer_id: None,
            direction: TransferDirection::Send,
            status: TransferStatus::Sharing,
            transfer_name: Some("demo"),
            sender_name: None,
            content_hash: Some(TRANSFER_HASH),
            ticket: None,
            file_count: 1,
            total_size: 12,
            access_mode: "public",
        })
        .await
        .unwrap();
    let approval = ApprovalService::new(
        stores.invitation.clone(),
        stores.blocked.clone(),
        hub.clone(),
        policy,
        5,
        1_024,
        None,
    );
    approval.local_platform().set(DevicePlatform::Macos);
    (approval, stores.invitation.clone(), hub)
}

fn metadata() -> TransferMetadata {
    TransferMetadata {
        version: 1,
        transfer_id: TRANSFER_ID,
        transfer_name: "demo".to_owned(),
        sender_name: None,
        sender_platform: DevicePlatform::Unknown,
        created_at: 1,
        content_hash: TRANSFER_HASH.to_owned(),
        file_count: 1,
        total_size: 12,
    }
}

/// A sender serving the legacy handshake, and the current one too unless it
/// stands in for a build from before platforms. Registered in the runtime's order.
async fn serve(handshake: HandshakeService, current: bool) -> Router {
    let endpoint = Endpoint::builder(presets::Minimal).bind().await.unwrap();
    let mut builder = Router::builder(endpoint);
    if current {
        builder = builder.accept(HandshakeService::ALPN, handshake.clone());
    }
    builder
        .accept(HandshakeService::LEGACY_ALPN, handshake.legacy())
        .spawn()
}

async fn recorded_receiver_platform(repository: &Repository) -> DevicePlatform {
    let requests = repository
        .list_receiver_requests(TRANSFER_ID)
        .await
        .unwrap();
    assert_eq!(requests.len(), 1);
    requests[0].receiver_platform
}

#[tokio::test]
async fn current_handshake_carries_both_platforms() {
    let temp = tempfile::tempdir().unwrap();
    let (approval, repository, hub) = public_sender(temp.path()).await;
    let sender = serve(HandshakeService::new(approval), true).await;
    let receiver = Endpoint::builder(presets::Minimal).bind().await.unwrap();

    let response = HandshakeService::client(receiver.clone(), sender.endpoint().addr())
        .request_transfer(&metadata(), Some("Pixel 9"), DevicePlatform::Android)
        .await
        .unwrap();

    assert!(
        matches!(
            response,
            HandshakeResponse::Approved {
                sender_platform: DevicePlatform::Macos,
                ..
            }
        ),
        "{response:?}"
    );
    assert_eq!(
        recorded_receiver_platform(&repository).await,
        DevicePlatform::Android
    );
    receiver.close().await;
    sender.shutdown().await.unwrap();
    hub.shutdown().await;
}

#[tokio::test]
async fn new_receiver_falls_back_to_a_sender_without_platforms() {
    let temp = tempfile::tempdir().unwrap();
    let (approval, repository, hub) = public_sender(temp.path()).await;
    let sender = serve(HandshakeService::new(approval), false).await;
    let receiver = Endpoint::builder(presets::Minimal).bind().await.unwrap();

    let response = HandshakeService::client(receiver.clone(), sender.endpoint().addr())
        .request_transfer(&metadata(), Some("Pixel 9"), DevicePlatform::Android)
        .await
        .unwrap();

    // The old wire has no platform either way: the sender reads as unknown,
    // and the receiver's platform never reaches it.
    assert!(
        matches!(
            response,
            HandshakeResponse::Approved {
                sender_platform: DevicePlatform::Unknown,
                ..
            }
        ),
        "{response:?}"
    );
    assert_eq!(
        recorded_receiver_platform(&repository).await,
        DevicePlatform::Unknown
    );
    receiver.close().await;
    sender.shutdown().await.unwrap();
    hub.shutdown().await;
}

#[tokio::test]
async fn receiver_without_platforms_is_still_approved() {
    let temp = tempfile::tempdir().unwrap();
    let (approval, repository, hub) = public_sender(temp.path()).await;
    let sender = serve(HandshakeService::new(approval), true).await;
    let receiver = Endpoint::builder(presets::Minimal).bind().await.unwrap();

    let response = legacy_request_for_test(
        &receiver,
        sender.endpoint().addr(),
        LegacyRequestTransfer {
            transfer_id: TRANSFER_ID,
            transfer_hash: TRANSFER_HASH.to_owned(),
            transfer_name: "demo".to_owned(),
            receiver_name: Some("Old phone".to_owned()),
            receiver_device_name: None,
            app_version: "1.0.0".to_owned(),
        },
    )
    .await
    .unwrap();

    assert!(
        matches!(response, LegacyHandshakeResponse::Approved { .. }),
        "{response:?}"
    );
    assert_eq!(
        recorded_receiver_platform(&repository).await,
        DevicePlatform::Unknown
    );
    receiver.close().await;
    sender.shutdown().await.unwrap();
    hub.shutdown().await;
}

#[test]
fn platform_codes_round_trip_and_unknown_codes_decode_as_unknown() {
    for platform in [
        DevicePlatform::Unknown,
        DevicePlatform::Android,
        DevicePlatform::Ios,
        DevicePlatform::Macos,
        DevicePlatform::Linux,
        DevicePlatform::Windows,
    ] {
        assert_eq!(DevicePlatform::from_code(platform.code()), platform);
    }
    assert_eq!(DevicePlatform::from_code(1), DevicePlatform::Unknown);
    assert_eq!(DevicePlatform::from_code(255), DevicePlatform::Unknown);
}
