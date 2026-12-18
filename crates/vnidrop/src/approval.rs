use std::{collections::HashMap, future::Future, sync::Arc, time::Duration};

use serde::{Deserialize, Serialize};
use serde_json::json;
use tokio::sync::{oneshot, Mutex};
use uuid::Uuid;

use crate::{
    access_policy::{AccessDecision, AccessPolicy, APPROVAL_SESSION_TTL_MS},
    api::LocalPlatform,
    blocked_devices::BlockStore,
    event_hub::EventHub,
    handshake::{
        DeliveryFailureReceipt, DeliveryReceipt, DeliveryReceiptResponse, HandshakeResponse,
        RequestTransfer,
    },
    invitation::{DeliveryCompletion, ReceiverRequestInsert, Repository},
    pairing_eligibility::PairingEligibilityService,
    transfer_state::ReceiverRequestStatus,
    util::now_ms,
};

const APPROVAL_TTL_MS: i64 = APPROVAL_SESSION_TTL_MS;
const APPROVAL_WAIT_TIMEOUT: Duration = Duration::from_secs(120);

#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct ApprovalDecision {
    pub(crate) request_id: String,
    pub(crate) accepted: bool,
    pub(crate) reason: Option<String>,
}

struct PendingApproval {
    transfer: u64,
    peer: String,
    answer: oneshot::Sender<ApprovalDecision>,
}

fn has_approval_capacity(
    pending: &HashMap<String, PendingApproval>,
    limit: usize,
    peer: &str,
    transfer: u64,
) -> bool {
    if pending.len() >= limit {
        return false;
    }
    let mut from_peer = 0;
    for request in pending.values().filter(|request| request.peer == peer) {
        if request.transfer == transfer {
            return false;
        }
        from_peer += 1;
    }
    // Reserve room for at least one other peer unless capacity is one.
    from_peer < limit.saturating_sub(1).max(1)
}

#[derive(Clone)]
pub(crate) struct ApprovalService {
    repository: Repository,
    blocked: BlockStore,
    event_hub: Arc<EventHub>,
    access_policy: Arc<AccessPolicy>,
    pending: Arc<Mutex<HashMap<String, PendingApproval>>>,
    max_pending: usize,
    max_metadata_bytes: u64,
    pairing_eligibility: Option<PairingEligibilityService>,
    relationships: Option<Arc<crate::device_relationship::DeviceRelationshipService>>,
    local_platform: LocalPlatform,
}

impl ApprovalService {
    pub(crate) async fn complete_delivery(
        &self,
        remote_endpoint_id: String,
        receipt: DeliveryReceipt,
    ) -> DeliveryReceiptResponse {
        let token_hash = receipt_token_hash(&receipt.token);
        match self
            .repository
            .complete_receiver_delivery(
                &receipt.request_id,
                receipt.transfer_id,
                &remote_endpoint_id,
                &token_hash,
            )
            .await
        {
            Ok(DeliveryCompletion::AlreadyRecorded) => DeliveryReceiptResponse::Recorded,
            Ok(DeliveryCompletion::Recorded {
                remote_display_name,
                remote,
            }) => {
                if let (Some(eligibility), Ok(false)) = (
                    &self.pairing_eligibility,
                    self.blocked.is_blocked(&remote_endpoint_id).await,
                ) {
                    if let Err(error) = eligibility
                        .activate_after_completed_transfer(
                            &remote_endpoint_id,
                            remote_display_name.as_deref(),
                            remote,
                            &receipt.request_id,
                            &receipt.token,
                        )
                        .await
                    {
                        tracing::warn!(%error, "failed to activate pairing eligibility after delivery");
                    }
                }
                self.event_hub.emit_transfer(
					receipt.transfer_id,
					"send",
					"delivery",
					"receiver-completed",
					json!({ "request_id": receipt.request_id, "remote_endpoint_id": remote_endpoint_id }),
				);
                DeliveryReceiptResponse::Recorded
            }
            Err(error) => {
                tracing::warn!(%error, "rejected receiver delivery receipt");
                DeliveryReceiptResponse::Rejected {
                    reason: "invalid-receipt".to_string(),
                }
            }
        }
    }

