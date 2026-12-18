use super::*;
use serde_json::json;
use vnidrop::{ReceiverRequest, StoredTransfer, TransferAccessMode};

fn event(revision: u64, phase: &str, kind: &str, data: Value) -> CoreEvent {
    CoreEvent {
        id: revision.to_string(),
        revision,
        timestamp: revision as i64,
        scope: "transfer".into(),
        transfer_id: Some(7),
        direction: Some("send".into()),
        phase: phase.into(),
        kind: kind.into(),
        data_json: data.to_string(),
    }
}

fn request(endpoint: &str) -> ReceiverRequest {
    ReceiverRequest {
        id: "request".into(),
        transfer_id: 7,
        remote_endpoint_id: endpoint.into(),
        transfer_name: "Files".into(),
        receiver_name: None,
        receiver_device_name: None,
        receiver_platform: vnidrop::DevicePlatform::Unknown,
        receiver_form_factor: vnidrop::DeviceFormFactor::Unknown,
        app_version: String::new(),
        status: "accepted".into(),
        reason: None,
        requested_at: 0,
        responded_at: None,
        completed_at: None,
    }
}

fn sample(
    transfer: TransferIdentity,
    endpoint: &str,
    request_id: u64,
    bytes: u64,
) -> SenderProgress {
    SenderProgress {
        transfer,
        receiver_key: vnidrop::receiver_progress_key(endpoint.into()),
        connection_id: 1,
        request_id,
        request_payload_bytes: bytes,
    }
}

#[test]
fn receiver_progress_is_only_activity_for_that_receiver_and_share() {
    let share = TransferIdentity::Invitation { id: 7 };
    let samples = vec![
        sample(share.clone(), "receiver-a", 1, 40),
        sample(share.clone(), "receiver-a", 2, 5),
        sample(share.clone(), "receiver-b", 1, 90),
        sample(TransferIdentity::Invitation { id: 8 }, "receiver-a", 1, 70),
        // A targeted transfer has its own identity even when the numbers look alike.
        sample(
            TransferIdentity::Targeted { id: "7".into() },
            "receiver-a",
            1,
            60,
        ),
    ];
    assert_eq!(
        for_receiver(&samples, &request("receiver-a").into()),
        Some(Progress {
            label: "progress_sending",
            bytes: Some(45),
            total: None,
        }),
        "no total: a request's bytes are not a share of the whole transfer"
    );
    assert_eq!(for_receiver(&samples, &request("receiver-c").into()), None);
    // A missing sample is not completion, and a sample is not delivery: status decides both.
    let mut completed = request("receiver-a");
    completed.status = "completed".into();
    assert_eq!(for_receiver(&samples, &completed.into()), None);
    assert_eq!(for_receiver(&[], &request("receiver-a").into()), None);
}

#[test]
fn receiving_progress_handles_phases_unknown_totals_and_durable_terminal_state() {
    let mut transfer = StoredTransfer {
        local_id: "receive:7".into(),
        transfer_id: 7,
        peer_id: None,
        direction: "receive".into(),
        status: "receiving".into(),
        transfer_name: None,
        content_hash: None,
        ticket: None,
        file_count: 1,
        total_size: 0,
        access_mode: TransferAccessMode::ApprovalRequired,
        created_at: 0,
        updated_at: 0,
    };
    let mut receiving = event(1, "download", "progress", json!({"downloaded": 20}));
    receiving.direction = Some("receive".into());
    assert_eq!(
        for_transfer(&[receiving.clone()], &transfer.clone().into())
            .unwrap()
            .fraction(),
        None
    );
    transfer.total_size = 100;
    assert_eq!(
        for_transfer(&[receiving.clone()], &transfer.clone().into())
            .unwrap()
            .fraction(),
        Some(0.2)
    );
    receiving.phase = "export".into();
    receiving.data_json = json!({"exported":"30","file_size":60}).to_string();
    assert_eq!(
        for_transfer(&[receiving.clone()], &transfer.clone().into()),
        Some(Progress {
            label: "progress_saving",
            bytes: Some(30),
            total: Some(60)
        })
    );
    transfer.status = "done".into();
    assert_eq!(for_transfer(&[receiving], &transfer.clone().into()), None);
}

#[test]
fn rate_tracks_elapsed_time_and_resets_on_phase_change_or_byte_rewind() {
    let mut rate = crate::progress::Rate::default();
    let mut p = Progress {
        label: "progress_downloading",
        bytes: Some(0),
        total: Some(5000),
    };
    assert_eq!(rate.update(0, Some(&p)), None);
    p.bytes = Some(1000);
    assert_eq!(rate.update(1000, Some(&p)), Some((1000, Some(4))));
    p.bytes = Some(500);
    assert_eq!(rate.update(1100, Some(&p)), None);
    p.label = "progress_saving";
    assert_eq!(rate.update(2000, Some(&p)), None);
    p.bytes = Some(5000);
    assert_eq!(rate.update(3000, Some(&p)), None);
    assert_eq!(rate.update(4000, None), None);
}

fn receiving_transfer(created_at: i64) -> InvitationTransfer {
    StoredTransfer {
        local_id: "receive:7".into(),
        transfer_id: 7,
        peer_id: None,
        direction: "receive".into(),
        status: "receiving".into(),
        transfer_name: None,
        content_hash: None,
        ticket: None,
        file_count: 1,
        total_size: 100,
        access_mode: TransferAccessMode::ApprovalRequired,
        created_at,
        updated_at: created_at,
    }
    .into()
}

fn received(revision: u64, phase: &str, kind: &str, data: Value) -> CoreEvent {
    CoreEvent {
        direction: Some("receive".into()),
        ..event(revision, phase, kind, data)
    }
}

#[test]
fn a_receiver_waiting_for_approval_asks_the_sender_instead_of_connecting() {
    let transfer = receiving_transfer(0);
    let mut events = vec![
        received(2, "handshake", "approval-requesting", json!({})),
        received(1, "network", "connected", json!({})),
    ];
    assert_eq!(
        for_transfer(&events, &transfer).map(|progress| progress.label),
        Some("progress_requesting_access")
    );
    events.insert(0, received(3, "handshake", "approval-granted", json!({})));
    assert_eq!(
        for_transfer(&events, &transfer).map(|progress| progress.label),
        Some("progress_getting_ready")
    );
}

#[test]
fn a_failed_receive_reports_the_reason_of_its_latest_attempt() {
    let transfer = receiving_transfer(0);
    let events = vec![
        received(3, "error", "failed", json!({"code": "storage_full"})),
        received(2, "error", "failed", json!({"code": "network"})),
        event(1, "error", "failed", json!({"code": "permission_denied"})),
    ];
    assert_eq!(failure_key(&events, &transfer), Some("error_storage_full"));
    assert_eq!(failure_key(&events[1..], &transfer), Some("error_network"));
    assert_eq!(failure_key(&events[2..], &transfer), None);
    let unknown = [received(4, "error", "failed", json!({"code": "new-code"}))];
    assert_eq!(failure_key(&unknown, &transfer), Some("error_generic"));
}

#[test]
fn a_retried_receive_is_timed_from_its_latest_attempt() {
    let transfer = receiving_transfer(1_000);
    assert_eq!(attempt_started(&[], &transfer), 1_000);
    let events = vec![
        received(9_000, "network", "connecting", json!({})),
        received(5_000, "error", "failed", json!({"code": "network"})),
        received(1_000, "network", "connecting", json!({})),
    ];
    assert_eq!(attempt_started(&events, &transfer), 9_000);
}
