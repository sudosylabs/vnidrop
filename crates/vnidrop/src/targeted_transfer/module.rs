//! Durable lifecycle authority for Targeted transfers.

use futures::future::BoxFuture;
use std::sync::Arc;

use iroh::RelayUrl;

mod inbound;

use crate::{
    api::{
        saved_device_capabilities, CoreLimits, CoreRelayMode, PendingTargetedOffer,
        TargetedPreparationStopOutcome, TargetedTransfer, TargetedTransferState,
    },
    device_relationship::DeviceRelationshipService,
    error::VnidropError,
    grant::Challenge,
    invitation::Repository,
    secure_secret::SecretCustody,
    ticket::relay_profiles_compatible,
    util::now_ms,
};

use super::store_outbox::TerminalChange;
use super::{
    authorization_custody::AuthorizationCustody,
    inbox::{TargetedOfferDecision, TargetedOfferInbox},
    protocol::{
        parse_offer_relay_urls, CancelTargetedOffer, CancelWireOfferResponse,
        CompleteTargetedTransfer, CompletionResponse, DeliverAuthorizationResponse,
        DeliverTargetedAuthorization, SubmitTargetedOffer, WireOfferResponse,
    },
    state_as_str, TargetedAuthorization, TargetedTransferRole, TargetedTransferRow,
    TargetedTransferStore,
};

pub(crate) trait TransferResources: Send + Sync {
    fn revoke<'a>(&'a self, row: &'a TargetedTransferRow) -> BoxFuture<'a, ()>;
    fn release_payload<'a>(&'a self, id: &'a str) -> BoxFuture<'a, Result<(), VnidropError>>;
}

pub(crate) type EmitLifecycle = Arc<dyn Fn(&str) + Send + Sync>;

pub(crate) struct TargetedTransferModuleConfig {
    pub(crate) store: TargetedTransferStore,
    pub(crate) relationships: Arc<DeviceRelationshipService>,
    pub(crate) inbox: TargetedOfferInbox,
    pub(crate) limits: CoreLimits,
    pub(crate) local_endpoint_id: String,
    pub(crate) relay_mode: CoreRelayMode,
    pub(crate) custom_relay_urls: Vec<RelayUrl>,
    pub(crate) repository: Repository,
    pub(crate) custody: Option<Arc<SecretCustody>>,
    pub(crate) resources: Arc<dyn TransferResources>,
    pub(crate) emit_lifecycle: EmitLifecycle,
}

struct TargetedProtocolAuthority {
    relationships: TargetedRelationshipAccess,
    inbox: TargetedOfferInbox,
    limits: CoreLimits,
    local_endpoint_id: String,
    relay_mode: CoreRelayMode,
    custom_relay_urls: Vec<RelayUrl>,
}

/// The Targeted module consults relationship authority without owning it.
struct TargetedRelationshipAccess(Arc<DeviceRelationshipService>);

impl TargetedRelationshipAccess {
    async fn require_saved(&self, endpoint_id: &str) -> Result<(), VnidropError> {
        self.0.require_saved(endpoint_id).await.map(|_| ())
    }

    async fn verify_saved_possession(
        &self,
        endpoint_id: &str,
        challenge: &Challenge,
        proof: &crate::device_relationship::WireProof,
        generation: u64,
        protocol_version: u16,
    ) -> Result<(), VnidropError> {
        self.0
            .verify_saved_possession(endpoint_id, challenge, proof, generation, protocol_version)
            .await
    }
}

#[derive(Clone)]
pub(crate) struct TargetedTransferModule {
    store: TargetedTransferStore,
    authorizations: AuthorizationCustody,
    protocol: Option<Arc<TargetedProtocolAuthority>>,
    resources: Arc<dyn TransferResources>,
    emit_lifecycle: EmitLifecycle,
}

#[cfg(test)]
impl TransferResources for std::sync::Mutex<Vec<String>> {
    fn revoke<'a>(&'a self, _: &'a TargetedTransferRow) -> BoxFuture<'a, ()> {
        Box::pin(async {})
    }

