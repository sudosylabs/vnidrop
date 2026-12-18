use std::{path::Path, sync::Arc};

use iroh::{endpoint::presets, protocol::Router, Endpoint};

use crate::{
    access_policy::AccessPolicy,
    api::{
        CoreEvent, CoreEventSink, DeviceFormFactor, DeviceKind, DevicePlatform, TransferAccessMode,
        TransferMetadata,
    },
    approval::ApprovalService,
    event_hub::EventHub,
    handshake::{
        legacy_request_for_test, platform_request_for_test, HandshakeResponse, HandshakeService,
        LegacyHandshakeResponse, LegacyRequestTransfer, PlatformHandshakeResponse,
        PlatformRequestTransfer,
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

/// A sender with one public share, reporting itself as a desktop Mac.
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
    approval
        .local_platform()
        .set_form_factor(DeviceFormFactor::Desktop);
    (approval, stores.invitation.clone(), hub)
}

fn metadata() -> TransferMetadata {
    TransferMetadata {
        version: 1,
        transfer_id: TRANSFER_ID,
        transfer_name: "demo".to_owned(),
        sender_name: None,
        sender_platform: DevicePlatform::Unknown,
        sender_form_factor: DeviceFormFactor::Unknown,
        created_at: 1,
        content_hash: TRANSFER_HASH.to_owned(),
        file_count: 1,
        total_size: 12,
    }
}

/// The newest handshake a sender build speaks.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum SenderBuild {
    /// From before platforms: `/2` only.
    Legacy,
    /// From before form factors: `/3` and `/2`.
    Platform,
    Current,
}

// These peers run in one process. Route discovery on a host VPN or
// unavailable interface must not decide which ALPN we exercise.
async fn test_endpoint() -> Endpoint {
    Endpoint::builder(presets::Minimal)
        .clear_ip_transports()
        .bind_addr("127.0.0.1:0")
        .unwrap()
        .bind()
        .await
        .unwrap()
}

/// A sender serving every handshake its build knows, in the runtime's order.
async fn serve(handshake: HandshakeService, build: SenderBuild) -> Router {
    let endpoint = test_endpoint().await;
    let mut builder = Router::builder(endpoint);
    if build >= SenderBuild::Current {
        builder = builder.accept(HandshakeService::ALPN, handshake.clone());
    }
    if build >= SenderBuild::Platform {
        builder = builder.accept(HandshakeService::PLATFORM_ALPN, handshake.platform_only());
    }
    builder
        .accept(HandshakeService::LEGACY_ALPN, handshake.legacy())
        .spawn()
}

/// What the sender recorded about the one receiver that asked.
async fn recorded_receiver(repository: &Repository) -> DeviceKind {
    let requests = repository
        .list_receiver_requests(TRANSFER_ID)
        .await
        .unwrap();
    assert_eq!(requests.len(), 1);
    DeviceKind::new(
        requests[0].receiver_platform,
        requests[0].receiver_form_factor,
    )
}

const ANDROID_PHONE: DeviceKind = DeviceKind {
    platform: DevicePlatform::Android,
    form_factor: DeviceFormFactor::Phone,
};

/// What a receiver learned about the sender from an approval.
fn approved_sender(response: &HandshakeResponse) -> DeviceKind {
    match response {
        HandshakeResponse::Approved {
            sender_platform,
            sender_form_factor,
            ..
        } => DeviceKind::new(*sender_platform, *sender_form_factor),
        HandshakeResponse::Denied { reason } => panic!("denied: {reason}"),
    }
}

#[tokio::test]
async fn current_handshake_carries_both_platforms_and_form_factors() {
    let temp = tempfile::tempdir().unwrap();
    let (approval, repository, hub) = public_sender(temp.path()).await;
    let sender = serve(HandshakeService::new(approval), SenderBuild::Current).await;
    let receiver = test_endpoint().await;

    let response = HandshakeService::client(receiver.clone(), sender.endpoint().addr())
        .request_transfer(&metadata(), Some("Pixel 9"), ANDROID_PHONE)
        .await
        .unwrap();

    assert_eq!(
        approved_sender(&response),
        DeviceKind::new(DevicePlatform::Macos, DeviceFormFactor::Desktop)
    );
    assert_eq!(recorded_receiver(&repository).await, ANDROID_PHONE);
    receiver.close().await;
    sender.shutdown().await.unwrap();
    hub.shutdown().await;
}

