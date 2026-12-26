use iroh_blobs::protocol::GetRequest;
use std::{
    collections::{HashMap, HashSet},
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc,
    },
};
mod progress;
use progress::PayloadCounter;

use iroh_blobs::{
    provider::events::{ProviderMessage, RequestUpdate},
    Hash,
};
use serde_json::json;
use tokio::sync::mpsc;

use super::CoreInner;
use crate::access_policy::AccessLease;

// This is the exact request made by get_hash_seq_and_sizes. Reading
// each last chunk reports an end offset equal to the full blob length.
fn is_size_probe(request: &iroh_blobs::protocol::GetRequest) -> bool {
    use iroh_blobs::protocol::{ChunkRanges, ChunkRangesExt, ChunkRangesSeq};
    request.ranges
        == ChunkRangesSeq::from_ranges_infinite([ChunkRanges::all(), ChunkRanges::last_chunk()])
}

/// Access checks and legacy events use the wire ID. Clients need the
/// public identity. Keep both with the owner, including after a restart.
#[derive(Debug, PartialEq, Eq, Hash)]
pub(super) struct ShareOwner {
    pub(super) protocol_id: u64,
    identity: crate::TransferIdentity,
}

impl ShareOwner {
    pub(super) fn invitation(id: u64) -> Self {
        Self {
            protocol_id: id,
            identity: crate::TransferIdentity::Invitation { id },
        }
    }

    pub(super) fn targeted(protocol_id: u64, id: &str) -> Self {
        Self {
            protocol_id,
            identity: crate::TransferIdentity::Targeted { id: id.to_owned() },
        }
    }
}

#[derive(Default)]
pub(super) struct ShareIndex(HashMap<Hash, HashSet<Arc<ShareOwner>>>);

impl ShareIndex {
    pub(super) fn register(&mut self, owner: ShareOwner, hashes: impl IntoIterator<Item = Hash>) {
        let owner = Arc::new(owner);
        for hash in hashes {
            self.0.entry(hash).or_default().insert(owner.clone());
        }
    }

    pub(super) fn unregister(&mut self, protocol_id: u64) {
        self.0.retain(|_, owners| {
            owners.retain(|owner| owner.protocol_id != protocol_id);
            !owners.is_empty()
        });
    }

    pub(super) fn owners(&self, hash: Hash) -> Vec<Arc<ShareOwner>> {
        self.0.get(&hash).into_iter().flatten().cloned().collect()
    }
}

pub(super) struct ProviderAccess {
    owner: Option<Arc<ShareOwner>>,
    // Every requested hash needs at least one of its original grants.
    grants: Vec<Vec<AccessLease>>,
    progress: Option<(String, Arc<AtomicU64>)>,
}

#[derive(Debug, PartialEq, Eq)]
pub(crate) enum RequestStreamOutcome {
    TerminalUpdateReceived,
    Aborted,
}

pub(crate) async fn consume_request_updates(
    mut rx: irpc::channel::mpsc::Receiver<RequestUpdate>,
    mut handle_update: impl FnMut(RequestUpdate),
) -> RequestStreamOutcome {
    let mut terminal_update_received = false;
    while let Ok(Some(update)) = rx.recv().await {
        terminal_update_received |= matches!(
            update,
            RequestUpdate::Completed(_) | RequestUpdate::Aborted(_)
        );
        handle_update(update);
    }
    if terminal_update_received {
        RequestStreamOutcome::TerminalUpdateReceived
    } else {
        RequestStreamOutcome::Aborted
    }
}

impl ProviderAccess {
    fn permitted(&self) -> bool {
        self.grants
            .iter()
            .all(|alternatives| alternatives.iter().any(AccessLease::is_active))
    }
}

impl CoreInner {
    pub(super) async fn sender_progress(&self) -> Vec<crate::SenderProgress> {
        let requests = self.provider_requests.lock().await;
        requests
            .iter()
            .filter(|(_, access)| access.permitted())
            .filter_map(|(&(connection_id, request_id), access)| {
                let (receiver_key, bytes) = access.progress.as_ref()?;
                let request_payload_bytes = bytes.load(Ordering::Relaxed);
                // Metadata and the initial size probe carry no file bytes.
                if request_payload_bytes == 0 {
                    return None;
                }
                Some(crate::SenderProgress {
                    transfer: access.owner.as_ref()?.identity.clone(),
                    receiver_key: receiver_key.clone(),
                    connection_id,
                    request_id,
                    request_payload_bytes,
                })
            })
            .collect()
    }

