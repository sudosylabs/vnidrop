//! Durable targeted-transfer background reconciliation.

use std::{sync::Arc, time::Duration};

use anyhow::Result;

use super::{targeted::map_connect_failure, CoreInner};
use crate::{
    error::VnidropError,
    targeted_transfer::{
        protocol::{DeliverTargetedAuthorization, TargetedTransferProtocol},
        TargetedAuthorization, TargetedTransferRow,
    },
    util::now_ms,
};

const RECONCILIATION_RETRY_DELAY: Duration = Duration::from_secs(2);

// Use durable row age so restarting an offline peer does not reset the retry rate.
fn retry_at(updated_at: i64, now: i64) -> i64 {
    now.saturating_add((now.saturating_sub(updated_at) / 2).clamp(5_000, 300_000))
}

impl CoreInner {
    pub(super) async fn spawn_targeted_reconciliation_task(self: &Arc<Self>) {
        let core = self.clone();
        let task = tokio::spawn(async move {
            let store = &core.targeted_transfers;
            loop {
                let delay = match store.next_reconciliation_attempt().await {
                    Ok(None) => {
                        store.reconciliation_changed().await;
                        continue;
                    }
                    Ok(Some(at)) => {
                        let remaining = at.saturating_sub(now_ms());
                        if remaining <= 0 {
                            core.release_completed_targeted_payloads().await;
                            match store.expire_deliveries(now_ms()).await {
                                Ok(()) => {
                                    core.retry_targeted_authorization_deliveries().await;
                                    core.retry_targeted_completions().await;
                                }
                                Err(error) => {
                                    tracing::warn!(%error, "could not expire targeted deliveries")
                                }
                            }
                            if let Err(error) = core.retry_terminal_notice().await {
                                tracing::warn!(%error, "failed to reconcile terminal notice");
                            }
                            // Bound retries if a durable row could not be updated.
                            RECONCILIATION_RETRY_DELAY
                        } else {
                            Duration::from_millis(remaining as u64)
                        }
                    }
                    Err(error) => {
                        tracing::warn!(%error, "failed to read targeted reconciliation schedule");
                        RECONCILIATION_RETRY_DELAY
                    }
                };
                tokio::select! {
                    () = store.reconciliation_changed() => {},
                    () = tokio::time::sleep(delay) => {},
                }
            }
        });
        *self.targeted_reconciliation_task.lock().await = Some(task);
    }

    async fn retry_terminal_notice(&self) -> Result<(), VnidropError> {
        if let Some((id, peer, deleted, expires)) =
            self.targeted_transfers.next_terminal_notice().await?
        {
            if expires > now_ms() {
                match self.device_relationships.require_saved(&peer).await {
                    Ok(()) => return self.deliver_terminal_notice(&id, &peer, deleted).await,
                    Err(VnidropError::Permission { .. }) => {}
                    Err(error) => {
                        self.targeted_transfers
                            .settle_terminal_notice(&id, deleted, false)
                            .await?;
                        return Err(error);
                    }
                }
            }
            self.targeted_transfers
                .settle_terminal_notice(&id, deleted, true)
                .await?;
        }
        Ok(())
    }

    pub(super) async fn deliver_terminal_notice(
        &self,
        id: &str,
        peer: &str,
        deleted: bool,
    ) -> Result<(), VnidropError> {
        use crate::api::TargetedTransferState;
        use crate::targeted_transfer::protocol::{CancelTargetedOffer, CancelWireOfferResponse};
        let delivered = if let Ok(addr) = self.device_relationships.peer_addr(peer).await {
            let client = TargetedTransferProtocol::client(self.endpoint.clone(), addr);
            let message = CancelTargetedOffer {
                transfer_id: id.to_owned(),
                terminal: Some(if deleted {
                    TargetedTransferState::Deleted
                } else {
                    TargetedTransferState::Cancelled
                }),
            };
            matches!(
                tokio::time::timeout(self.connection_timeout(), client.cancel_offer(message)).await,
                Ok(Ok(CancelWireOfferResponse::Cancelled))
            )
        } else {
            false
        };
        self.targeted_transfers
            .settle_terminal_notice(id, deleted, delivered)
            .await
    }

    async fn retry_targeted_completions(&self) {
        let rows = match self.targeted_transfers.list_pending_completions().await {
            Ok(rows) => rows,
            Err(error) => {
                tracing::warn!(%error, "failed to load pending targeted completions");
                return;
            }
        };
        for row in rows.into_iter().take(1) {
            let encoded = match self.load_stored_authorization(&row).await {
                Ok(Some(encoded)) => encoded,
                Ok(None) => {
                    tracing::warn!(transfer_id = %row.id, "pending targeted completion has no authorization");
                    self.defer_targeted_completion_with_log(
                        &row.id,
                        retry_at(row.updated_at, now_ms()).max(now_ms() + 30_000),
                    )
                    .await;
                    continue;
                }
                Err(error) => {
                    tracing::warn!(transfer_id = %row.id, %error, "failed to load pending targeted completion authorization");
                    self.defer_targeted_completion_with_log(
                        &row.id,
                        retry_at(row.updated_at, now_ms()).max(now_ms() + 30_000),
                    )
                    .await;
                    continue;
                }
            };
            let auth = match TargetedAuthorization::decode(&encoded) {
                Ok(auth) => auth,
                Err(error) => {
                    tracing::warn!(transfer_id = %row.id, %error, "failed to decode pending targeted completion authorization");
                    self.defer_targeted_completion_with_log(
                        &row.id,
                        retry_at(row.updated_at, now_ms()).max(now_ms() + 30_000),
                    )
                    .await;
                    continue;
                }
            };
            match self.acknowledge_targeted_completion(&auth).await {
                Ok(()) => {
                    if let Err(error) = self
                        .targeted_transfers
                        .clear_pending_completion(&row.id)
                        .await
                    {
                        tracing::warn!(transfer_id = %row.id, %error, "failed to settle targeted completion");
                    }
                }
                Err(error) => {
                    tracing::warn!(transfer_id = %row.id, %error, "targeted completion retry failed");
                    self.defer_targeted_completion_with_log(
                        &row.id,
                        retry_at(row.updated_at, now_ms()),
                    )
                    .await;
                }
            }
        }
    }