#[tokio::test]
async fn new_receiver_falls_back_to_a_sender_without_platforms() {
    let temp = tempfile::tempdir().unwrap();
    let (approval, repository, hub) = public_sender(temp.path()).await;
    let sender = serve(HandshakeService::new(approval), SenderBuild::Legacy).await;
    let receiver = test_endpoint().await;

    let response = HandshakeService::client(receiver.clone(), sender.endpoint().addr())
        .request_transfer(&metadata(), Some("Pixel 9"), ANDROID_PHONE)
        .await
        .unwrap();

    // The old wire has no platform either way: the sender reads as unknown,
    // and the receiver's platform never reaches it.
    assert_eq!(approved_sender(&response), DeviceKind::default());
    assert_eq!(recorded_receiver(&repository).await, DeviceKind::default());
    receiver.close().await;
    sender.shutdown().await.unwrap();
    hub.shutdown().await;
}

#[tokio::test]
async fn receiver_without_platforms_is_still_approved() {
    let temp = tempfile::tempdir().unwrap();
    let (approval, repository, hub) = public_sender(temp.path()).await;
    let sender = serve(HandshakeService::new(approval), SenderBuild::Current).await;
    let receiver = test_endpoint().await;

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
    assert_eq!(recorded_receiver(&repository).await, DeviceKind::default());
    receiver.close().await;
    sender.shutdown().await.unwrap();
    hub.shutdown().await;
}

#[tokio::test]
async fn new_receiver_keeps_the_platform_from_a_sender_without_form_factors() {
    let temp = tempfile::tempdir().unwrap();
    let (approval, repository, hub) = public_sender(temp.path()).await;
    let sender = serve(HandshakeService::new(approval), SenderBuild::Platform).await;
    let receiver = test_endpoint().await;

    let response = HandshakeService::client(receiver.clone(), sender.endpoint().addr())
        .request_transfer(&metadata(), Some("Pixel 9"), ANDROID_PHONE)
        .await
        .unwrap();

    assert_eq!(
        approved_sender(&response),
        DeviceKind::new(DevicePlatform::Macos, DeviceFormFactor::Unknown)
    );
    assert_eq!(
        recorded_receiver(&repository).await,
        DeviceKind::new(DevicePlatform::Android, DeviceFormFactor::Unknown)
    );
    receiver.close().await;
    sender.shutdown().await.unwrap();
    hub.shutdown().await;
}

#[tokio::test]
async fn receiver_without_form_factors_is_still_approved() {
    let temp = tempfile::tempdir().unwrap();
    let (approval, repository, hub) = public_sender(temp.path()).await;
    let sender = serve(HandshakeService::new(approval), SenderBuild::Current).await;
    let receiver = test_endpoint().await;

    let response = platform_request_for_test(
        &receiver,
        sender.endpoint().addr(),
        PlatformRequestTransfer {
            transfer_id: TRANSFER_ID,
            transfer_hash: TRANSFER_HASH.to_owned(),
            transfer_name: "demo".to_owned(),
            receiver_name: Some("Older phone".to_owned()),
            receiver_device_name: None,
            receiver_platform: DevicePlatform::Ios,
            app_version: "1.0.0".to_owned(),
        },
    )
    .await
    .unwrap();

    assert!(
        matches!(
            response,
            PlatformHandshakeResponse::Approved {
                sender_platform: DevicePlatform::Macos,
                ..
            }
        ),
        "{response:?}"
    );
    assert_eq!(
        recorded_receiver(&repository).await,
        DeviceKind::new(DevicePlatform::Ios, DeviceFormFactor::Unknown)
    );
    receiver.close().await;
    sender.shutdown().await.unwrap();
    hub.shutdown().await;
}

#[test]
fn form_factor_codes_round_trip_and_unknown_codes_decode_as_unknown() {
    for form_factor in [
        DeviceFormFactor::Unknown,
        DeviceFormFactor::Phone,
        DeviceFormFactor::Tablet,
        DeviceFormFactor::Laptop,
        DeviceFormFactor::Desktop,
    ] {
        assert_eq!(DeviceFormFactor::from_code(form_factor.code()), form_factor);
    }
    assert_eq!(DeviceFormFactor::from_code(1), DeviceFormFactor::Unknown);
    assert_eq!(DeviceFormFactor::from_code(255), DeviceFormFactor::Unknown);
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
