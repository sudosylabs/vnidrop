use std::collections::{HashMap, HashSet};

use serde_json::Value;
use vnidrop::CoreEvent;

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

pub fn for_receiver(
    events: &[CoreEvent],
    request: &InvitationReceiver,
    total: u64,
) -> Option<Progress> {
    if request.delivery != ReceiverStatus::Accepted {
        return None;
    }
    let endpoint = &request.remote_endpoint_id;
    if endpoint.is_empty() {
        return None;
    }
    // The core emits stable diagnostic fingerprints, never raw endpoint identities.
    let fingerprint = format!(
        "<redacted:{}>",
        &blake3::hash(endpoint.as_bytes()).to_hex()[..8]
    );
    let matches_endpoint = |value: &Value| {
        value
            .as_str()
            .is_some_and(|id| id == endpoint || id == fingerprint)
    };
    let parsed: Vec<_> = events
        .iter()
        .filter(|event| event.timestamp >= request.requested_at)
        .filter_map(|event| {
            serde_json::from_str::<Value>(&event.data_json)
                .ok()
                .map(|data| (event, data))
        })
        .collect();
    let connections: HashSet<_> = parsed
        .iter()
        .filter(|(_, data)| matches_endpoint(&data["endpoint_id"]))
        .filter_map(|(_, data)| identifier(&data["connection_id"]))
        .collect();
    let relevant: Vec<_> = parsed
        .iter()
        .filter(|(event, data)| {
            event.transfer_id == Some(request.transfer_id)
                && event.direction.as_deref() == Some("send")
                && event.phase == "transfer"
                && matches!(
                    event.kind.as_str(),
                    "started" | "progress" | "completed" | "aborted"
                )
                && if data["endpoint_id"].is_null() {
                    identifier(&data["connection_id"]).is_some_and(|id| connections.contains(&id))
                } else {
                    matches_endpoint(&data["endpoint_id"])
                }
        })
        .collect();
    let (latest, _) = relevant.first()?;
    #[derive(Default)]
    struct Blob {
        size: Option<u64>,
        bytes: u64,
        completed: bool,
        aborted: bool,
    }
    let mut blobs: HashMap<(Option<String>, String), Blob> = HashMap::new();
    let mut connection_progress = None;
    for (event, data) in relevant.iter().rev().copied() {
        let Some(id) = identifier(&data["request_id"]) else {
            if let Some(bytes) = number(data, &["end_offset", "offset", "transferred"]) {
                connection_progress = Some((bytes, number(data, &["size"])));
            }
            continue;
        };
        let blob = blobs
            .entry((identifier(&data["connection_id"]), id))
            .or_default();
        if let Some(size) = number(data, &["size"]) {
            blob.size = Some(size);
        }
        match event.kind.as_str() {
            "started" | "progress" => {
                if let Some(bytes) = number(data, &["end_offset", "offset", "transferred"]) {
                    blob.bytes = blob.bytes.max(bytes);
                }
                blob.aborted = false;
            }
            "completed" => {
                blob.completed = true;
            }
            "aborted" => {
                blob.aborted = true;
            }
            _ => unreachable!(),
        }
    }
    let active: Vec<_> = blobs.values().filter(|blob| !blob.aborted).collect();
    if latest.kind == "aborted" && active.iter().all(|blob| blob.completed) {
        return Some(Progress {
            label: "progress_interrupted",
            bytes: None,
            total: None,
        });
    }
    let (bytes, observed_total) = if blobs.is_empty() {
        connection_progress
            .map(|(bytes, total)| (Some(bytes), total))
            .unwrap_or((None, None))
    } else {
        let bytes = active.iter().fold(0u64, |sum, blob| {
            sum.saturating_add(if blob.completed {
                blob.size.unwrap_or(blob.bytes)
            } else {
                blob.bytes.min(blob.size.unwrap_or(u64::MAX))
            })
        });
        let size = active
            .iter()
            .filter_map(|blob| blob.size)
            .fold(0u64, u64::saturating_add);
        (Some(bytes), (size != 0).then_some(size))
    };
    Some(Progress {
        // A completed blob is not a delivery receipt. Keep the receiver's durable status authoritative.
        label: "progress_sending",
        bytes,
        total: (total != 0).then_some(total).or(observed_total),
    })
}

/// Sums every receiver still moving bytes for one share; the count is how many are sending.
pub fn for_receivers(
    events: &[CoreEvent],
    requests: &[InvitationReceiver],
    transfer: &InvitationTransfer,
) -> Option<(usize, Progress)> {
    let sending: Vec<_> = requests
        .iter()
        .filter(|request| request.transfer_id == transfer.transfer_id)
        .filter_map(|request| for_receiver(events, request, transfer.total_size))
        .filter(|progress| progress.label != "progress_interrupted")
        .collect();
    let sum = |field: fn(&Progress) -> Option<u64>| {
        sending
            .iter()
            .map(field)
            .try_fold(0u64, |sum, value| Some(sum.saturating_add(value?)))
    };
    (!sending.is_empty()).then(|| {
        (
            sending.len(),
            Progress {
                label: "progress_sending",
                bytes: sum(|progress| progress.bytes),
                total: sum(|progress| progress.total),
            },
        )
    })
}

fn number(data: &Value, keys: &[&str]) -> Option<u64> {
    keys.iter().find_map(|key| {
        data[key]
            .as_u64()
            .or_else(|| data[key].as_str()?.parse().ok())
    })
}

fn identifier(value: &Value) -> Option<String> {
    value
        .as_str()
        .map(str::to_owned)
        .or_else(|| value.as_u64().map(|id| id.to_string()))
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
