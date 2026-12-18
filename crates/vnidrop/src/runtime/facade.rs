use std::{future::Future, path::PathBuf, sync::Arc};

use anyhow::Context;
use serde_json::json;

use super::{CoreInner, IdentityMode};
use crate::{
    api::{
        CoreEvent, CoreEventSink, CoreLimits, CoreNetworkConfig, CoreStorageUsage,
        PairingEligibilitySummary, ReceiveOutputSink, ReceiveOutputSinkV2, ReceivedArtifact,
        ReceiverRequest, RuntimeObligationFacts, RuntimeStatus, ShareMetadataInput, ShareResult,
        ShareSource, StoredTransfer, TicketInspection, TransferAccessMode,
    },
    error::VnidropError,
    filesystem::platform_path,
    secure_secret::{lock_profile, platform_secret_store},
    ticket::parse_transfer_ticket_with_limits,
    transfer_state::{TransferDirection, TransferStatus},
};

#[cfg(test)]
use crate::secure_secret::unlocked_profile_for_test;

#[derive(uniffi::Object)]
pub struct VnidropCore {
    runtime: tokio::runtime::Runtime,
    inner: Arc<CoreInner>,
}

impl VnidropCore {
    fn validate_receive_ticket(&self, ticket: &str) -> Result<(), VnidropError> {
        if let Err(error) = parse_transfer_ticket_with_limits(ticket, &self.inner.limits)
            .context("failed to parse transfer ticket")
        {
            self.block_on(async {
                self.inner.emit_endpoint(
                    "error",
                    "invalid-ticket",
                    json!({ "reason": error.to_string() }),
                );
                self.inner.event_hub.flush().await;
            });
            return Err(VnidropError::ticket(error));
        }
        Ok(())
    }

    #[cfg(test)]
    pub(crate) fn hold_share_publication_for_test(
        &self,
    ) -> (
        std::sync::mpsc::Receiver<()>,
        tokio::sync::oneshot::Sender<()>,
    ) {
        let (arrived, waiting) = std::sync::mpsc::sync_channel(1);
        let (release, held) = tokio::sync::oneshot::channel();
        *self.inner.share_publication_gate.lock().unwrap() = Some((arrived, held));
        (waiting, release)
    }

    fn initialize_protected(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
        limits: CoreLimits,
        network_config: CoreNetworkConfig,
        test_loopback: bool,
    ) -> Result<Arc<Self>, VnidropError> {
        let app_data_path = PathBuf::from(app_data_dir);
        std::fs::create_dir_all(&app_data_path).map_err(VnidropError::filesystem)?;
        let app_data_path =
            std::fs::canonicalize(app_data_path).map_err(VnidropError::filesystem)?;
        let profile_lock = lock_profile(&app_data_path)?;
        let store = platform_secret_store(&app_data_path)?;
        Self::initialize_with_identity_mode(
            app_data_path.to_string_lossy().into_owned(),
            event_sink,
            limits,
            network_config,
            IdentityMode::Protected {
                store,
                profile_lock,
                test_loopback,
            },
        )
    }

    /// Drive work on this core's multi-thread runtime from a sync API boundary.
    ///
    /// Uses [`tokio::runtime::Handle::block_on`] rather than exclusive
    /// [`Runtime::block_on`] so a concurrent call (for example cancel while
    /// another thread is blocked inside `receive`) cannot deadlock the runtime
    /// driver. UniFFI and tests both rely on that: receive runs on a worker
    /// thread while cancel/approve arrive from the UI or test harness thread.
    fn block_on<F: Future>(&self, future: F) -> F::Output {
        self.runtime.handle().block_on(future)
    }

    #[cfg(test)]
    pub(crate) fn run_targeted_transfer_for_test(
        &self,
        receiver_endpoint_id: String,
        sources: Vec<ShareSource>,
        transfer_name: Option<String>,
    ) -> Result<crate::api::TargetedTransfer, VnidropError> {
        self.block_on(self.inner.run_targeted_transfer_for_test(
            receiver_endpoint_id,
            sources,
            transfer_name,
        ))
    }