    pub(crate) async fn fail_delivery(
        &self,
        remote_endpoint_id: String,
        receipt: DeliveryFailureReceipt,
    ) -> DeliveryReceiptResponse {
        let token_hash = receipt_token_hash(&receipt.token);
        let max_reason_bytes = usize::try_from(self.max_metadata_bytes).unwrap_or(usize::MAX);
        let reason = &receipt.reason[..receipt.reason.floor_char_boundary(max_reason_bytes)];
        match self
            .repository
            .fail_receiver_delivery(
                &receipt.request_id,
                receipt.transfer_id,
                &remote_endpoint_id,
                &token_hash,
                reason,
            )
            .await
        {
            Ok(false) => DeliveryReceiptResponse::Recorded,
            Ok(true) => {
                self.event_hub.emit_transfer(
                    receipt.transfer_id,
                    "send",
                    "delivery",
                    "receiver-failed",
                    json!({
                        "request_id": receipt.request_id,
                        "remote_endpoint_id": remote_endpoint_id,
                        "reason": reason,
                    }),
                );
                DeliveryReceiptResponse::Recorded
            }
            Err(error) => {
                tracing::warn!(%error, "rejected receiver delivery failure");
                DeliveryReceiptResponse::Rejected {
                    reason: "invalid-receipt".to_string(),
                }
            }
        }
    }

    pub(crate) fn new(
        repository: Repository,
        blocked: BlockStore,
        event_hub: Arc<EventHub>,
        access_policy: Arc<AccessPolicy>,
        max_pending: usize,
        max_metadata_bytes: u64,
        pairing_eligibility: Option<PairingEligibilityService>,
    ) -> Self {
        Self {
            repository,
            blocked,
            event_hub,
            access_policy,
            pending: Arc::new(Mutex::new(HashMap::new())),
            max_pending,
            max_metadata_bytes,
            pairing_eligibility,
            relationships: None,
            local_platform: LocalPlatform::default(),
        }
    }

    pub(crate) fn with_relationships(
        mut self,
        service: Arc<crate::device_relationship::DeviceRelationshipService>,
    ) -> Self {
        self.relationships = Some(service);
        self
    }

    /// The platform this core reports to receivers; the runtime sets it.
    pub(crate) fn local_platform(&self) -> &LocalPlatform {
        &self.local_platform
    }

    pub(crate) async fn refuse_pending(
        &self,
        transfer_id: u64,
        reason: &str,
    ) -> anyhow::Result<()> {
        let mut pending = self.pending.lock().await;
        for id in self
            .repository
            .refuse_pending_requests(transfer_id, reason)
            .await?
        {
            if let Some(sender) = pending.remove(&id) {
                let _ = sender.answer.send(ApprovalDecision {
                    request_id: id,
                    accepted: false,
                    reason: Some(reason.to_owned()),
                });
            }
        }
        Ok(())
    }

    pub(crate) async fn respond(
        &self,
        request_id: String,
        accepted: bool,
        reason: Option<String>,
    ) -> anyhow::Result<()> {
        let mut pending = self.pending.lock().await;
        // A request no longer waiting (withdrawn by the receiver, or timed
        // out) keeps its recorded outcome: nobody is left to receive an answer.
        if !pending.contains_key(&request_id) {
            return Ok(());
        }
        let status = if accepted {
            ReceiverRequestStatus::Accepted
        } else {
            ReceiverRequestStatus::Refused
        };
        self.repository
            .update_receiver_request_status(&request_id, status, reason.as_deref())
            .await?;

        if let Some(sender) = pending.remove(&request_id) {
            let _ = sender.answer.send(ApprovalDecision {
                request_id,
                accepted,
                reason,
            });
        }

        Ok(())
    }

