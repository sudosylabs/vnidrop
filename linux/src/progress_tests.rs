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

#[test]
fn receiver_progress_uses_fingerprints_and_separates_interleaved_connections_and_peers() {
    let fingerprint = format!("<redacted:{}>", &blake3::hash(b"receiver-a").to_hex()[..8]);
    let events = vec![
        event(
            6,
            "transfer",
            "progress",
            json!({"endpoint_id":"receiver-b","connection_id":3,"request_id":1,"end_offset":100}),
        ),
        event(
            5,
            "transfer",
            "progress",
            json!({"endpoint_id":fingerprint,"connection_id":2,"request_id":1,"end_offset":25}),
        ),
        event(
            4,
            "transfer",
            "completed",
            json!({"endpoint_id":fingerprint,"connection_id":1,"request_id":1}),
        ),
        event(
            3,
            "transfer",
            "started",
            json!({"endpoint_id":fingerprint,"connection_id":2,"request_id":1,"size":50}),
        ),
        event(
            2,
            "transfer",
            "started",
            json!({"endpoint_id":"receiver-b","connection_id":3,"request_id":1,"size":100}),
        ),
        event(
            1,
            "transfer",
            "started",
            json!({"endpoint_id":fingerprint,"connection_id":1,"request_id":1,"size":50}),
        ),
    ];
    assert_eq!(
        for_receiver(&events, &request("receiver-a").into(), 100),
        Some(Progress {
            label: "progress_sending",
            bytes: Some(75),
            total: Some(100)
        })
    );
    assert_eq!(
        for_receiver(&events, &request("receiver-b").into(), 100)
            .unwrap()
            .fraction(),
        Some(1.0)
    );
    assert_eq!(for_receiver(&events, &request("other").into(), 100), None);
    let mut later = request("receiver-a");
    later.requested_at = 7;
    assert_eq!(for_receiver(&events, &later.into(), 100), None);
}

#[test]
fn missing_endpoint_maps_through_connection_and_aborted_streams_do_not_erase_other_progress() {
    let events = vec![
        event(
            5,
            "transfer",
            "aborted",
            json!({"connection_id":1,"request_id":1}),
        ),
        event(
            4,
            "transfer",
            "progress",
            json!({"connection_id":1,"request_id":2,"end_offset":30}),
        ),
        event(
            3,
            "transfer",
            "started",
            json!({"connection_id":1,"request_id":2,"size":60}),
        ),
        event(
            2,
            "transfer",
            "started",
            json!({"connection_id":1,"request_id":1,"size":40}),
        ),
        event(
            1,
            "provider",
            "client-connected",
            json!({"connection_id":1,"endpoint_id":"receiver"}),
        ),
    ];
    assert_eq!(
        for_receiver(&events, &request("receiver").into(), 100)
            .unwrap()
            .bytes,
        Some(30)
    );
    let mut aborted = vec![event(
        6,
        "transfer",
        "aborted",
        json!({"connection_id":1,"request_id":2}),
    )];
    aborted.extend(events);
    assert_eq!(
        for_receiver(&aborted, &request("receiver").into(), 100),
        Some(Progress {
            label: "progress_interrupted",
            bytes: None,
            total: None
        })
    );
    let mut completed = request("receiver");
    completed.status = "completed".into();
    assert_eq!(for_receiver(&aborted, &completed.into(), 100), None);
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

#[test]
fn receivers_progress_sums_only_receivers_that_are_sending() {
    let events = vec![
        event(
            4,
            "transfer",
            "progress",
            json!({"endpoint_id":"receiver-b","connection_id":2,"request_id":1,"end_offset":20}),
        ),
        event(
            3,
            "transfer",
            "progress",
            json!({"endpoint_id":"receiver-a","connection_id":1,"request_id":1,"end_offset":60}),
        ),
        event(
            2,
            "transfer",
            "started",
            json!({"endpoint_id":"receiver-b","connection_id":2,"request_id":1,"size":100}),
        ),
        event(
            1,
            "transfer",
            "started",
            json!({"endpoint_id":"receiver-a","connection_id":1,"request_id":1,"size":100}),
        ),
    ];
    let mut pending = request("receiver-c");
    pending.status = "pending".into();
    let mut other = request("receiver-a");
    other.transfer_id = 8;
    let requests: Vec<InvitationReceiver> =
        [request("receiver-a"), request("receiver-b"), pending, other]
            .into_iter()
            .map(Into::into)
            .collect();
    let transfer: InvitationTransfer = StoredTransfer {
        local_id: "send:7".into(),
        transfer_id: 7,
        peer_id: None,
        direction: "send".into(),
        status: "sharing".into(),
        transfer_name: None,
        content_hash: None,
        ticket: None,
        file_count: 1,
        total_size: 100,
        access_mode: TransferAccessMode::ApprovalRequired,
        created_at: 0,
        updated_at: 0,
    }
    .into();
    assert_eq!(
        for_receivers(&events, &requests, &transfer),
        Some((
            2,
            Progress {
                label: "progress_sending",
                bytes: Some(80),
                total: Some(200)
            }
        ))
    );
    assert_eq!(for_receivers(&[], &requests, &transfer), None);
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