    pub(super) fn initialize_with_identity_mode(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
        limits: CoreLimits,
        network_config: CoreNetworkConfig,
        identity_mode: IdentityMode,
    ) -> Result<Arc<Self>, VnidropError> {
        limits.validate().map_err(VnidropError::initialization)?;
        let relay_urls = network_config
            .validated_relay_urls()
            .map_err(VnidropError::initialization)?;
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .thread_name("vnidrop")
            .build()?;
        let inner = runtime
            .block_on(CoreInner::start(
                PathBuf::from(app_data_dir),
                event_sink,
                limits,
                network_config.mode,
                relay_urls,
                identity_mode,
            ))
            .map_err(|error| match error.downcast::<VnidropError>() {
                Ok(error) => error,
                Err(error) => VnidropError::initialization(error),
            })?;
        Ok(Arc::new(Self { runtime, inner }))
    }
}

#[cfg(all(feature = "integration-test-store", debug_assertions))]
impl VnidropCore {
    /// Non-production Rust test harness entry that selects protected in-memory custody.
    #[doc(hidden)]
    pub fn initialize_for_integration_test(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
        limits: CoreLimits,
        network_config: CoreNetworkConfig,
    ) -> Result<Arc<Self>, VnidropError> {
        let path = std::fs::canonicalize(&app_data_dir)
            .or_else(|_| {
                std::fs::create_dir_all(&app_data_dir)?;
                std::fs::canonicalize(&app_data_dir)
            })
            .map_err(VnidropError::filesystem)?;
        crate::secure_secret::install_platform_secret_store_for_test(
            &path,
            Arc::new(crate::secure_secret::FaultInjectingSecretStore::default()),
        );
        Self::initialize_protected(
            path.to_string_lossy().into_owned(),
            event_sink,
            limits,
            network_config,
            true,
        )
    }
}

#[cfg(test)]
impl VnidropCore {
    /// Test-only protected identity with an injected secret store.
    pub(crate) fn initialize_with_test_secret_store(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
        store: Arc<dyn crate::secure_secret::SecureSecretStore>,
    ) -> Result<Arc<Self>, VnidropError> {
        Self::initialize_with_test_secret_store_and_network(
            app_data_dir,
            event_sink,
            store,
            CoreNetworkConfig::default(),
        )
    }

    pub(crate) fn initialize_with_test_secret_store_and_network(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
        store: Arc<dyn crate::secure_secret::SecureSecretStore>,
        network_config: CoreNetworkConfig,
    ) -> Result<Arc<Self>, VnidropError> {
        Self::initialize_with_test_secret_store_limits_and_network(
            app_data_dir,
            event_sink,
            store,
            CoreLimits::default(),
            network_config,
        )
    }

    pub(crate) fn register_provider_request_for_test(&self, transfer_id: u64) {
        self.block_on(
            self.inner
                .access_policy
                .approve_endpoint(transfer_id, "test-peer".to_string()),
        );
        self.block_on(self.inner.register_provider_request_for_test(transfer_id));
    }

    pub(crate) fn serving_for_test(&self, id: u64) -> bool {
        self.block_on(self.inner.access_policy.has_transfer(id))
    }

    pub(crate) fn provider_request_is_active_for_test(&self) -> bool {
        self.block_on(self.inner.provider_request_is_active((1, 1)))
    }

    pub(crate) fn fail_next_invitation_write_for_test(&self) {
        self.inner.repository.fail_next_write();
    }

    pub(crate) fn targeted_pinned_for_test(&self, id: &str) -> bool {
        self.block_on(self.inner.store.tags().get(super::targeted_tag_name(id)))
            .unwrap()
            .is_some()
    }

    pub(crate) fn targeted_blob_ticket_for_test(
        &self,
        id: String,
    ) -> Result<(u64, String), VnidropError> {
        self.block_on(async {
            let row = self
                .inner
                .targeted_transfers
                .get_row(&id)
                .await?
                .ok_or_else(|| VnidropError::invalid_input(anyhow::anyhow!("unknown transfer")))?;
            let encoded = self
                .inner
                .load_stored_authorization(&row)
                .await?
                .ok_or_else(|| {
                    VnidropError::invalid_input(anyhow::anyhow!("authorization unavailable"))
                })?;
            Ok((
                row.protocol_transfer_id,
                crate::targeted_transfer::TargetedAuthorization::decode(&encoded)?.blob_ticket,
            ))
        })
    }

    pub(crate) fn targeted_faults_for_test(&self) -> super::TargetedFaultAdapters {
        super::TargetedFaultAdapters::new(self.inner.clone(), self.runtime.handle().clone())
    }