    fn release_payload<'a>(&'a self, id: &'a str) -> BoxFuture<'a, Result<(), VnidropError>> {
        Box::pin(async move {
            let mut cleaned = self.lock().expect("cleanup log");
            if !cleaned.iter().any(|entry| entry == id) {
                cleaned.push(id.to_owned());
            }
            Ok(())
        })
    }
}

impl TargetedTransferModule {
    pub(crate) fn new(config: TargetedTransferModuleConfig) -> Self {
        Self {
            store: config.store.clone(),
            authorizations: AuthorizationCustody::new(
                config.store,
                config.repository,
                config.custody,
                config.emit_lifecycle.clone(),
            ),
            protocol: Some(Arc::new(TargetedProtocolAuthority {
                relationships: TargetedRelationshipAccess(config.relationships),
                inbox: config.inbox,
                limits: config.limits,
                local_endpoint_id: config.local_endpoint_id,
                relay_mode: config.relay_mode,
                custom_relay_urls: config.custom_relay_urls,
            })),
            resources: config.resources,
            emit_lifecycle: config.emit_lifecycle,
        }
    }

    #[cfg(test)]
    pub(crate) fn for_test(
        store: TargetedTransferStore,
        cleaned: Arc<std::sync::Mutex<Vec<String>>>,
    ) -> Self {
        Self {
            authorizations: AuthorizationCustody::new(
                store.clone(),
                Repository::from_pool(store.pool.clone()),
                None,
                Arc::new(|_| {}),
            ),
            store,
            protocol: None,
            resources: cleaned,
            emit_lifecycle: Arc::new(|_| {}),
        }
    }

    fn protocol(&self) -> &TargetedProtocolAuthority {
        self.protocol
            .as_deref()
            .expect("Targeted wire authority is configured")
    }

    pub(crate) async fn get_row(
        &self,
        id: &str,
    ) -> Result<Option<TargetedTransferRow>, VnidropError> {
        self.store.get_row(id).await
    }

    pub(crate) async fn get(&self, id: &str) -> Result<Option<TargetedTransfer>, VnidropError> {
        self.store.get(id).await
    }

    pub(crate) async fn clear_terminal_history(&self) -> Result<(), VnidropError> {
        if self.store.clear_terminal_history().await? > 0 {
            (self.emit_lifecycle)("history-cleared");
        }
        Ok(())
    }

    pub(crate) async fn list(&self) -> Result<Vec<TargetedTransfer>, VnidropError> {
        self.store.list().await
    }

    pub(crate) async fn contains_protocol_id(&self, id: u64) -> Result<bool, VnidropError> {
        self.store.contains_protocol_id(id).await
    }

    pub(crate) async fn provider_obligation_count(&self) -> Result<u64, VnidropError> {
        self.store.count_sender_provider_obligations().await
    }

    pub(crate) async fn receiver_obligation_count(&self) -> Result<u64, VnidropError> {
        self.store.count_receiver_runtime_obligations().await
    }

    pub(crate) async fn register_sender(
        &self,
        row: &TargetedTransferRow,
    ) -> Result<(), VnidropError> {
        self.store.insert(row).await?;
        (self.emit_lifecycle)("created");
        self.store
            .set_state(
                &row.id,
                TargetedTransferState::Preparing,
                TargetedTransferState::Offering,
            )
            .await?;
        (self.emit_lifecycle)("offering");
        Ok(())
    }

    pub(crate) async fn transition(
        &self,
        id: &str,
        from: TargetedTransferState,
        to: TargetedTransferState,
        event: &str,
    ) -> Result<(), VnidropError> {
        self.store.set_state(id, from, to).await?;
        (self.emit_lifecycle)(event);
        Ok(())
    }