    pub(super) async fn spawn_provider_event_task(
        self: &Arc<Self>,
        mut rx: mpsc::Receiver<ProviderMessage>,
    ) {
        let core = self.clone();
        let task = tokio::spawn(async move {
            while let Some(message) = rx.recv().await {
                core.handle_provider_message(message).await;
            }
        });
        *self.provider_task.lock().await = Some(task);
    }

    pub(super) async fn handle_provider_message(self: &Arc<Self>, message: ProviderMessage) {
        match message {
            ProviderMessage::ClientConnected(message) => {
                self.emit_endpoint(
                    "provider",
                    "client-connected",
                    json!({
                        "connection_id": message.inner.connection_id,
                        "endpoint_id": message.inner.endpoint_id.map(|id| id.to_string()),
                    }),
                );
                if let Some(endpoint_id) = message.inner.endpoint_id {
                    self.connection_endpoints
                        .lock()
                        .await
                        .insert(message.inner.connection_id, endpoint_id.to_string());
                }
                let _ = message.tx.send(Ok(())).await;
            }
            ProviderMessage::ClientConnectedNotify(message) => {
                self.emit_endpoint(
                    "provider",
                    "client-connected",
                    json!({
                        "connection_id": message.inner.connection_id,
                        "endpoint_id": message.inner.endpoint_id.map(|id| id.to_string()),
                    }),
                );
                if let Some(endpoint_id) = message.inner.endpoint_id {
                    self.connection_endpoints
                        .lock()
                        .await
                        .insert(message.inner.connection_id, endpoint_id.to_string());
                }
            }
            ProviderMessage::ConnectionClosed(message) => {
                self.connection_endpoints
                    .lock()
                    .await
                    .remove(&message.inner.connection_id);
                self.emit_endpoint(
                    "provider",
                    "connection-closed",
                    json!({ "connection_id": message.inner.connection_id }),
                );
            }
            ProviderMessage::GetRequestReceived(message) => {
                match self
                    .authorize_hashes(&[message.inner.request.hash], message.inner.connection_id)
                    .await
                {
                    Ok(transfer_ids) => {
                        self.track_request_updates(
                            transfer_ids,
                            message.inner.connection_id,
                            message.inner.request_id,
                            message.rx,
                            Some(message.inner.request),
                        )
                        .await;
                        let _ = message.tx.send(Ok(())).await;
                    }
                    Err(reason) => {
                        self.emit_denied_request(
                            message.inner.connection_id,
                            message.inner.request_id,
                            reason,
                        );
                        let _ = message
                            .tx
                            .send(Err(iroh_blobs::provider::events::AbortReason::Permission))
                            .await;
                    }
                }
            }
            ProviderMessage::GetRequestReceivedNotify(message) => {
                if let Ok(transfer_ids) = self
                    .authorize_hashes(&[message.inner.request.hash], message.inner.connection_id)
                    .await
                {
                    self.track_request_updates(
                        transfer_ids,
                        message.inner.connection_id,
                        message.inner.request_id,
                        message.rx,
                        Some(message.inner.request.clone()),
                    )
                    .await;
                }
            }
            ProviderMessage::GetManyRequestReceived(message) => {
                match self
                    .authorize_hashes(&message.inner.request.hashes, message.inner.connection_id)
                    .await
                {
                    Ok(transfer_ids) => {
                        self.track_request_updates(
                            transfer_ids,
                            message.inner.connection_id,
                            message.inner.request_id,
                            message.rx,
                            None,
                        )
                        .await;
                        let _ = message.tx.send(Ok(())).await;
                    }
                    Err(reason) => {
                        self.emit_denied_request(
                            message.inner.connection_id,
                            message.inner.request_id,
                            reason,
                        );
                        let _ = message
                            .tx
                            .send(Err(iroh_blobs::provider::events::AbortReason::Permission))
                            .await;
                    }
                }
            }
            ProviderMessage::GetManyRequestReceivedNotify(message) => {
                if let Ok(transfer_ids) = self
                    .authorize_hashes(&message.inner.request.hashes, message.inner.connection_id)
                    .await
                {
                    self.track_request_updates(
                        transfer_ids,
                        message.inner.connection_id,
                        message.inner.request_id,
                        message.rx,
                        None,
                    )
                    .await;
                }
            }
            ProviderMessage::ObserveRequestReceived(message) => {
                // Observe can leak presence of content; use the same ACL as get.
                match self
                    .authorize_hashes(&[message.inner.request.hash], message.inner.connection_id)
                    .await
                {
                    Ok(_) => {
                        self.emit_endpoint(
                            "provider",
                            "observe-request",
                            json!({
                                "connection_id": message.inner.connection_id,
                                "request_id": message.inner.request_id,
                            }),
                        );
                        let _ = message.tx.send(Ok(())).await;
                    }
                    Err(reason) => {
                        self.emit_endpoint(
                            "provider",
                            "observe-denied",
                            json!({
                                "connection_id": message.inner.connection_id,
                                "request_id": message.inner.request_id,
                                "reason": reason,
                            }),
                        );
                        let _ = message
                            .tx
                            .send(Err(iroh_blobs::provider::events::AbortReason::Permission))
                            .await;
                    }
                }
            }
            ProviderMessage::ObserveRequestReceivedNotify(message) => {
                self.emit_endpoint(
                    "provider",
                    "observe-request",
                    json!({
                        "connection_id": message.inner.connection_id,
                        "request_id": message.inner.request_id,
                    }),
                );
            }
            ProviderMessage::Throttle(message) => {
                let key = (message.inner.connection_id, message.inner.request_id);
                let decision = if self.provider_request_is_active(key).await {
                    Ok(())
                } else {
                    Err(iroh_blobs::provider::events::AbortReason::Permission)
                };
                let _ = message.tx.send(decision).await;
            }
            ProviderMessage::PushRequestReceived(message) => {
                let _ = message
                    .tx
                    .send(Err(iroh_blobs::provider::events::AbortReason::Permission))
                    .await;
                self.emit_denied_request(
                    message.inner.connection_id,
                    message.inner.request_id,
                    "push-not-supported",
                );
            }
            ProviderMessage::PushRequestReceivedNotify(message) => {
                self.emit_denied_request(
                    message.inner.connection_id,
                    message.inner.request_id,
                    "push-not-supported",
                );
            }
        }
    }