    pub(crate) fn accept_targeted_offer_without_waiting_for_test(
        &self,
        id: String,
    ) -> Result<(), VnidropError> {
        self.block_on(async {
            let offer = self
                .inner
                .targeted_offers
                .pending_for_acceptance(&id)
                .await
                .ok_or_else(|| {
                    VnidropError::invalid_input(anyhow::anyhow!("unknown targeted offer"))
                })?;
            self.inner
                .targeted_transfers
                .persist_accepted_offer_intent(&offer)
                .await?;
            self.inner
                .targeted_offers
                .accept_live(&id)
                .await
                .map_err(|_| {
                    VnidropError::device_unavailable(anyhow::anyhow!(
                        "sender disconnected before acceptance"
                    ))
                })
        })
    }

    pub(crate) fn persist_block_without_cleanup_for_test(
        &self,
        endpoint_id: String,
    ) -> Result<(), VnidropError> {
        self.block_on(async {
            self.inner
                .blocked_devices
                .block_endpoint(&endpoint_id, crate::util::now_ms())
                .await
                .map_err(VnidropError::repository)
        })
    }

    pub(crate) fn create_orphaned_targeted_authorization_for_test(
        &self,
    ) -> Result<(), VnidropError> {
        self.block_on(async {
            let custody = self.inner.secret_custody.as_ref().ok_or_else(|| {
                VnidropError::SecureStorageUnavailable {
                    reason: "test custody unavailable".to_string(),
                }
            })?;
            custody
                .create_orphaned_targeted_authorization_for_test()
                .await
        })
    }

    pub(crate) fn targeted_authorization_handle_count_for_test(
        &self,
    ) -> Result<usize, VnidropError> {
        self.block_on(async {
            let custody = self.inner.secret_custody.as_ref().ok_or_else(|| {
                VnidropError::SecureStorageUnavailable {
                    reason: "test custody unavailable".to_string(),
                }
            })?;
            Ok(custody
                .list_active_handles(crate::secure_secret::SecretKind::TargetedAuthorization)
                .await?
                .len())
        })
    }

    pub(crate) fn redeliver_targeted_authorization_for_test(
        &self,
        id: String,
        receiver: &Self,
    ) -> Result<bool, VnidropError> {
        self.block_on(async {
            // Replay tests target durable authorization, so resolve the restarted
            // peer directly instead of racing public discovery of its new port.
            let _connection = tokio::time::timeout(
                self.inner.connection_timeout(),
                self.inner.endpoint.connect(
                    receiver.inner.endpoint.addr(),
                    crate::targeted_transfer::protocol::TargetedTransferProtocol::ALPN,
                ),
            )
            .await
            .map_err(VnidropError::device_unavailable)?
            .map_err(VnidropError::device_unavailable)?;
            let row = self
                .inner
                .targeted_transfers
                .get_row(&id)
                .await?
                .ok_or_else(|| VnidropError::invalid_input(anyhow::anyhow!("unknown transfer")))?;
            self.inner.deliver_stored_targeted_authorization(&row).await
        })
    }

    pub(crate) fn targeted_payload_is_registered_for_test(
        &self,
        id: String,
    ) -> Result<bool, VnidropError> {
        self.block_on(async {
            let row = self
                .inner
                .targeted_transfers
                .get_row(&id)
                .await?
                .ok_or_else(|| VnidropError::invalid_input(anyhow::anyhow!("unknown transfer")))?;
            let hash = row
                .content_hash
                .parse::<iroh_blobs::Hash>()
                .map_err(|error| VnidropError::invalid_input(anyhow::anyhow!(error)))?;
            Ok(self
                .inner
                .share_index
                .lock()
                .await
                .owners(hash)
                .iter()
                .any(|owner| owner.protocol_id == row.protocol_transfer_id))
        })
    }

    pub(crate) fn initialize_with_test_secret_store_limits_and_network(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
        store: Arc<dyn crate::secure_secret::SecureSecretStore>,
        limits: CoreLimits,
        network_config: CoreNetworkConfig,
    ) -> Result<Arc<Self>, VnidropError> {
        let app_data_path = PathBuf::from(&app_data_dir);
        std::fs::create_dir_all(&app_data_path).map_err(VnidropError::filesystem)?;
        // In-process restart tests reopen the same directory immediately after
        // drop; skip exclusive locking and rely on the injected store instead.
        let profile_lock = unlocked_profile_for_test(&app_data_path)?;
        Self::initialize_with_identity_mode(
            app_data_dir,
            event_sink,
            limits,
            network_config,
            IdentityMode::Protected {
                store,
                profile_lock,
                test_loopback: true,
            },
        )
    }

