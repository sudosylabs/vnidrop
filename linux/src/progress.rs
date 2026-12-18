use serde_json::Value;
use vnidrop::{CoreEvent, SenderProgress, TransferIdentity};

use crate::presentation::{
    InvitationReceiver, InvitationStatus, InvitationTransfer, ReceiverStatus,
};

#[derive(Debug, Clone, PartialEq)]
pub struct Progress {
    pub label: &'static str,
    pub bytes: Option<u64>,
    pub total: Option<u64>,
}

impl Progress {
    pub fn fraction(&self) -> Option<f64> {
        let (bytes, total) = (self.bytes?, self.total?);
        (total != 0).then(|| (bytes as f64 / total as f64).clamp(0.0, 1.0))
    }
}

pub fn for_transfer(events: &[CoreEvent], transfer: &InvitationTransfer) -> Option<Progress> {
    if !matches!(
        transfer.lifecycle,
        InvitationStatus::Importing | InvitationStatus::Receiving
    ) {
        return None;
    }
    let latest = events.iter().find(|event| {
        event.transfer_id == Some(transfer.transfer_id)
            && event.direction.as_deref() == Some(transfer.direction.as_str())
            && matches!(
                event.phase.as_str(),
                "import" | "network" | "handshake" | "download" | "export" | "lifecycle" | "error"
            )
            && matches!(
                event.kind.as_str(),
                "started"
                    | "copy-progress"
                    | "outboard-progress"
                    | "progress"
                    | "found-collection"
                    | "connecting"
                    | "connected"
                    | "approval-requesting"
                    | "approval-granted"
                    | "done"
                    | "completed"
                    | "failed"
                    | "cancelled"
                    | "aborted"
            )
    })?;
    if matches!(
        latest.kind.as_str(),
        "done" | "completed" | "failed" | "cancelled" | "aborted"
    ) {
        return None;
    }
    let data: Value = serde_json::from_str(&latest.data_json).unwrap_or(Value::Null);
    let bytes = number(
        &data,
        &[
            "exported",
            "downloaded",
            "offset",
            "end_offset",
            "transferred",
            "written",
        ],
    );
    let total = number(&data, &["file_size", "total_size", "size", "total"])
        .or((transfer.total_size != 0).then_some(transfer.total_size));
    let label = match latest.phase.as_str() {
        "import" => "progress_preparing",
        "network" if latest.kind == "connected" => "progress_connected",
        "network" => "progress_connecting",
        "handshake" if latest.kind == "approval-granted" => "progress_getting_ready",
        "handshake" => "progress_requesting_access",
        "download" if latest.kind == "found-collection" => "progress_getting_ready",
        "download" => "progress_downloading",
        "export" => "progress_saving",
        _ => "progress_working",
    };
    Some(Progress {
        label,
        bytes,
        total,
    })
}

/// The reason the latest receive attempt failed, from the core's failure event.
pub fn failure_key(events: &[CoreEvent], transfer: &InvitationTransfer) -> Option<&'static str> {
    events
        .iter()
        .filter(|event| event.transfer_id == Some(transfer.transfer_id))
        .filter(|event| event.direction.as_deref() == Some(transfer.direction.as_str()))
        .find(|event| event.kind == "failed")
        .map(|event| {
            let data: Value = serde_json::from_str(&event.data_json).unwrap_or(Value::Null);
            crate::error::code_key(data["code"].as_str().unwrap_or_default())
        })
}

/// When the latest attempt of a transfer began, so a retried receive is timed from its retry.
pub fn attempt_started(events: &[CoreEvent], transfer: &InvitationTransfer) -> i64 {
    events
        .iter()
        .find(|event| {
            event.transfer_id == Some(transfer.transfer_id)
                && event.direction.as_deref() == Some(transfer.direction.as_str())
                && event.phase == "network"
                && event.kind == "connecting"
        })
        .map(|event| event.timestamp)
        .filter(|started| *started > transfer.created_at)
        .unwrap_or(transfer.created_at)
}

/// What a sender can say about one receiver: the provider is serving it now, and how many
/// bytes the requests in flight have carried. A sample covers one request and restarts on
/// the next, and its absence proves nothing, so there is no total, no percentage and no
/// delivery here; delivery comes from the request's durable status.
pub fn for_receiver(samples: &[SenderProgress], request: &InvitationReceiver) -> Option<Progress> {
    if request.delivery != ReceiverStatus::Accepted || request.remote_endpoint_id.is_empty() {
        return None;
    }
    let transfer = TransferIdentity::Invitation {
        id: request.transfer_id,
    };
    let key = vnidrop::receiver_progress_key(request.remote_endpoint_id.clone());
    samples
        .iter()
        .filter(|sample| sample.transfer == transfer && sample.receiver_key == key)
        .map(|sample| sample.request_payload_bytes)
        .reduce(u64::saturating_add)
        .map(|bytes| Progress {
            label: "progress_sending",
            bytes: Some(bytes),
            total: None,
        })
}

fn number(data: &Value, keys: &[&str]) -> Option<u64> {
    keys.iter().find_map(|key| {
        data[key]
            .as_u64()
            .or_else(|| data[key].as_str()?.parse().ok())
    })
}

#[cfg(test)]
#[path = "progress_tests.rs"]
mod tests;

#[derive(Default)]
pub struct Rate {
    samples: std::collections::VecDeque<(u64, u64)>,
    phase: String,
}
impl Rate {
    pub fn update(
        &mut self,
        now_ms: u64,
        progress: Option<&Progress>,
    ) -> Option<(u64, Option<u64>)> {
        let Some(progress) = progress else {
            self.samples.clear();
            return None;
        };
        let Some(bytes) = progress.bytes else {
            self.samples.clear();
            return None;
        };
        if self.phase != progress.label
            || self
                .samples
                .back()
                .is_some_and(|(time, last)| bytes < *last || now_ms < *time)
        {
            self.samples.clear();
            self.phase = progress.label.into();
        }
        if progress.label == "progress_interrupted"
            || progress.total.is_some_and(|total| bytes >= total)
        {
            self.samples.clear();
            return None;
        }
        if self.samples.back().is_none_or(|(time, _)| now_ms > *time) {
            self.samples.push_back((now_ms, bytes));
        }
        while self.samples.len() > 2
            && self
                .samples
                .front()
                .is_some_and(|(time, _)| now_ms.saturating_sub(*time) > 5000)
        {
            self.samples.pop_front();
        }
        let &(time, initial) = self.samples.front()?;
        let elapsed = now_ms.saturating_sub(time);
        if elapsed < 500 {
            return None;
        }
        let rate = bytes.saturating_sub(initial).saturating_mul(1000) / elapsed;
        if rate == 0 {
            return None;
        }
        Some((
            rate,
            progress
                .total
                .map(|total| total.saturating_sub(bytes).div_ceil(rate)),
        ))
    }
}