    pub(crate) async fn transition_from_any(
        &self,
        id: &str,
        to: TargetedTransferState,
        event: &str,
    ) -> Result<(), VnidropError> {
        self.store.set_state_from_any(id, to).await?;
        (self.emit_lifecycle)(event);
        Ok(())
    }

    pub(crate) async fn persist_accepted_offer_intent(
        &self,
        offer: &PendingTargetedOffer,
    ) -> Result<(), VnidropError> {
        self.store.persist_accepted_offer_intent(offer).await
    }

    pub(crate) async fn clear_accepted_offer_intent(&self, id: &str) -> Result<(), VnidropError> {
        self.store.clear_accepted_offer_intent(id).await
    }

    pub(crate) async fn clear_accepted_intent_if_sender(
        &self,
        id: &str,
        sender: &str,
    ) -> Result<(), VnidropError> {
        self.store.clear_accepted_intent_if_sender(id, sender).await
    }

    pub(crate) async fn list_accepted_intent_senders(
        &self,
    ) -> Result<Vec<(String, String)>, VnidropError> {
        self.store.list_accepted_intent_senders().await
    }

    pub(crate) async fn list_resumable_rows(
        &self,
    ) -> Result<Vec<TargetedTransferRow>, VnidropError> {
        self.store.list_resumable_rows().await
    }

    pub(crate) async fn list_resumable_sender_rows(
        &self,
    ) -> Result<Vec<TargetedTransferRow>, VnidropError> {
        self.store.list_resumable_sender_rows().await
    }

    pub(crate) async fn authorization_rows(
        &self,
    ) -> Result<Vec<TargetedTransferRow>, VnidropError> {
        self.store.authorization_rows().await
    }

    pub(crate) async fn clear_authorization(&self, id: &str) -> Result<(), VnidropError> {
        self.store.clear_authorization(id).await
    }

    pub(crate) async fn fail_resumable(&self, id: &str) -> Result<bool, VnidropError> {
        let changed = self.store.fail_resumable_and_clear_delivery(id).await?;
        if changed {
            (self.emit_lifecycle)("failed");
        }
        Ok(changed)
    }

    pub(crate) async fn transition_terminal(
        &self,
        id: &str,
        state: TargetedTransferState,
        notify_peer: bool,
    ) -> Result<TerminalChange, VnidropError> {
        let change = self
            .store
            .transition_terminal(id, state, notify_peer)
            .await?;
        if change != TerminalChange::Unchanged {
            (self.emit_lifecycle)(state_as_str(state));
        }
        Ok(change)
    }

    async fn reclaim(&self, row: &TargetedTransferRow) -> Result<(), VnidropError> {
        // Both are independently retryable. A failed unlink must not skip
        // removal of the protected credential.
        let payload = self.resources.release_payload(&row.id).await;
        self.authorizations.remove(row).await?;
        payload
    }

    async fn release(&self, row: &TargetedTransferRow) -> Result<(), VnidropError> {
        self.resources.revoke(row).await;
        self.reclaim(row).await
    }

    pub(crate) async fn terminate_local(
        &self,
        id: &str,
        state: TargetedTransferState,
    ) -> Result<Option<(TargetedTransferRow, TerminalChange)>, VnidropError> {
        let Some(row) = self.store.get_row(id).await? else {
            self.protocol().inbox.discard(id).await;
            self.store.clear_accepted_offer_intent(id).await?;
            return Ok(None);
        };
        let change = self.transition_terminal(id, state, true).await?;
        self.protocol().inbox.discard(id).await;
        // A no-op Cancel after completion must not consume the receipt or
        // send a new notice. Repeated terminal commands can finish cleanup.
        if (change != TerminalChange::Unchanged || row.state == state)
            && !self.store.completion_pending(id).await?
        {
            self.release(&row).await?;
        }
        Ok(Some((row, change)))
    }

    pub(crate) async fn cancel_by_peer(&self, peer: &str) -> Result<Vec<String>, VnidropError> {
        let ids = self.store.cancel_by_peer(peer).await?;
        for _id in &ids {
            (self.emit_lifecycle)("cancelled");
        }
        Ok(ids)
    }