    /// `receiver_gone` resolves when the receiver can no longer hear the answer
    /// (its connection closed); a request still awaiting approval is withdrawn.
    pub(crate) async fn request_transfer(
        &self,
        remote_endpoint_id: String,
        request: RequestTransfer,
        receiver_gone: impl Future<Output = ()>,
    ) -> HandshakeResponse {
        if self
            .blocked
            .is_blocked(&remote_endpoint_id)
            .await
            .unwrap_or(true)
        {
            // Indistinguishable from other refusals so probing cannot detect blocks.
            return HandshakeResponse::Denied {
                reason: "not-accepted".to_owned(),
            };
        }
        let metadata_values = [
            request.transfer_hash.as_str(),
            request.transfer_name.as_str(),
            request.receiver_name.as_deref().unwrap_or_default(),
            request.receiver_device_name.as_deref().unwrap_or_default(),
            request.app_version.as_str(),
        ];
        if metadata_values
            .iter()
            .any(|value| value.len() as u64 > self.max_metadata_bytes)
        {
            return HandshakeResponse::Denied {
                reason: "metadata-too-large".to_owned(),
            };
        }
        match self
            .repository
            .send_exists(request.transfer_id, &request.transfer_hash)
            .await
        {
            Ok(true) => {}
            Ok(false) => {
                return HandshakeResponse::Denied {
                    reason: "unknown-transfer".to_owned(),
                };
            }
            Err(error) => {
                tracing::error!(%error, "failed to validate handshake transfer request");
                return HandshakeResponse::Denied {
                    reason: "repository-error".to_owned(),
                };
            }
        }

        self.event_hub.emit_transfer(
            request.transfer_id,
            "send",
            "handshake",
            "transfer-requested",
            json!({
                "remote_endpoint_id": remote_endpoint_id,
                "request": request,
            }),
        );

        if let Some(relationships) = &self.relationships {
            relationships
                .retry_revoke_on_contact(&remote_endpoint_id, None)
                .await;
        }
        // Public and already-approved shares can skip a second sender decision.
        if self
            .access_policy
            .decide(request.transfer_id, Some(&remote_endpoint_id))
            .await
            == AccessDecision::Allow
        {
            self.allow_without_sender_decision(remote_endpoint_id, request)
                .await
        } else {
            self.wait_for_sender_decision(remote_endpoint_id, request, receiver_gone)
                .await
        }
    }

    async fn fail_unissued_approval(&self, request_id: &str, reason: &str) {
        if let Err(error) = self
            .repository
            .fail_unissued_approval(request_id, reason)
            .await
        {
            tracing::warn!(%error, "could not record failed approval");
        }
    }

    async fn allow_without_sender_decision(
        &self,
        remote_endpoint_id: String,
        request: RequestTransfer,
    ) -> HandshakeResponse {
        let request_id = Uuid::new_v4().to_string();
        if self
            .repository
            .insert_receiver_request(ReceiverRequestInsert {
                id: &request_id,
                transfer_id: request.transfer_id,
                remote_endpoint_id: &remote_endpoint_id,
                transfer_name: &request.transfer_name,
                receiver_name: request.receiver_name.as_deref(),
                receiver_device_name: request.receiver_device_name.as_deref(),
                receiver_platform: request.receiver_platform,
                receiver_form_factor: request.receiver_form_factor,
                app_version: &request.app_version,
            })
            .await
            .is_err()
            || self
                .repository
                .update_receiver_request_status(&request_id, ReceiverRequestStatus::Accepted, None)
                .await
                .is_err()
        {
            return self
                .deny(request.transfer_id, remote_endpoint_id, "repository-error")
                .await;
        }
        let token = Uuid::new_v4().to_string();
        if self
            .repository
            .set_receiver_receipt_token(&request_id, &receipt_token_hash(&token))
            .await
            .is_err()
        {
            self.fail_unissued_approval(&request_id, "repository-error")
                .await;
            return self
                .deny(request.transfer_id, remote_endpoint_id, "repository-error")
                .await;
        }
        let expires_at = now_ms() + APPROVAL_TTL_MS;
        self.event_hub.emit_transfer(
            request.transfer_id,
            "send",
            "access",
            "receiver-auto-approved",
            json!({
                "remote_endpoint_id": remote_endpoint_id,
                "expires_at": expires_at,
            }),
        );
        HandshakeResponse::Approved {
            request_id,
            token,
            expires_at,
            sender_name: self
                .repository
                .send_sender_name(request.transfer_id, &request.transfer_hash)
                .await
                .unwrap_or(None),
            sender_platform: self.local_platform.get(),
            sender_form_factor: self.local_platform.form_factor(),
        }
    }