    fn emit_denied_request(&self, connection_id: u64, request_id: u64, reason: &'static str) {
        self.emit_endpoint(
            "provider",
            "request-denied",
            json!({
                "connection_id": connection_id,
                "request_id": request_id,
                "reason": reason,
            }),
        );
    }

    #[cfg(test)]
    pub(super) async fn register_provider_request_for_test(&self, transfer_id: u64) {
        let lease = self
            .access_policy
            .authorize(transfer_id, Some("test-peer"))
            .await
            .unwrap();
        self.provider_requests.lock().await.insert(
            (1, 1),
            ProviderAccess {
                owner: Some(Arc::new(ShareOwner::invitation(transfer_id))),
                grants: vec![vec![lease]],
                progress: None,
            },
        );
    }

    pub(super) async fn provider_request_is_active(&self, key: (u64, u64)) -> bool {
        self.provider_requests
            .lock()
            .await
            .get(&key)
            .is_some_and(|request| request.permitted())
    }

    /// All requested hashes need a live authorization. The wire identifies
    /// content, so only attribute progress when one transfer explains it.
    async fn authorize_hashes(
        &self,
        hashes: &[Hash],
        connection_id: u64,
    ) -> Result<ProviderAccess, &'static str> {
        if hashes.is_empty() {
            return Err("empty-request");
        }
        let endpoint = self
            .connection_endpoints
            .lock()
            .await
            .get(&connection_id)
            .cloned()
            .ok_or("missing-endpoint-id")?;
        let mut owners = HashSet::new();
        let mut grants = Vec::with_capacity(hashes.len());
        for hash in hashes {
            let mut last_reason = "unknown-hash";
            let mut leases = Vec::new();
            let candidates = self.share_index.lock().await.owners(*hash);
            for owner in candidates {
                match self
                    .access_policy
                    .authorize(owner.protocol_id, Some(&endpoint))
                    .await
                {
                    Ok(lease) => {
                        leases.push(lease);
                        owners.insert(owner);
                    }
                    Err(reason) => last_reason = reason,
                }
            }
            if leases.is_empty() {
                return Err(last_reason);
            }
            grants.push(leases);
        }
        Ok(ProviderAccess {
            owner: if owners.len() == 1 {
                owners.into_iter().next()
            } else {
                None
            },
            grants,
            progress: None,
        })
    }

    async fn track_request_updates(
        self: &Arc<Self>,
        mut access: ProviderAccess,
        connection_id: u64,
        request_id: u64,
        rx: irpc::channel::mpsc::Receiver<RequestUpdate>,
        request: Option<GetRequest>,
    ) {
        // Request update tasks are tied to individual provider streams.  Router
        // shutdown closes those streams; only the long-lived provider receiver
        // is tracked directly for explicit shutdown.
        //
        // Attach the remote endpoint id when known so the send UI can attribute
        // byte progress to a specific receiver (not just an opaque connection).
        let endpoint_id = self
            .connection_endpoints
            .lock()
            .await
            .get(&connection_id)
            .cloned();
        let transfer_id = access.owner.as_ref().map(|owner| owner.protocol_id);
        let request_key = (connection_id, request_id);
        let probe = request.as_ref().is_some_and(is_size_probe);
        let bytes = Arc::new(AtomicU64::new(0));
        if !probe && request.is_some() {
            if let Some(peer) = &endpoint_id {
                access.progress = Some((crate::receiver_progress_key(peer.clone()), bytes.clone()));
            }
        }
        let was_idle = {
            let mut requests = self.provider_requests.lock().await;
            let was_idle = requests.is_empty();
            requests.insert(request_key, access);
            was_idle
        };
        if was_idle {
            self.emit_endpoint("runtime_obligation", "outgoing-work-changed", json!({}));
        }
        let core = self.clone();
        tokio::spawn(async move {
            // The probe marker keeps legacy observers synchronized without
            // ever treating last-chunk offsets as transferred payload.
            let emit = |kind: &str, offset: Option<u64>| {
                if let Some(id) = transfer_id {
                    core.emit_transfer(
                        id,
                        "send",
                        "transfer",
                        kind,
                        json!({
                            "connection_id": connection_id, "request_id": request_id,
                            "endpoint_id": endpoint_id, "size_probe": probe,
                            "end_offset": offset, "payload_bytes": offset,
                        }),
                    );
                }
            };
            let mut counter = PayloadCounter::default();
            let mut sample = crate::event_hub::ProgressSampler::default();
            let mut published = None;
            let mut started = false;
            if probe {
                emit("started", None);
            }
            let outcome = consume_request_updates(rx, |update| {
                let Some(request) = request.as_ref().filter(|_| !probe) else {
                    return;
                };
                match update {
                    RequestUpdate::Started(blob) => {
                        counter.begin(blob.index, blob.size, &request.ranges);
                        if !started && counter.is_payload() {
                            started = true;
                            emit("started", None);
                        }
                    }
                    RequestUpdate::Progress(update) if counter.is_payload() => {
                        let sent = counter.advance(update.end_offset);
                        bytes.store(sent, Ordering::Relaxed);
                        if sample.due(false) {
                            emit("progress", Some(sent));
                            published = Some(sent);
                        }
                    }
                    RequestUpdate::Progress(_) => {}
                    RequestUpdate::Completed(_) if started => {
                        let sent = counter.finish();
                        bytes.store(sent, Ordering::Relaxed);
                        if published != Some(sent) {
                            emit("progress", Some(sent));
                        }
                        emit("completed", Some(sent));
                    }
                    RequestUpdate::Completed(_) => {}
                    RequestUpdate::Aborted(_) => {
                        if started {
                            emit("aborted", None);
                        }
                    }
                }
            })
            .await;
            let became_idle = {
                let mut requests = core.provider_requests.lock().await;
                requests.remove(&request_key);
                requests.is_empty()
            };
            if became_idle {
                core.emit_endpoint("runtime_obligation", "outgoing-work-changed", json!({}));
            }
            if started && outcome == RequestStreamOutcome::Aborted {
                emit("aborted", None);
            }
        });
    }
}