    pub(crate) async fn terminate_peer(&self, peer: &str) -> Result<u64, VnidropError> {
        self.protocol().inbox.discard_from(peer).await;
        let mut rows = Vec::new();
        for id in self.store.ids_for_peer(peer).await? {
            if let Some(row) = self.store.get_row(&id).await? {
                rows.push(row);
            }
        }
        // Deny every live stream before the first fallible cleanup.
        for row in &rows {
            self.resources.revoke(row).await;
        }
        let cancelled = self.cancel_by_peer(peer).await?;
        let mut failure = None;
        for row in rows {
            if let Err(error) = self.reclaim(&row).await {
                failure.get_or_insert(error);
            }
        }
        failure.map_or(Ok(cancelled.len() as u64), Err)
    }

    pub(crate) async fn recover_in_flight(&self) -> Result<Vec<String>, VnidropError> {
        for row in self.store.fail_sender_preapproval_on_restart().await? {
            (self.emit_lifecycle)("failed");
            self.release(&row).await?;
        }
        let ids = self.store.mark_interrupted_in_flight().await?;
        for _id in &ids {
            (self.emit_lifecycle)("interrupted");
        }
        Ok(ids)
    }

    pub(crate) async fn stop_preparation(
        &self,
        id: &str,
    ) -> Result<TargetedPreparationStopOutcome, VnidropError> {
        let Some(row) = self.store.get_row(id).await? else {
            return Ok(TargetedPreparationStopOutcome::TransferAbandoned);
        };
        if matches!(
            row.state,
            TargetedTransferState::Completed
                | TargetedTransferState::Declined
                | TargetedTransferState::Cancelled
                | TargetedTransferState::Failed
                | TargetedTransferState::Deleted
        ) {
            return Ok(TargetedPreparationStopOutcome::AlreadyTerminal);
        }
        if self.store.abandon_sender_preapproval(id).await? {
            (self.emit_lifecycle)("abandoned");
            self.release(&row).await?;
            return Ok(TargetedPreparationStopOutcome::TransferAbandoned);
        }

        let Some(current) = self.store.get_row(id).await? else {
            return Ok(TargetedPreparationStopOutcome::TransferAbandoned);
        };
        if matches!(
            current.state,
            TargetedTransferState::Completed
                | TargetedTransferState::Declined
                | TargetedTransferState::Cancelled
                | TargetedTransferState::Failed
                | TargetedTransferState::Deleted
        ) {
            return Ok(TargetedPreparationStopOutcome::AlreadyTerminal);
        }
        let changed = self
            .transition_terminal(id, TargetedTransferState::Cancelled, true)
            .await?;
        Ok(if changed == TerminalChange::Terminated {
            self.release(&current).await?;
            TargetedPreparationStopOutcome::TransferCancelled
        } else {
            TargetedPreparationStopOutcome::AlreadyTerminal
        })
    }

    pub(crate) async fn persist_authorization(
        &self,
        authorization: TargetedAuthorization,
    ) -> Result<bool, VnidropError> {
        self.authorizations.persist_receiver(authorization).await
    }