    pub(crate) fn force_pairing_eligibility_expiry_for_test(
        &self,
        session_id: String,
        expires_at: i64,
    ) -> Result<(), VnidropError> {
        self.block_on(
            self.inner
                .pairing_eligibility
                .force_expiry_for_test(&session_id, expires_at),
        )
    }

    pub(crate) fn submit_pairing_eligibility_for_test(
        &self,
        peer_endpoint_id: String,
        session_id: String,
        capability: Vec<u8>,
    ) -> Result<bool, VnidropError> {
        self.block_on(self.inner.submit_pairing_eligibility_for_test(
            peer_endpoint_id,
            session_id,
            capability,
        ))
    }

    pub(crate) fn issued_handle_for_test(&self, peer: &str) -> crate::secure_secret::SecretHandle {
        self.block_on(self.inner.device_relationships.issued_handle_for_test(peer))
    }

    pub(crate) fn relationship_issued_grant_for_test(
        &self,
        peer_endpoint_id: String,
    ) -> Result<Option<(u64, String)>, VnidropError> {
        self.block_on(
            self.inner
                .device_relationships
                .issued_grant_snapshot(&peer_endpoint_id),
        )
    }

    pub(crate) fn relationship_tombstones_for_test(
        &self,
        peer_endpoint_id: String,
    ) -> Result<Vec<crate::device_relationship::GenerationTombstone>, VnidropError> {
        self.block_on(
            self.inner
                .device_relationships
                .list_tombstones(&peer_endpoint_id),
        )
    }

    pub(crate) fn insert_relationship_tombstone_for_test(
        &self,
        peer_endpoint_id: String,
        generation: u64,
    ) -> Result<(), VnidropError> {
        self.block_on(
            self.inner
                .device_relationships
                .insert_tombstone_for_test(&peer_endpoint_id, generation),
        )
    }

    pub(crate) fn reject_relationship_generation_for_test(
        &self,
        peer_endpoint_id: String,
        generation: u64,
        grant_id: Option<String>,
    ) -> Result<(), String> {
        self.block_on(async {
            self.inner
                .device_relationships
                .reject_replayed_generation(&peer_endpoint_id, generation, grant_id.as_deref())
                .await
                .map_err(|rejection| rejection.as_str().to_string())
        })
    }

    pub(crate) fn targeted_cancel_log_for_test(&self) -> Vec<String> {
        self.inner.targeted_cancel_log_for_test()
    }

    pub(crate) fn force_relationship_protocol_floor_for_test(
        &self,
        peer_endpoint_id: String,
        minimum_protocol_version: u16,
    ) -> Result<(), VnidropError> {
        self.block_on(
            self.inner
                .device_relationships
                .force_minimum_protocol_version_for_test(
                    &peer_endpoint_id,
                    minimum_protocol_version,
                ),
        )
    }
}

#[uniffi::export]
impl VnidropCore {
    #[uniffi::constructor]
    pub fn initialize(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
    ) -> Result<Arc<Self>, VnidropError> {
        Self::initialize_with_limits_and_network_config(
            app_data_dir,
            event_sink,
            CoreLimits::default(),
            CoreNetworkConfig::default(),
        )
    }

    #[uniffi::constructor]
    pub fn initialize_with_network_config(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
        network_config: CoreNetworkConfig,
    ) -> Result<Arc<Self>, VnidropError> {
        Self::initialize_with_limits_and_network_config(
            app_data_dir,
            event_sink,
            CoreLimits::default(),
            network_config,
        )
    }

    #[uniffi::constructor]
    pub fn initialize_with_limits(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
        limits: CoreLimits,
    ) -> Result<Arc<Self>, VnidropError> {
        Self::initialize_with_limits_and_network_config(
            app_data_dir,
            event_sink,
            limits,
            CoreNetworkConfig::default(),
        )
    }

    #[uniffi::constructor]
    pub fn initialize_with_limits_and_network_config(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
        limits: CoreLimits,
        network_config: CoreNetworkConfig,
    ) -> Result<Arc<Self>, VnidropError> {
        Self::initialize_protected(app_data_dir, event_sink, limits, network_config, false)
    }

    /// Explicitly replace an endpoint identity whose protected credential is
    /// missing or corrupted, invalidate identity-bound trust, and initialize.
    /// A readable identity is never reset by this constructor.
    #[uniffi::constructor]
    pub fn reset_unrecoverable_identity_with_limits_and_network_config(
        app_data_dir: String,
        event_sink: Arc<dyn CoreEventSink>,
        limits: CoreLimits,
        network_config: CoreNetworkConfig,
    ) -> Result<Arc<Self>, VnidropError> {
        Self::reset_unrecoverable_identity_protected(
            app_data_dir,
            event_sink,
            limits,
            network_config,
        )
    }

