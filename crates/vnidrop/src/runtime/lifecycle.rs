use std::sync::atomic::Ordering;

use anyhow::Result;
use serde_json::json;

use super::{share_tag_name, CoreInner, ReceiveAttempt};
use crate::{
    access_policy::mode_to_storage,
    api::{RuntimeObligationFacts, RuntimeStatus, TransferAccessMode},
    transfer_state::{TransferDirection, TransferStatus},
};

impl CoreInner {
    pub(super) async fn status(&self) -> RuntimeStatus {
        let active_transfers = self.active_invitation_work();
        let active_shares = self.active_shares.lock().await.len() as u64;
        RuntimeStatus {
            endpoint_id: self.endpoint.id().to_string(),
            addr: format!("{:?}", self.endpoint.addr()),
            active_transfers,
            active_shares,
        }
    }

    pub(super) async fn runtime_obligation_facts(
        &self,
    ) -> Result<RuntimeObligationFacts, crate::error::VnidropError> {
        let active_invitation_transfers = self.active_invitation_work();
        let invitation_provider_availability = self.active_shares.lock().await.len() as u64;
        let active_targeted_transfers = self.targeted_transfers.receiver_obligation_count().await?;
        let targeted_provider_availability =
            self.targeted_transfers.provider_obligation_count().await?;
        Ok(RuntimeObligationFacts {
            active_invitation_transfers,
            invitation_provider_availability,
            targeted_preparations: self.active_targeted_preparations.load(Ordering::SeqCst),
            active_targeted_transfers,
            targeted_provider_availability,
            active_outgoing_requests: self.provider_requests.lock().await.len() as u64,
        })
    }

    fn active_invitation_work(&self) -> u64 {
        let receiving = self
            .active_receive_attempts
            .lock()
            .expect("active_receive_attempts")
            .len();
        let importing = self
            .active_transfers
            .lock()
            .expect("active_transfers")
            .values()
            .filter(|transfer| transfer.direction == TransferDirection::Send)
            .count();
        (receiving + importing) as u64
    }

    /// Signal synchronously and hold a receive reservation through the durable cancellation.
    pub(super) fn take_active_transfer(
        &self,
        transfer_id: u64,
    ) -> Option<(TransferDirection, Option<std::sync::Arc<ReceiveAttempt>>)> {
        let active = self
            .active_transfers
            .lock()
            .expect("active_transfers")
            .remove(&transfer_id)?;
        if let Some(cancel) = active.cancel {
            let _ = cancel.send(());
        }
        Some((active.direction, active.receive_attempt))
    }

    pub(super) async fn cancel_share_preparation(&self, transfer_id: u64) -> Result<()> {
        let mut active_shares = self.active_shares.lock().await;
        self.repository
            .cancel_share_preparation(transfer_id)
            .await?;
        active_shares.remove(&transfer_id);
        self.unregister_transfer_hashes(transfer_id).await;
        self.access_policy.remove_transfer(transfer_id).await;
        let local_id = self.repository.transfer_local_id(transfer_id).await?;
        self.store.tags().delete(share_tag_name(&local_id)).await?;
        Ok(())
    }

    /// Revoke the live lease before fallible I/O. A failed status write must
    /// neither keep serving bytes now nor restore the share at next startup.
    async fn stop_live_share(&self, transfer_id: u64) -> Result<bool> {
        let mut shares = self.active_shares.lock().await;
        let Some(local_id) = shares.get(&transfer_id) else {
            return Ok(false);
        };
        self.access_policy.remove_transfer(transfer_id).await;
        self.unregister_transfer_hashes(transfer_id).await;
        let stop = || {
            self.repository.transition_transfer_status(
                transfer_id,
                TransferStatus::Sharing,
                TransferStatus::Stopped,
            )
        };
        let marker = super::stop_marker(&self.app_data_dir, local_id);
        if stop().await.is_err() {
            // Keep the entry retryable if neither SQLite nor the filesystem
            // can record the stop. Never report success in that case.
            if let Err(error) = stop().await {
                tokio::fs::write(&marker, b"").await.map_err(|io| {
                    anyhow::anyhow!(
                        "share disabled for this run only: {error}; cannot record stop: {io}"
                    )
                })?;
                return Err(error);
            }
        }
        let tag = share_tag_name(local_id);
        shares.remove(&transfer_id);
        drop(shares);
        let _ = tokio::fs::remove_file(marker).await;
        let refused = self
            .approval
            .refuse_pending(transfer_id, "share-stopped")
            .await;
        self.store.tags().delete(tag).await?;
        refused?;
        self.emit_transfer(transfer_id, "send", "lifecycle", "share-stopped", json!({}));
        Ok(true)
    }

    pub(super) async fn cancel_idle_or_share(&self, transfer_id: u64) -> Result<()> {
        anyhow::ensure!(
            self.stop_live_share(transfer_id).await?,
            "transfer not found"
        );
        Ok(())
    }