    async fn wait_for_sender_decision(
        &self,
        remote_endpoint_id: String,
        request: RequestTransfer,
        receiver_gone: impl Future<Output = ()>,
    ) -> HandshakeResponse {
        let request_id = Uuid::new_v4().to_string();
        let (tx, mut rx) = oneshot::channel();
        let mut pending = self.pending.lock().await;
        if !has_approval_capacity(
            &pending,
            self.max_pending,
            &remote_endpoint_id,
            request.transfer_id,
        ) {
            drop(pending);
            return self
                .deny(
                    request.transfer_id,
                    remote_endpoint_id,
                    "too-many-pending-approvals",
                )
                .await;
        }
        pending.insert(
            request_id.clone(),
            PendingApproval {
                transfer: request.transfer_id,
                peer: remote_endpoint_id.clone(),
                answer: tx,
            },
        );
        drop(pending);

        let insert_result = self
            .repository
            .insert_receiver_request(ReceiverRequestInsert {
                id: &request_id,
                transfer_id: request.transfer_id,
                remote_endpoint_id: &remote_endpoint_id,
                transfer_name: &request.transfer_name,
                receiver_name: request.receiver_name.as_deref(),
                receiver_device_name: request.receiver_device_name.as_deref(),
                receiver_platform: request.receiver_platform,
                receiver_form_factor: request.receiver_form_factor,
                app_version: &request.app_version,
            })
            .await;

        if let Err(error) = insert_result {
            self.pending.lock().await.remove(&request_id);
            tracing::error!(%error, "failed to persist receiver request");
            return self
                .deny(request.transfer_id, remote_endpoint_id, "repository-error")
                .await;
        }

        // Stop may have drained requests between the initial access check and registration.
        if !self
            .repository
            .send_exists(request.transfer_id, &request.transfer_hash)
            .await
            .unwrap_or(false)
        {
            let _ = self
                .respond(request_id.clone(), false, Some("share-stopped".into()))
                .await;
            return self
                .deny(request.transfer_id, remote_endpoint_id, "share-stopped")
                .await;
        }

        self.event_hub.emit_transfer(
            request.transfer_id,
            "send",
            "approval",
            "receiver-requested",
            json!({
                "request_id": request_id,
                "remote_endpoint_id": remote_endpoint_id,
                "receiver_name": request.receiver_name,
                "receiver_device_name": request.receiver_device_name,
                "transfer_name": request.transfer_name,
            }),
        );

        let decision = tokio::select! {
            biased;
            decision = &mut rx => decision.ok(),
            _ = tokio::time::sleep(APPROVAL_WAIT_TIMEOUT) => {
                // respond() holds this lock through the durable write and send.
                // Honor a decision that won the lock before the deadline.
                let expired = self.pending.lock().await.remove(&request_id).is_some();
                if expired { None } else { rx.await.ok() }
            },
            () = receiver_gone => {
                return self.withdraw(request.transfer_id, &request_id, remote_endpoint_id).await;
            }
        };
        match decision {
            Some(decision) if decision.accepted => {
                let token = Uuid::new_v4().to_string();
                let expires_at = now_ms() + APPROVAL_TTL_MS;
                if let Err(error) = self
                    .repository
                    .set_receiver_receipt_token(&decision.request_id, &receipt_token_hash(&token))
                    .await
                {
                    tracing::error!(%error, "failed to attach delivery receipt token");
                    self.fail_unissued_approval(&decision.request_id, "repository-error")
                        .await;
                    return HandshakeResponse::Denied {
                        reason: "repository-error".to_string(),
                    };
                }
                if !self
                    .access_policy
                    .approve_endpoint_until(
                        request.transfer_id,
                        remote_endpoint_id.clone(),
                        Some(expires_at),
                    )
                    .await
                {
                    self.fail_unissued_approval(&decision.request_id, "not-accepted")
                        .await;
                    return self
                        .deny(request.transfer_id, remote_endpoint_id, "not-accepted")
                        .await;
                }
                self.event_hub.emit_transfer(
                    request.transfer_id,
                    "send",
                    "approval",
                    "receiver-accepted",
                    json!({
                        "request_id": decision.request_id,
                        "remote_endpoint_id": remote_endpoint_id,
                        "expires_at": expires_at,
                    }),
                );
                HandshakeResponse::Approved {
                    request_id: decision.request_id,
                    token,
                    expires_at,
                    sender_name: self
                        .repository
                        .send_sender_name(request.transfer_id, &request.transfer_hash)
                        .await
                        .unwrap_or(None),
                    sender_platform: self.local_platform.get(),
                    sender_form_factor: self.local_platform.form_factor(),
                }
            }
            Some(decision) => {
                self.deny(
                    request.transfer_id,
                    remote_endpoint_id,
                    decision
                        .reason
                        .unwrap_or_else(|| "sender-refused".to_string()),
                )
                .await
            }
            None => {
                let _ = self
                    .repository
                    .update_receiver_request_status(
                        &request_id,
                        ReceiverRequestStatus::Expired,
                        Some("approval timed out"),
                    )
                    .await;
                self.deny(request.transfer_id, remote_endpoint_id, "approval-timeout")
                    .await
            }
        }
    }