    /// Install the app-scoped resolver once, before the first SAF import.
    pub fn set_android_documents(
        &self,
        documents: Arc<dyn crate::AndroidDocuments>,
    ) -> Result<(), VnidropError> {
        self.inner.documents.set(documents).map_err(|_| {
            VnidropError::invalid_input(anyhow::anyhow!("document resolver already installed"))
        })
    }

    /// Tells the core what kind of device it runs on, as the app knows it at
    /// build time. Call once, right after initializing; peers learn it with
    /// this device's name, and until then it reads as `Unknown`.
    pub fn set_device_platform(&self, platform: crate::api::DevicePlatform) {
        self.inner.local_platform.set(platform);
    }

    /// Tells the core this device's shape (phone, laptop, desktop...), so a
    /// peer can tell a Mac mini from a MacBook. Call with the platform; until
    /// then it reads as `Unknown`.
    pub fn set_device_form_factor(&self, form_factor: crate::api::DeviceFormFactor) {
        self.inner.local_platform.set_form_factor(form_factor);
    }

    pub fn status(&self) -> RuntimeStatus {
        self.block_on(self.inner.status())
    }

    pub fn runtime_obligation_facts(&self) -> Result<RuntimeObligationFacts, VnidropError> {
        self.block_on(self.inner.runtime_obligation_facts())
    }

    pub fn share_files(
        &self,
        sources: Vec<ShareSource>,
        metadata: ShareMetadataInput,
    ) -> Result<ShareResult, VnidropError> {
        self.block_on(self.inner.share_files(sources, metadata))
            .map_err(VnidropError::transfer)
    }

    pub fn receive(
        &self,
        ticket: String,
        output_dir: String,
        receiver_name: Option<String>,
    ) -> Result<(), VnidropError> {
        self.validate_receive_ticket(&ticket)?;
        let output_dir = platform_path(&output_dir).map_err(VnidropError::filesystem)?;
        self.block_on(self.inner.receive(ticket, output_dir, receiver_name))
            .map_err(VnidropError::transfer)
    }

    pub fn receive_with_output_sink(
        &self,
        ticket: String,
        output_sink: Arc<dyn ReceiveOutputSink>,
        receiver_name: Option<String>,
    ) -> Result<(), VnidropError> {
        self.validate_receive_ticket(&ticket)?;
        self.block_on(
            self.inner
                .receive_with_output_sink(ticket, output_sink, receiver_name),
        )
        .map_err(VnidropError::transfer)
    }

    pub fn receive_with_output_sink_v2(
        &self,
        ticket: String,
        output_sink: Arc<dyn ReceiveOutputSinkV2>,
        receiver_name: Option<String>,
    ) -> Result<(), VnidropError> {
        self.validate_receive_ticket(&ticket)?;
        self.block_on(
            self.inner
                .receive_with_output_sink_v2(ticket, output_sink, receiver_name),
        )
        .map_err(VnidropError::transfer)
    }

    /// Retry an invitation with a sink that can reopen previously recorded artifacts.
    pub fn receive_with_resumable_sink(
        &self,
        ticket: String,
        output_sink: Arc<dyn ReceiveOutputSinkV2>,
        verifier: Arc<dyn crate::TargetedOutputVerifier>,
        receiver_name: Option<String>,
    ) -> Result<(), VnidropError> {
        self.validate_receive_ticket(&ticket)?;
        self.block_on(self.inner.receive_to_target(
            ticket,
            super::receive::ReceiveTarget::OutputSinkV2(output_sink, Some(verifier)),
            receiver_name,
        ))
        .map_err(VnidropError::transfer)
    }