    /// Applies a peer stop before cleanup, so approval/stop races fail closed.
    pub(crate) async fn cancel_from_peer(
        &self,
        remote_endpoint_id: &str,
        transfer_id: &str,
    ) -> Result<bool, VnidropError> {
        let Some(row) = self.store.get_row(transfer_id).await? else {
            self.store
                .clear_accepted_intent_if_sender(transfer_id, remote_endpoint_id)
                .await?;
            return Ok(true);
        };
        let remote_is_peer = match row.role {
            TargetedTransferRole::Sender => row.receiver_endpoint_id == remote_endpoint_id,
            TargetedTransferRole::Receiver => row.sender_endpoint_id == remote_endpoint_id,
        };
        if !remote_is_peer {
            return Ok(false);
        }
        // An authenticated sender stop is definitive. A generic v3 rejection
        // is not, since it also represents a temporary custody failure.
        if row.role == TargetedTransferRole::Receiver
            && matches!(
                row.state,
                TargetedTransferState::Completed | TargetedTransferState::Deleted
            )
        {
            self.clear_pending_completion(transfer_id).await?;
            return Ok(true);
        }
        if row.state == TargetedTransferState::Cancelled {
            self.release(&row).await?;
            return Ok(true);
        }
        if matches!(
            row.state,
            TargetedTransferState::Completed
                | TargetedTransferState::Declined
                | TargetedTransferState::Failed
                | TargetedTransferState::Deleted
        ) {
            return Ok(true);
        }
        let changed = self
            .store
            .transition_terminal(transfer_id, TargetedTransferState::Cancelled, false)
            .await?;
        if changed == TerminalChange::Terminated {
            (self.emit_lifecycle)("cancelled");
            self.release(&row).await?;
        }
        Ok(true)
    }

    pub(crate) async fn mark_sender_completed(
        &self,
        transfer_id: &str,
    ) -> Result<bool, VnidropError> {
        let changed = self.store.mark_sender_completed(transfer_id).await?;
        if changed {
            (self.emit_lifecycle)("completed");
        }
        Ok(changed)
    }

    pub(crate) async fn protect_sender_authorization(
        &self,
        authorization: &TargetedAuthorization,
    ) -> Result<(), VnidropError> {
        self.authorizations.protect_sender(authorization).await
    }

    pub(crate) async fn load_authorization(
        &self,
        row: &TargetedTransferRow,
    ) -> Result<Option<String>, VnidropError> {
        self.authorizations.load(row).await
    }

    pub(crate) async fn receive_output_identity(
        &self,
        id: &str,
        locator: &str,
    ) -> Result<Option<String>, VnidropError> {
        self.store.receive_output_identity(id, locator).await
    }

    pub(crate) async fn record_receive_output(
        &self,
        id: &str,
        locator: &str,
        identity: &str,
    ) -> Result<(), VnidropError> {
        self.store
            .record_receive_output(id, locator, identity)
            .await
    }

    pub(crate) async fn sink_output_checkpoint(
        &self,
        id: &str,
        relative_path: &str,
        destination: &str,
    ) -> Result<Option<(String, bool)>, VnidropError> {
        self.store
            .sink_output_checkpoint(id, relative_path, destination)
            .await
    }

    pub(crate) async fn record_sink_output(
        &self,
        id: &str,
        relative_path: &str,
        destination: &str,
        locator: &str,
        published: bool,
    ) -> Result<(), VnidropError> {
        self.store
            .record_sink_output(id, relative_path, destination, locator, published)
            .await
    }

    pub(crate) async fn forget_receive_output(
        &self,
        id: &str,
        locator: &str,
    ) -> Result<(), VnidropError> {
        self.store.forget_receive_output(id, locator).await
    }

    pub(crate) async fn forget_sink_output(
        &self,
        id: &str,
        relative_path: &str,
        destination: &str,
    ) -> Result<(), VnidropError> {
        self.store
            .forget_sink_output(id, relative_path, destination)
            .await
    }

    pub(crate) async fn begin_receive(
        &self,
        id: &str,
        from: TargetedTransferState,
    ) -> Result<(), VnidropError> {
        self.transition(id, from, TargetedTransferState::Connecting, "connecting")
            .await?;
        self.transition(
            id,
            TargetedTransferState::Connecting,
            TargetedTransferState::Transferring,
            "transferring",
        )
        .await
    }

    pub(crate) async fn complete_receiver(
        &self,
        id: &str,
        verified_bytes: u64,
    ) -> Result<(), VnidropError> {
        self.store
            .complete_receiver_and_enqueue(id, verified_bytes)
            .await?;
        (self.emit_lifecycle)("completed");
        Ok(())
    }