#[test]
fn last_chunk_probes_are_distinct_from_payload_requests() {
    use iroh_blobs::protocol::{ChunkRanges, ChunkRangesExt, ChunkRangesSeq, GetRequest};
    let hash = Hash::new(b"collection");
    let probe = GetRequest::new(
        hash,
        ChunkRangesSeq::from_ranges_infinite([ChunkRanges::all(), ChunkRanges::last_chunk()]),
    );
    assert!(is_size_probe(&probe));
    assert!(!is_size_probe(&GetRequest::all(hash)));
    assert!(!is_size_probe(&GetRequest::blob(hash)));
}

#[tokio::test]
async fn each_hash_needs_one_remaining_authorized_owner() {
    use crate::{access_policy::AccessPolicy, TransferAccessMode};
    let policy = AccessPolicy::new([]);
    for id in 1..=3 {
        policy.set_mode(id, TransferAccessMode::Public).await;
    }
    let grant = |id| policy.authorize(id, Some("receiver"));
    let request = ProviderAccess {
        owner: None,
        progress: None,
        grants: vec![
            vec![grant(1).await.unwrap(), grant(2).await.unwrap()],
            vec![grant(3).await.unwrap()],
        ],
    };
    policy.remove_transfer(1).await;
    assert!(request.permitted());
    policy.remove_transfer(3).await;
    assert!(!request.permitted(), "the second hash lost its only grant");
    policy.set_mode(3, TransferAccessMode::Public).await;
    assert!(
        !request.permitted(),
        "a new share must not revive an old request"
    );
}