    pub fn cancel_transfer(&self, transfer_id: u64) -> Result<(), VnidropError> {
        // Fire the oneshot on this thread before entering the runtime so a
        // blocked export write cannot prevent the cancel signal from being
        // delivered (the receive `select!` observes it on the next yield).
        if let Some((direction, _receive_attempt)) = self.inner.take_active_transfer(transfer_id) {
            if direction == TransferDirection::Send {
                return self
                    .block_on(self.inner.cancel_share_preparation(transfer_id))
                    .map_err(VnidropError::transfer);
            }
            return self
                .block_on(async {
                    let transition = || self.inner.repository.transition_transfer_status(
                        transfer_id, TransferStatus::Receiving, TransferStatus::Cancelled,
                    );
                    if let Err(error) = transition().await {
                        tracing::warn!(transfer_id, %error, "retrying interrupted cancellation write");
                        transition().await?;
                    }
                    self.inner.emit_transfer(
                        transfer_id,
                        direction.as_str(),
                        "lifecycle",
                        "cancel-requested",
                        json!({}),
                    );
                    Ok::<(), anyhow::Error>(())
                })
                .map_err(VnidropError::transfer);
        }
        self.block_on(self.inner.cancel_idle_or_share(transfer_id))
            .map_err(VnidropError::transfer)
    }

    pub fn delete_transfer(&self, transfer_id: u64) -> Result<(), VnidropError> {
        self.block_on(self.inner.delete_transfer(transfer_id))
            .map_err(VnidropError::transfer)
    }

    /// Clear terminal invitation and targeted history, preserving active work and published files.
    /// Returns whether the caller can proceed to idle cache maintenance.
    pub fn delete_terminal_transfer_history(&self) -> Result<bool, VnidropError> {
        self.block_on(async {
            self.inner.event_hub.flush().await;
            self.inner
                .repository
                .delete_terminal_history(false)
                .await
                .map_err(VnidropError::repository)?;
            self.inner
                .targeted_transfers
                .clear_terminal_history()
                .await?;
            // Interrupted receives retain verified partial blobs even while the runtime is idle.
            Ok(self.inner.targeted_transfers.list().await?.is_empty()
                && self.inner.targeted_offers.list().await.is_empty()
                && self.inner.runtime_obligation_facts().await?
                    == RuntimeObligationFacts::default())
        })
    }

    pub fn delete_receive_history(&self) -> Result<u64, VnidropError> {
        self.block_on(self.inner.delete_receive_history())
            .map_err(VnidropError::repository)
    }

    pub fn set_transfer_access_mode(
        &self,
        transfer_id: u64,
        mode: TransferAccessMode,
    ) -> Result<(), VnidropError> {
        self.block_on(self.inner.set_transfer_access_mode(transfer_id, mode))
            .map_err(VnidropError::permission)
    }

    pub fn approve_endpoint_for_transfer(
        &self,
        transfer_id: u64,
        endpoint_id: String,
    ) -> Result<(), VnidropError> {
        self.block_on(
            self.inner
                .approve_endpoint_for_transfer(transfer_id, endpoint_id),
        )
        .map_err(VnidropError::permission)
    }

    pub fn list_receiver_requests(
        &self,
        transfer_id: u64,
    ) -> Result<Vec<ReceiverRequest>, VnidropError> {
        self.block_on(self.inner.repository.list_receiver_requests(transfer_id))
            .map_err(VnidropError::repository)
    }

    pub fn respond_receiver_request(
        &self,
        request_id: String,
        accepted: bool,
        reason: Option<String>,
    ) -> Result<(), VnidropError> {
        self.block_on(self.inner.approval.respond(request_id, accepted, reason))
            .map_err(VnidropError::permission)
    }

    /// Single-use pairing windows created by completed authenticated transfers.
    ///
    /// Returns eligibility state only — never the capability material.
    pub fn list_pairing_eligibilities(
        &self,
    ) -> Result<Vec<PairingEligibilitySummary>, VnidropError> {
        self.block_on(self.inner.list_pairing_eligibilities())
    }

    /// Declines and removes pairing eligibility for a peer. Idempotent.
    pub fn decline_pairing_eligibility(
        &self,
        peer_endpoint_id: String,
    ) -> Result<(), VnidropError> {
        self.block_on(self.inner.decline_pairing_eligibility(peer_endpoint_id))
    }

    /// Initiates saved-device pairing when local eligibility exists.
    ///
    /// A retry uses its pending session. A new request uses the newest
    /// valid invitation. Returns false if no request can proceed or the
    /// peer rejects it. A timeout can leave an outgoing request pending.
    pub fn request_saved_device_pairing(
        &self,
        peer_endpoint_id: String,
    ) -> Result<bool, VnidropError> {
        self.block_on(self.inner.request_saved_device_pairing(peer_endpoint_id))
    }

    pub fn list_device_relationships(
        &self,
    ) -> Result<Vec<crate::api::DeviceRelationship>, VnidropError> {
        self.block_on(self.inner.list_device_relationships())
    }