    pub(crate) async fn interrupt_receive(&self, id: &str) -> Result<(), VnidropError> {
        self.store
            .set_state_from_any(id, TargetedTransferState::Interrupted)
            .await?;
        (self.emit_lifecycle)("interrupted");
        Ok(())
    }

    pub(crate) async fn advance_verified_bytes(
        &self,
        id: &str,
        bytes: u64,
    ) -> Result<bool, VnidropError> {
        self.store.advance_verified_bytes(id, bytes).await
    }

    pub(crate) async fn list_pending_authorization_deliveries(
        &self,
    ) -> Result<Vec<TargetedTransferRow>, VnidropError> {
        self.store.list_pending_authorization_deliveries().await
    }

    pub(crate) async fn clear_pending_authorization_delivery(
        &self,
        id: &str,
    ) -> Result<(), VnidropError> {
        self.store.clear_pending_authorization_delivery(id).await
    }

    pub(crate) async fn defer_pending_authorization_delivery(
        &self,
        id: &str,
        at: i64,
    ) -> Result<(), VnidropError> {
        self.store
            .defer_pending_authorization_delivery(id, at)
            .await
    }

    pub(crate) async fn next_terminal_notice(
        &self,
    ) -> Result<Option<(String, String, bool, i64)>, VnidropError> {
        self.store.next_terminal_notice().await
    }

    pub(crate) async fn settle_terminal_notice(
        &self,
        id: &str,
        deleted: bool,
        delivered: bool,
    ) -> Result<(), VnidropError> {
        self.store
            .settle_terminal_notice(id, deleted, delivered)
            .await
    }

    pub(crate) fn reconciliation_changed(&self) -> impl std::future::Future<Output = ()> + '_ {
        self.store.reconciliation_changed()
    }

    pub(crate) async fn next_reconciliation_attempt(&self) -> Result<Option<i64>, VnidropError> {
        self.store.next_reconciliation_attempt().await
    }

    pub(crate) async fn list_pending_completions(
        &self,
    ) -> Result<Vec<TargetedTransferRow>, VnidropError> {
        self.store.list_pending_completions().await
    }

    pub(crate) async fn clear_pending_completion(&self, id: &str) -> Result<(), VnidropError> {
        self.store.clear_pending_completion(id).await?;
        self.release_deleted_receipt(id).await
    }

    pub(crate) async fn expire_deliveries(&self, now: i64) -> Result<(), VnidropError> {
        for id in self.store.expire_deliveries(now).await? {
            if let Err(error) = self.release_deleted_receipt(&id).await {
                tracing::warn!(%error, "expired receipt cleanup deferred to startup");
            }
        }
        Ok(())
    }

    async fn release_deleted_receipt(&self, id: &str) -> Result<(), VnidropError> {
        if let Some(row) = self.store.get_row(id).await? {
            if row.state == TargetedTransferState::Deleted
                && row.authorization_secret_handle.is_some()
            {
                self.release(&row).await?;
            }
        }
        Ok(())
    }

    pub(crate) async fn completion_pending(&self, id: &str) -> Result<bool, VnidropError> {
        self.store.completion_pending(id).await
    }

    pub(crate) async fn defer_pending_completion(
        &self,
        id: &str,
        at: i64,
    ) -> Result<(), VnidropError> {
        self.store.defer_pending_completion(id, at).await
    }

    pub(crate) async fn list_completed_sender_rows(
        &self,
    ) -> Result<Vec<TargetedTransferRow>, VnidropError> {
        self.store.list_completed_sender_rows().await
    }

    pub(crate) async fn clear_pending_payload_release(&self, id: &str) -> Result<(), VnidropError> {
        self.store.clear_pending_payload_release(id).await
    }

    #[cfg(test)]
    pub(crate) async fn corrupt_content_hash_for_test(&self, id: &str) -> Result<(), VnidropError> {
        self.store.corrupt_content_hash_for_test(id).await
    }
}