    /// The receiver left before the sender decided. A decision that raced in
    /// first already removed the pending entry, and the receiver cannot use
    /// it anyway, so only a still-pending request is marked and announced.
    async fn withdraw(
        &self,
        transfer_id: u64,
        request_id: &str,
        remote_endpoint_id: String,
    ) -> HandshakeResponse {
        let reason = "receiver-withdrew";
        if self.pending.lock().await.remove(request_id).is_some() {
            let _ = self
                .repository
                .update_receiver_request_status(
                    request_id,
                    ReceiverRequestStatus::Expired,
                    Some("receiver withdrew the request"),
                )
                .await;
            self.event_hub.emit_transfer(
                transfer_id,
                "send",
                "approval",
                "receiver-withdrew",
                json!({
                    "request_id": request_id,
                    "remote_endpoint_id": remote_endpoint_id,
                }),
            );
        }
        HandshakeResponse::Denied {
            reason: reason.to_owned(),
        }
    }

    async fn deny(
        &self,
        transfer_id: u64,
        remote_endpoint_id: String,
        reason: impl Into<String>,
    ) -> HandshakeResponse {
        let reason = reason.into();
        self.event_hub.emit_transfer(
            transfer_id,
            "send",
            "approval",
            "receiver-refused",
            json!({
                "remote_endpoint_id": remote_endpoint_id,
                "reason": reason,
            }),
        );
        HandshakeResponse::Denied { reason }
    }
}

fn receipt_token_hash(token: &str) -> String {
    blake3::hash(token.as_bytes()).to_hex().to_string()
}

#[test]
fn approval_capacity_prevents_duplicate_prompts_and_reserves_another_peer() {
    let pending = HashMap::from([(
        "request".to_owned(),
        PendingApproval {
            transfer: 1,
            peer: "alice".into(),
            answer: oneshot::channel().0,
        },
    )]);
    assert!(!has_approval_capacity(&pending, 64, "alice", 1));
    assert!(!has_approval_capacity(&pending, 2, "alice", 2));
    assert!(has_approval_capacity(&pending, 2, "bob", 1));
    assert!(!has_approval_capacity(&pending, 1, "bob", 1));
    assert!(has_approval_capacity(&HashMap::new(), 1, "bob", 1));
}