    pub fn list_saved_devices(&self) -> Result<Vec<crate::api::SavedDevice>, VnidropError> {
        self.block_on(self.inner.list_saved_devices())
    }

    /// Sets the user-owned local label for a Saved device.
    pub fn set_saved_device_label(
        &self,
        peer_endpoint_id: String,
        label: Option<String>,
    ) -> Result<(), VnidropError> {
        self.block_on(
            self.inner
                .device_relationships
                .set_saved_device_label(peer_endpoint_id, label),
        )
    }

    pub fn respond_to_device_pairing(
        &self,
        peer_endpoint_id: String,
        accepted: bool,
    ) -> Result<bool, VnidropError> {
        self.block_on(
            self.inner
                .respond_to_device_pairing(peer_endpoint_id, accepted),
        )
    }

    /// Forget a saved device: revoke locally, clean secrets, cancel that
    /// relationship's targeted transfers, and best-effort notify the peer.
    pub fn forget_saved_device(&self, peer_endpoint_id: String) -> Result<(), VnidropError> {
        self.block_on(self.inner.forget_saved_device(peer_endpoint_id))
    }

    /// Identity-wide deny across pairing, targeted transfer, invitation, and handshake.
    pub fn block_device(&self, peer_endpoint_id: String) -> Result<(), VnidropError> {
        self.block_on(self.inner.block_device(peer_endpoint_id))
    }

    /// Remove only the deny rule; does not restore grants or relationships.
    pub fn unblock_device(&self, peer_endpoint_id: String) -> Result<(), VnidropError> {
        self.block_on(self.inner.unblock_device(peer_endpoint_id))
    }

    pub fn list_blocked_devices(&self) -> Result<Vec<String>, VnidropError> {
        self.block_on(self.inner.list_blocked_devices())
    }

    /// Invalidate the prior relationship generation, then activate a replacement grant.
    pub fn rotate_relationship_grant(&self, peer_endpoint_id: String) -> Result<u64, VnidropError> {
        self.block_on(self.inner.rotate_relationship_grant(peer_endpoint_id))
    }

    /// Start a one-shot Targeted preparation whose send returns after registration.
    pub fn new_targeted_transfer_preparation(
        &self,
        receiver_endpoint_id: String,
    ) -> Result<Arc<super::TargetedTransferPreparation>, VnidropError> {
        self.block_on(
            self.inner
                .device_relationships
                .require_saved(&receiver_endpoint_id),
        )?;
        Ok(Arc::new(super::TargetedTransferPreparation::new(
            self.inner.clone(),
            self.runtime.handle().clone(),
            receiver_endpoint_id,
        )))
    }

    /// Ticket-free pending offers awaiting explicit local approval.
    pub fn list_pending_targeted_offers(&self) -> Vec<crate::api::PendingTargetedOffer> {
        self.block_on(self.inner.list_pending_targeted_offers())
    }

    /// Approve or decline a pending targeted offer.
    ///
    /// On approval, authorization stays in core custody; callers pull content
    /// with [`Self::receive_targeted_transfer`] using the transfer id.
    pub fn respond_to_targeted_offer(
        &self,
        transfer_id: String,
        accepted: bool,
    ) -> Result<crate::api::TargetedOfferResponse, VnidropError> {
        self.block_on(self.inner.respond_to_targeted_offer(transfer_id, accepted))
    }

    /// Pull an approved targeted transfer through existing output-sink machinery.
    pub fn receive_targeted_transfer(
        &self,
        transfer_id: String,
        output_dir: String,
    ) -> Result<(), VnidropError> {
        self.block_on(
            self.inner
                .receive_targeted_transfer(transfer_id, output_dir),
        )
    }

    pub fn receive_targeted_transfer_with_output_sink(
        &self,
        transfer_id: String,
        output_sink: Arc<dyn ReceiveOutputSink>,
    ) -> Result<(), VnidropError> {
        self.block_on(
            self.inner
                .receive_targeted_transfer_with_output_sink(transfer_id, output_sink),
        )
    }

    pub fn receive_targeted_transfer_with_output_sink_v2(
        &self,
        transfer_id: String,
        output_sink: Arc<dyn ReceiveOutputSinkV2>,
    ) -> Result<(), VnidropError> {
        self.block_on(
            self.inner
                .receive_targeted_transfer_with_output_sink_v2(transfer_id, output_sink),
        )
    }

