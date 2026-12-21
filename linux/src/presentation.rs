use std::ops::Deref;
use vnidrop::{CoreEvent, ReceiverRequest, StoredTransfer};

pub fn activity_key(event: &CoreEvent) -> Option<&'static str> {
    match (event.phase.as_str(), event.kind.as_str()) {
        ("import", "started") => Some("transfer_event_preparing"),
        ("ticket", "created") => Some("transfer_event_ready"),
        ("network", "connecting" | "connected") => Some("transfer_event_connecting"),
        ("download", "found-collection") => Some("transfer_event_downloading"),
        ("lifecycle", "done") => Some("progress_completed"),
        ("lifecycle", "cancelled" | "share-stopped") | (_, "share-stopped") => {
            Some("transfer_event_stopped")
        }
        (_, "receiver-requested") => Some("transfer_event_requested"),
        (_, "receiver-accepted" | "receiver-auto-approved") => Some("transfer_event_approved"),
        (_, "receiver-refused") => Some("transfer_event_refused"),
        (_, "receiver-completed") => Some("transfer_event_completed"),
        (_, "failed") => Some("transfer_event_failed"),
        _ => None,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InvitationStatus {
    Importing,
    Sharing,
    Receiving,
    Done,
    Cancelled,
    Stopped,
    Failed,
    Unknown,
}

impl From<&str> for InvitationStatus {
    fn from(status: &str) -> Self {
        match status {
            "importing" => Self::Importing,
            "sharing" => Self::Sharing,
            "receiving" => Self::Receiving,
            "done" => Self::Done,
            "cancelled" => Self::Cancelled,
            "stopped" => Self::Stopped,
            "failed" => Self::Failed,
            _ => Self::Unknown,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReceiverStatus {
    Requested,
    Accepted,
    Completed,
    Refused,
    Expired,
    Failed,
    Cancelled,
    Unknown,
}

impl From<&str> for ReceiverStatus {
    fn from(status: &str) -> Self {
        match status {
            "requested" => Self::Requested,
            "accepted" => Self::Accepted,
            "completed" => Self::Completed,
            "refused" => Self::Refused,
            "expired" => Self::Expired,
            "failed" => Self::Failed,
            "cancelled" | "aborted" => Self::Cancelled,
            _ => Self::Unknown,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InvitationDirection {
    Send,
    Receive,
    Unknown,
}

impl From<&str> for InvitationDirection {
    fn from(direction: &str) -> Self {
        match direction {
            "send" => Self::Send,
            "receive" => Self::Receive,
            _ => Self::Unknown,
        }
    }
}

#[derive(Clone, serde::Serialize)]
#[serde(transparent)]
pub struct InvitationTransfer {
    value: StoredTransfer,
    #[serde(skip)]
    pub role: InvitationDirection,
    #[serde(skip)]
    pub lifecycle: InvitationStatus,
}

impl From<StoredTransfer> for InvitationTransfer {
    fn from(value: StoredTransfer) -> Self {
        Self {
            role: value.direction.as_str().into(),
            lifecycle: value.status.as_str().into(),
            value,
        }
    }
}

impl Deref for InvitationTransfer {
    type Target = StoredTransfer;

    fn deref(&self) -> &Self::Target {
        &self.value
    }
}

#[derive(Clone, serde::Serialize)]
#[serde(transparent)]
pub struct InvitationReceiver {
    value: ReceiverRequest,
    #[serde(skip)]
    pub delivery: ReceiverStatus,
}

impl From<ReceiverRequest> for InvitationReceiver {
    fn from(value: ReceiverRequest) -> Self {
        Self {
            delivery: value.status.as_str().into(),
            value,
        }
    }
}

impl Deref for InvitationReceiver {
    type Target = ReceiverRequest;

    fn deref(&self) -> &Self::Target {
        &self.value
    }
}

pub fn status_key(status: InvitationStatus) -> &'static str {
    match status {
        InvitationStatus::Importing => "status_preparing",
        InvitationStatus::Sharing => "status_sharing",
        InvitationStatus::Receiving => "status_receiving",
        InvitationStatus::Done => "status_completed",
        InvitationStatus::Cancelled => "status_cancelled",
        InvitationStatus::Stopped => "status_stopped",
        InvitationStatus::Failed => "status_failed",
        InvitationStatus::Unknown => "progress_working",
    }
}

/// The share page heading as a string key, with the receiver count when the key takes one.
pub fn share_heading(
    transfer: &InvitationTransfer,
    requests: &[InvitationReceiver],
) -> (&'static str, Option<usize>) {
    if transfer.lifecycle != InvitationStatus::Sharing {
        return (status_key(transfer.lifecycle), None);
    }
    let requests: Vec<_> = requests
        .iter()
        .filter(|request| request.transfer_id == transfer.transfer_id)
        .collect();
    let count = |status| requests.iter().filter(|r| r.delivery == status).count();
    if requests.is_empty() {
        ("linux_waiting_for_receivers", None)
    } else if count(ReceiverStatus::Requested) > 0 {
        ("linux_approval_needed", None)
    } else if count(ReceiverStatus::Accepted) == 0 && count(ReceiverStatus::Completed) > 0 {
        (
            "linux_sent_to_devices",
            Some(count(ReceiverStatus::Completed)),
        )
    } else {
        (status_key(transfer.lifecycle), None)
    }
}

pub fn is_active(transfer: &InvitationTransfer) -> bool {
    matches!(
        transfer.lifecycle,
        InvitationStatus::Importing | InvitationStatus::Sharing | InvitationStatus::Receiving
    )
}

/// Invitation transfers in both directions that can no longer change, newest first: History on every platform.
pub fn history(transfers: &[InvitationTransfer]) -> Vec<&InvitationTransfer> {
    let mut finished: Vec<_> = transfers
        .iter()
        .filter(|t| t.role != InvitationDirection::Unknown)
        .filter(|t| {
            matches!(
                t.lifecycle,
                InvitationStatus::Done
                    | InvitationStatus::Cancelled
                    | InvitationStatus::Stopped
                    | InvitationStatus::Failed
            )
        })
        .collect();
    finished.sort_by_key(|t| std::cmp::Reverse(t.updated_at));
    finished
}

pub fn invitation(transfer: &InvitationTransfer) -> Option<&str> {
    (transfer.role == InvitationDirection::Send && transfer.lifecycle == InvitationStatus::Sharing)
        .then_some(transfer.ticket.as_deref())
        .flatten()
}

#[cfg(test)]
mod status_tests {
    use super::*;

    fn sharing() -> InvitationTransfer {
        StoredTransfer {
            local_id: "send:7".into(),
            transfer_id: 7,
            peer_id: None,
            direction: "send".into(),
            status: "sharing".into(),
            transfer_name: None,
            content_hash: None,
            ticket: None,
            file_count: 2,
            total_size: 1,
            access_mode: vnidrop::TransferAccessMode::ApprovalRequired,
            created_at: 0,
            updated_at: 0,
        }
        .into()
    }

    fn stored(id: u64, direction: &str, status: &str, updated_at: i64) -> InvitationTransfer {
        let mut transfer = sharing();
        transfer.value.transfer_id = id;
        transfer.value.local_id = std::format!("{direction}:{id}");
        transfer.value.direction = direction.into();
        transfer.value.status = status.into();
        transfer.value.updated_at = updated_at;
        transfer.value.into()
    }

    #[test]
    fn history_lists_finished_transfers_in_both_directions_newest_first() {
        let transfers = [
            stored(1, "send", "done", 10),
            stored(2, "send", "sharing", 90),
            stored(3, "receive", "failed", 40),
            stored(4, "receive", "receiving", 80),
            stored(5, "send", "stopped", 30),
            stored(6, "receive", "cancelled", 50),
            stored(7, "send", "importing", 70),
            stored(8, "receive", "done", 5),
            stored(9, "sideways", "done", 60),
            stored(10, "send", "new-status", 65),
        ];
        let ids: Vec<_> = history(&transfers).iter().map(|t| t.transfer_id).collect();
        assert_eq!(ids, [6, 3, 5, 1, 8]);
    }

    fn receiver(id: &str, status: &str) -> InvitationReceiver {
        ReceiverRequest {
            id: id.into(),
            transfer_id: 7,
            remote_endpoint_id: id.into(),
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
        }
        .into()
    }

    #[test]
    fn a_share_heading_says_who_it_waits_for_and_how_many_received() {
        let share = sharing();
        assert_eq!(
            share_heading(&share, &[]),
            ("linux_waiting_for_receivers", None)
        );
        let mut requests = vec![receiver("a", "requested")];
        assert_eq!(
            share_heading(&share, &requests),
            ("linux_approval_needed", None)
        );
        requests[0] = receiver("a", "completed");
        requests.push(receiver("b", "completed"));
        assert_eq!(
            share_heading(&share, &requests),
            ("linux_sent_to_devices", Some(2))
        );
        requests.push(receiver("c", "accepted"));
        assert_eq!(share_heading(&share, &requests), ("status_sharing", None));
    }

    #[test]
    fn completed_invitations_and_legacy_receiver_cancellations_keep_distinct_states() {
        assert_eq!(status_key("done".into()), "status_completed");
        assert_eq!(status_key("completed".into()), "progress_working");
        assert_eq!(ReceiverStatus::from("completed"), ReceiverStatus::Completed);
        assert_eq!(ReceiverStatus::from("aborted"), ReceiverStatus::Cancelled);
        assert_eq!(ReceiverStatus::from("new-status"), ReceiverStatus::Unknown);
    }
}