    async fn defer_targeted_completion_with_log(&self, id: &str, next_attempt_at: i64) {
        if let Err(error) = self
            .targeted_transfers
            .defer_pending_completion(id, next_attempt_at)
            .await
        {
            tracing::warn!(transfer_id = %id, %error, "failed to defer targeted completion");
        }
    }

    async fn retry_targeted_authorization_deliveries(&self) {
        let rows = match self
            .targeted_transfers
            .list_pending_authorization_deliveries()
            .await
        {
            Ok(rows) => rows,
            Err(error) => {
                tracing::warn!(%error, "failed to load pending targeted authorization deliveries");
                return;
            }
        };
        for row in rows.into_iter().take(1) {
            match self.deliver_stored_targeted_authorization(&row).await {
                Ok(true) => {
                    if let Err(error) = self
                        .targeted_transfers
                        .clear_pending_authorization_delivery(&row.id)
                        .await
                    {
                        tracing::warn!(transfer_id = %row.id, %error, "failed to settle targeted authorization delivery");
                    }
                }
                Ok(false) => {
                    tracing::warn!(transfer_id = %row.id, "receiver rejected targeted authorization delivery");
                    if let Err(error) = self
                        .targeted_transfers
                        .defer_pending_authorization_delivery(
                            &row.id,
                            retry_at(row.updated_at, now_ms()),
                        )
                        .await
                    {
                        tracing::warn!(transfer_id = %row.id, %error, "failed to defer rejected targeted authorization delivery");
                    }
                }
                Err(error) => {
                    tracing::warn!(transfer_id = %row.id, %error, "targeted authorization delivery retry failed");
                    if let Err(error) = self
                        .targeted_transfers
                        .defer_pending_authorization_delivery(
                            &row.id,
                            retry_at(row.updated_at, now_ms()),
                        )
                        .await
                    {
                        tracing::warn!(transfer_id = %row.id, %error, "failed to defer targeted authorization delivery");
                    }
                }
            }
        }
    }

    pub(super) async fn deliver_stored_targeted_authorization(
        &self,
        row: &TargetedTransferRow,
    ) -> Result<bool, VnidropError> {
        #[cfg(test)]
        self.targeted_authorization_delivery_attempts
            .fetch_add(1, std::sync::atomic::Ordering::SeqCst);
        #[cfg(test)]
        if self
            .suppress_targeted_authorization_delivery
            .load(std::sync::atomic::Ordering::SeqCst)
        {
            return Err(VnidropError::device_unavailable(anyhow::anyhow!(
                "targeted authorization delivery suppressed by test"
            )));
        }
        let encoded = self.load_stored_authorization(row).await?.ok_or_else(|| {
            VnidropError::SecureStorageMissing {
                reason: "targeted authorization is missing".to_string(),
            }
        })?;
        let addr = self
            .device_relationships
            .peer_addr(&row.receiver_endpoint_id)
            .await?;
        let response = tokio::time::timeout(
            self.connection_timeout(),
            TargetedTransferProtocol::client(self.endpoint.clone(), addr).deliver_authorization(
                DeliverTargetedAuthorization {
                    transfer_id: row.id.clone(),
                    authorization: encoded,
                },
            ),
        )
        .await
        .map_err(|_| {
            VnidropError::device_unavailable(anyhow::anyhow!(
                "targeted authorization delivery timed out"
            ))
        })?
        .map_err(map_connect_failure)?;
        Ok(response == crate::targeted_transfer::protocol::DeliverAuthorizationResponse::Stored)
    }

    async fn release_completed_targeted_payloads(&self) {
        let rows = match self.targeted_transfers.list_completed_sender_rows().await {
            Ok(rows) => rows,
            Err(error) => {
                tracing::warn!(%error, "failed to load pending targeted payload releases");
                return;
            }
        };
        for row in rows {
            match self
                .try_teardown_targeted_payload(row.protocol_transfer_id, Some(&row.id))
                .await
            {
                Ok(()) => {
                    if let Err(error) = self
                        .targeted_transfers
                        .clear_pending_payload_release(&row.id)
                        .await
                    {
                        tracing::warn!(transfer_id = %row.id, %error, "failed to settle targeted payload release");
                    }
                }
                Err(error) => {
                    tracing::warn!(transfer_id = %row.id, %error, "targeted payload release retry failed")
                }
            }
        }
    }
}

#[test]
fn retry_delay_grows_for_unreachable_peers_and_is_capped() {
    assert_eq!(retry_at(1, 0), 5_000);
    assert_eq!(retry_at(0, 60_000), 90_000);
    assert_eq!(retry_at(0, 900_000), 1_200_000);
}