    /// Receives or resumes into a sink that can reopen its published outputs.
    pub fn receive_targeted_transfer_with_resumable_sink(
        &self,
        id: String,
        output_sink: Arc<dyn ReceiveOutputSinkV2>,
        verifier: Arc<dyn crate::TargetedOutputVerifier>,
    ) -> Result<(), VnidropError> {
        self.block_on(self.inner.receive_targeted_transfer_with_resumable_sink(
            id,
            output_sink,
            verifier,
        ))
    }

    pub fn get_targeted_transfer(
        &self,
        id: String,
    ) -> Result<Option<crate::api::TargetedTransfer>, VnidropError> {
        self.block_on(self.inner.get_targeted_transfer(id))
    }

    pub fn list_targeted_transfers(
        &self,
    ) -> Result<Vec<crate::api::TargetedTransfer>, VnidropError> {
        self.block_on(self.inner.list_targeted_transfers())
    }

    /// Withdraw an offer or revoke an approved transfer.
    ///
    /// Stops active streaming synchronously before asynchronous cleanup.
    pub fn cancel_targeted_transfer(&self, id: String) -> Result<(), VnidropError> {
        let _ = self.inner.signal_targeted_transfer_cancel_by_id(&id);
        self.block_on(self.inner.cancel_targeted_transfer(id))
    }

    /// Durably remove authorization, resumable state, and content service.
    ///
    /// Local denial is mandatory even when remote cleanup fails.
    pub fn delete_targeted_transfer(&self, id: String) -> Result<(), VnidropError> {
        let _ = self.inner.signal_targeted_transfer_cancel_by_id(&id);
        self.block_on(self.inner.delete_targeted_transfer(id))
    }

    /// Resume an approved/interrupted transfer without another approval.
    pub fn resume_targeted_transfer(
        &self,
        id: String,
        output_dir: String,
    ) -> Result<(), VnidropError> {
        self.block_on(self.inner.resume_targeted_transfer(id, output_dir))
    }

    pub fn resume_targeted_transfer_with_output_sink(
        &self,
        id: String,
        output_sink: Arc<dyn ReceiveOutputSink>,
    ) -> Result<(), VnidropError> {
        self.block_on(
            self.inner
                .resume_targeted_transfer_with_output_sink(id, output_sink),
        )
    }

    pub fn resume_targeted_transfer_with_output_sink_v2(
        &self,
        id: String,
        output_sink: Arc<dyn ReceiveOutputSinkV2>,
    ) -> Result<(), VnidropError> {
        self.block_on(
            self.inner
                .resume_targeted_transfer_with_output_sink_v2(id, output_sink),
        )
    }

    pub fn list_transfers(&self) -> Result<Vec<StoredTransfer>, VnidropError> {
        self.block_on(self.inner.repository.list_transfers())
            .map_err(VnidropError::repository)
    }

    pub fn list_received_artifacts(&self) -> Result<Vec<ReceivedArtifact>, VnidropError> {
        self.block_on(self.inner.repository.list_received_artifacts())
            .map_err(VnidropError::repository)
    }

    /// Files of an invitation transfer in collection order. Empty until a
    /// receive has read the sender's file names.
    pub fn list_transfer_files(
        &self,
        transfer_id: u64,
    ) -> Result<Vec<crate::api::TransferFile>, VnidropError> {
        self.block_on(self.inner.repository.list_transfer_files(transfer_id))
            .map_err(VnidropError::repository)
    }

    pub fn storage_usage(&self) -> Result<CoreStorageUsage, VnidropError> {
        self.block_on(self.inner.storage_usage())
            .map_err(VnidropError::filesystem)
    }

    /// Only attributable requests that have started sending file bytes.
    /// Join on the public transfer identity. Do not sum retries or infer delivery.
    pub fn list_sender_progress(&self) -> Vec<crate::SenderProgress> {
        self.block_on(self.inner.sender_progress())
    }

    pub fn list_events(&self, transfer_id: Option<u64>) -> Result<Vec<CoreEvent>, VnidropError> {
        self.block_on(self.inner.list_events(transfer_id))
            .map_err(VnidropError::repository)
    }

    pub fn inspect_ticket(&self, ticket: String) -> Result<TicketInspection, VnidropError> {
        let parsed = parse_transfer_ticket_with_limits(&ticket, &self.inner.limits)
            .context("failed to parse transfer ticket")
            .map_err(VnidropError::ticket)?;
        Ok(TicketInspection {
            kind: "vnidrop".to_string(),
            metadata: parsed.metadata,
        })
    }

    pub fn shutdown(&self) {
        self.block_on(self.inner.shutdown());
    }
}
