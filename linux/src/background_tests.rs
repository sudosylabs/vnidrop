use super::*;
use vnidrop::{
    CoreEvent, PendingTargetedOffer, ReceiverRequest, RuntimeObligationFacts, StoredTransfer,
    TargetedTransfer,
};

fn snapshot() -> Snapshot {
    Snapshot {
        transfers: vec![],
        requests: vec![],
        artifacts: vec![],
        events: vec![],
        targeted: vec![],
        offers: vec![],
        sender_progress: vec![],
        devices: Default::default(),
        obligations: RuntimeObligationFacts {
            active_invitation_transfers: 0,
            invitation_provider_availability: 0,
            targeted_preparations: 0,
            active_targeted_transfers: 0,
            targeted_provider_availability: 0,
            active_outgoing_requests: 0,
        },
    }
}

fn receiving(total_size: u64) -> StoredTransfer {
    StoredTransfer {
        local_id: "local".into(),
        transfer_id: 7,
        peer_id: None,
        direction: "receive".into(),
        status: "receiving".into(),
        transfer_name: None,
        content_hash: None,
        ticket: None,
        file_count: 1,
        total_size,
        access_mode: vnidrop::TransferAccessMode::ApprovalRequired,
        created_at: 1,
        updated_at: 1,
    }
}

fn event(phase: &str, kind: &str, data: &str) -> CoreEvent {
    CoreEvent {
        id: "event".into(),
        revision: 1,
        timestamp: 1,
        scope: "transfer".into(),
        transfer_id: Some(7),
        direction: Some("receive".into()),
        phase: phase.into(),
        kind: kind.into(),
        data_json: data.into(),
    }
}

fn direct(role: TargetedTransferRole, state: TargetedTransferState) -> TargetedTransfer {
    TargetedTransfer {
        id: "direct".into(),
        role,
        sender_endpoint_id: "sender".into(),
        receiver_endpoint_id: "receiver".into(),
        manifest_id: "manifest".into(),
        transfer_name: "Photos".into(),
        file_count: 1,
        total_size: 900,
        verified_bytes: 450,
        state,
        created_at: 1,
        updated_at: 1,
    }
}

#[test]
fn dock_progress_weighs_receives_by_size_and_never_moves_back_while_saving() {
    let mut now = snapshot();
    assert_eq!(dock_fraction(&now), None);
    now.transfers.push(receiving(100).into());
    now.events = vec![event("handshake", "approval-requesting", "{}")];
    assert_eq!(dock_fraction(&now), None, "waiting is not progress");
    now.events = vec![event(
        "download",
        "progress",
        r#"{"downloaded":40,"total":100}"#,
    )];
    assert_eq!(dock_fraction(&now), Some(0.4));
    now.events = vec![event(
        "export",
        "progress",
        r#"{"exported":1,"file_size":100}"#,
    )];
    assert_eq!(dock_fraction(&now), Some(1.0));
    now.targeted.push(direct(
        TargetedTransferRole::Receiver,
        TargetedTransferState::Transferring,
    ));
    assert_eq!(dock_fraction(&now), Some(0.55));
}

#[test]
fn sending_and_interrupted_transfers_show_no_dock_progress() {
    let mut now = snapshot();
    now.targeted = vec![
        direct(
            TargetedTransferRole::Sender,
            TargetedTransferState::Transferring,
        ),
        direct(
            TargetedTransferRole::Receiver,
            TargetedTransferState::Interrupted,
        ),
    ];
    assert_eq!(dock_fraction(&now), None);
    assert_eq!(active_count(&now), 1);
}

#[test]
fn an_answer_counts_only_while_its_question_is_open() {
    let mut now = snapshot();
    let receiver = Question::Receiver("request".into());
    let offer = Question::Offer("offer".into());
    assert!(!receiver.is_pending(&now));
    assert!(!offer.is_pending(&now));
    let request = |status: &str| ReceiverRequest {
        id: "request".into(),
        transfer_id: 7,
        remote_endpoint_id: "endpoint".into(),
        transfer_name: "Files".into(),
        receiver_name: None,
        receiver_device_name: None,
        receiver_platform: vnidrop::DevicePlatform::Unknown,
        receiver_form_factor: vnidrop::DeviceFormFactor::Unknown,
        app_version: String::new(),
        status: status.into(),
        reason: None,
        requested_at: 0,
        responded_at: None,
        completed_at: None,
    };
    now.requests = vec![request("requested").into()];
    assert!(receiver.is_pending(&now));
    now.requests = vec![request("expired").into()];
    assert!(!receiver.is_pending(&now));
    now.offers.push(PendingTargetedOffer {
        transfer_id: "offer".into(),
        sender_endpoint_id: "sender".into(),
        receiver_endpoint_id: "receiver".into(),
        manifest_id: "manifest".into(),
        content_hash: "hash".into(),
        transfer_name: "Photos".into(),
        file_count: 1,
        total_size: 1,
        protocol_version: 1,
        received_at: 1,
    });
    assert!(offer.is_pending(&now));
}