    pub(super) async fn delete_transfer(&self, transfer_id: u64) -> Result<()> {
        let is_receiving = self
            .active_receive_attempts
            .lock()
            .expect("active_receive_attempts")
            .contains(&transfer_id);
        if is_receiving
            || self
                .active_transfers
                .lock()
                .expect("active_transfers")
                .contains_key(&transfer_id)
        {
            anyhow::bail!("an active transfer must finish or be cancelled before deletion");
        }

        self.stop_live_share(transfer_id).await?;
        let transfer = self
            .repository
            .list_transfers()
            .await?
            .into_iter()
            .find(|transfer| transfer.transfer_id == transfer_id)
            .ok_or_else(|| anyhow::anyhow!("transfer not found"))?;

        // Revoke a live share durably before removing its history. If the
        // subsequent delete fails, a restart must never expose it again.
        if transfer.status == TransferStatus::Sharing.as_str() {
            self.repository
                .transition_transfer_status(
                    transfer_id,
                    TransferStatus::Sharing,
                    TransferStatus::Stopped,
                )
                .await?;
        }

        self.approval
            .refuse_pending(transfer_id, "transfer deleted by sender")
            .await?;

        self.active_shares.lock().await.remove(&transfer_id);
        self.unregister_transfer_hashes(transfer_id).await;
        self.access_policy.remove_transfer(transfer_id).await;
        if transfer.direction == TransferDirection::Send.as_str() {
            self.store
                .tags()
                .delete(share_tag_name(&transfer.local_id))
                .await?;
        }
        // Events are persisted asynchronously. Drain events emitted before this
        // request so none can be written back after the transfer is deleted.
        self.event_hub.flush().await;
        self.repository.delete_transfer(transfer_id).await
    }

    pub(super) async fn delete_receive_history(&self) -> Result<u64> {
        // Transfer events are persisted on a background task. Drain everything
        // emitted before this request so cleared history cannot be reinserted
        // after the repository transaction commits.
        self.event_hub.flush().await;
        self.repository.delete_receive_history().await
    }

    pub(super) async fn set_transfer_access_mode(
        &self,
        transfer_id: u64,
        mode: TransferAccessMode,
    ) -> Result<()> {
        let shares = self.active_shares.lock().await;
        anyhow::ensure!(
            shares.contains_key(&transfer_id) && self.access_policy.has_transfer(transfer_id).await,
            "transfer is not an active share"
        );
        self.repository
            .update_active_share_access_mode(transfer_id, mode_to_storage(&mode))
            .await?;
        self.access_policy.set_mode(transfer_id, mode.clone()).await;
        drop(shares);
        self.emit_transfer(
            transfer_id,
            "send",
            "access",
            "mode-updated",
            json!({ "mode": format!("{mode:?}") }),
        );
        Ok(())
    }

    pub(super) async fn approve_endpoint_for_transfer(
        &self,
        transfer_id: u64,
        endpoint_id: String,
    ) -> Result<()> {
        let endpoint_id = endpoint_id.trim().to_string();
        if endpoint_id.is_empty() {
            anyhow::bail!("endpoint id must not be empty");
        }
        if endpoint_id.len() as u64 > self.limits.max_metadata_bytes {
            anyhow::bail!(
                "endpoint id is {} bytes, limit is {}",
                endpoint_id.len(),
                self.limits.max_metadata_bytes
            );
        }
        // Only live shares can gain receiver sessions.
        if !self.active_shares.lock().await.contains_key(&transfer_id) {
            anyhow::bail!("transfer is not an active share");
        }
        if !self
            .access_policy
            .approve_endpoint(transfer_id, endpoint_id.clone())
            .await
        {
            anyhow::bail!("endpoint is blocked");
        }
        self.emit_transfer(
            transfer_id,
            "send",
            "access",
            "endpoint-approved",
            json!({ "endpoint_id": endpoint_id }),
        );
        Ok(())
    }

    pub(crate) async fn shutdown(&self) {
        if self.shutdown_started.swap(true, Ordering::SeqCst) {
            return;
        }
        self.emit_endpoint("shutdown", "service-shutdown", json!({}));
        // Flush before stopping the router so the app can show the shutdown
        // event even if the process exits soon after Compose disposes the core.
        self.event_hub.flush().await;
        if let Some(task) = self.relay_probe.lock().await.take() {
            task.abort();
            let _ = task.await;
        }
        if let Some(task) = self.delivery_receipt_task.lock().await.take() {
            task.abort();
            let _ = task.await;
        }
        if let Some(task) = self.targeted_reconciliation_task.lock().await.take() {
            task.abort();
            let _ = task.await;
        }
        if let Err(error) = self.router.shutdown().await {
            self.emit_endpoint(
                "shutdown",
                "router-error",
                json!({ "error": error.to_string() }),
            );
        }
        if let Some(task) = self.provider_task.lock().await.take() {
            task.abort();
            let _ = task.await;
        }
        self.event_hub.shutdown().await;
    }
}
