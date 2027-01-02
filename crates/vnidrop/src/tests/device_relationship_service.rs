use super::*;
use crate::{persistence, CoreEvent, CoreEventSink};

struct NoopSink;

impl CoreEventSink for NoopSink {
    fn on_event(&self, _: CoreEvent) {}
}

async fn test_service() -> (Arc<DeviceRelationshipService>, tempfile::TempDir) {
    let temp = tempfile::tempdir().unwrap();
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let endpoint = Endpoint::builder(iroh::endpoint::presets::Minimal)
        .bind()
        .await
        .unwrap();
    let endpoint_id = endpoint.id().to_string();
    let hub = Arc::new(EventHub::start(stores.invitation, Arc::new(NoopSink), 8, 8));
    let eligibility = PairingEligibilityService::new(
        stores.eligibility,
        stores.relationships.clone(),
        None,
        hub.clone(),
        endpoint_id.clone(),
    );
    let service = Arc::new(DeviceRelationshipService::new(
        stores.relationships,
        stores.blocked,
        Some(Arc::new(SecretCustody::new(
            stores.secrets,
            Arc::new(crate::secure_secret::FaultInjectingSecretStore::default()),
        ))),
        eligibility,
        hub.clone(),
        endpoint_id,
        endpoint.clone(),
        CoreRelayMode::LocalOnly,
        Vec::new(),
        4,
        1000,
    ));
    (service, temp)
}

#[tokio::test]
async fn peer_lock_registry_reclaims_inactive_peers_and_preserves_live_locks() {
    let (service, _temp) = test_service().await;
    let active = service.lock_peer("active-peer").await;
    let guard = active.lock().await;
    for index in 0..100 {
        service.lock_peer(&format!("inactive-{index}")).await;
    }
    let same_peer = service.lock_peer("active-peer").await;
    assert!(same_peer.try_lock().is_err());
    assert!(service.peer_locks.lock().await.len() <= 8);
    drop(guard);
    service.endpoint.close().await;
    service.event_hub.shutdown().await;
}

fn relationship(peer: &str, state: DeviceRelationshipState) -> RelationshipUpsert<'_> {
    let now = now_ms();
    RelationshipUpsert {
        remote_endpoint_id: peer,
        state,
        generation: 1,
        minimum_protocol_version: saved_device_capabilities().relationship_protocol_version,
        session_id: Some("original-session"),
        remote_display_name: None,
        remote_platform: crate::api::DevicePlatform::Unknown,
        remote_form_factor: crate::api::DeviceFormFactor::Unknown,
        last_authenticated_at: None,
        issued_grant_handle: None,
        held_grant_handle: None,
        issued_grant_id: None,
        held_grant_id: None,
        peer_ack: false,
        local_ack: false,
        created_at: now,
        updated_at: now,
    }
}

#[tokio::test]
async fn pairing_cannot_become_saved_without_both_grants() {
    let (service, _temp) = test_service().await;
    let peer = "new-pairing";
    service
        .store
        .upsert(relationship(peer, DeviceRelationshipState::PendingOutgoing))
        .await
        .unwrap();
    assert!(service.activate_saved(peer).await.is_err());
    assert_eq!(
        service.find_row(peer).await.unwrap().unwrap().state,
        DeviceRelationshipState::PendingOutgoing
    );
    service.endpoint.close().await;
    service.event_hub.shutdown().await;
}

#[tokio::test]
async fn pairing_request_without_a_valid_capability_cannot_get_already_saved() {
    let (service, _temp) = test_service().await;
    let peer = "previously-saved";
    service
        .store
        .upsert(relationship(peer, DeviceRelationshipState::Saved))
        .await
        .unwrap();
    let reply = service
        .handle_pairing_request(
            peer.to_owned(),
            PairingRequest {
                session_id: "unverified-session".to_owned(),
                capability: vec![7; 32],
                protocol_version: saved_device_capabilities().relationship_protocol_version,
                generation: 2,
            },
        )
        .await;
    assert!(matches!(reply, PairingRequestResponse::Rejected));
    let existing = service.find_row(peer).await.unwrap().unwrap();
    assert_eq!(existing.generation, 1);
    assert_eq!(existing.state, DeviceRelationshipState::Saved);
    service.endpoint.close().await;
    service.event_hub.shutdown().await;
}

#[tokio::test]
async fn retrying_consent_keeps_the_issued_grant() {
    let (service, _temp) = test_service().await;
    let peer = iroh::SecretKey::generate().public().to_string();
    let row = relationship(&peer, DeviceRelationshipState::PendingIncoming);
    let version = row.minimum_protocol_version;
    service.store.upsert(row).await.unwrap();
    let original = service.pairing_grant(&peer, 1, version).await.unwrap();
    let retry = service.pairing_grant(&peer, 1, version).await.unwrap();
    assert!(original.grant_id == retry.grant_id && original.secret == retry.secret);
    assert!(service.pairing_grant(&peer, 2, version).await.is_err());
    service.event_hub.shutdown().await;
}

#[tokio::test]
async fn replaying_the_same_pairing_request_does_not_reissue_consent() {
    let (service, _temp) = test_service().await;
    let peer = "waiting";
    service
        .store
        .upsert(relationship(peer, DeviceRelationshipState::PendingIncoming))
        .await
        .unwrap();
    let request = PairingRequest {
        session_id: "original-session".into(),
        protocol_version: saved_device_capabilities().relationship_protocol_version,
        capability: vec![7; 32],
        generation: 1,
    };
    for _ in 0..2 {
        assert_eq!(
            service
                .handle_pairing_request(peer.into(), request.clone())
                .await,
            PairingRequestResponse::AwaitingConsent { generation: 1 }
        );
    }
    let pending = service.find_row(peer).await.unwrap().unwrap();
    assert_eq!(pending.state, DeviceRelationshipState::PendingIncoming);
    assert!(pending.issued_grant_handle.is_none());
    service.endpoint.close().await;
    service.event_hub.shutdown().await;
}

#[tokio::test]
async fn stale_pairing_rejection_cannot_remove_a_different_session_or_grant() {
    let (service, _temp) = test_service().await;
    let peer = iroh::SecretKey::generate().public().to_string();
    let row = relationship(&peer, DeviceRelationshipState::PendingOutgoing);
    let version = row.minimum_protocol_version;
    service.store.upsert(row).await.unwrap();
    assert!(!service
        .store
        .drop_rejected_request(&peer, "old-session", 1)
        .await
        .unwrap());
    assert!(!service
        .store
        .drop_rejected_request(&peer, "original-session", 2)
        .await
        .unwrap());
    service.pairing_grant(&peer, 1, version).await.unwrap();
    assert!(!service
        .store
        .drop_rejected_request(&peer, "original-session", 1)
        .await
        .unwrap());
    assert!(service
        .find_row(&peer)
        .await
        .unwrap()
        .unwrap()
        .issued_grant_handle
        .is_some());
    service.endpoint.close().await;
    service.event_hub.shutdown().await;
}
