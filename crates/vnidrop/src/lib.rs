mod access_policy;
mod api;
mod approval;
mod blocked_devices;
mod control_plane;
mod device_relationship;
mod error;
mod event_hub;
mod filesystem;
mod grant;
mod handshake;
mod identity_recovery;
mod invitation;
mod logging;
mod output_staging;
mod pairing_eligibility;
mod persistence;
mod runtime;
#[allow(
    dead_code,
    reason = "the private custody seam is activated by platform credential adapters"
)]
mod secure_secret;
mod targeted_transfer;
mod ticket;
mod transfer_state;
mod util;

pub use api::{
    clear_inactive_transfer_cache, default_core_limits, default_core_network_config,
    receive_staging_bytes, receiver_progress_key, saved_device_capabilities, AndroidDocuments,
    CoreEvent, CoreEventSink, CoreLimits, CoreNetworkConfig, CoreRelayMode, CoreStorageUsage,
    DeviceFormFactor, DevicePlatform, DeviceRelationship, DeviceRelationshipState,
    PairingEligibilitySummary, PendingTargetedOffer, PublishedOutput, ReceiveOutputSink,
    ReceiveOutputSinkV2, ReceivedArtifact, ReceivedLocatorKind, ReceiverRequest,
    RuntimeObligationFacts, RuntimeStatus, SavedDevice, SavedDeviceCapabilities, SenderProgress,
    ShareMetadataInput, ShareResult, ShareSource, SourceKind, StoredTransfer,
    TargetedOfferResponse, TargetedOutputVerifier, TargetedPreparationStopOutcome,
    TargetedTransfer, TargetedTransferRole, TargetedTransferState, TicketInspection,
    TransferAccessMode, TransferFile, TransferIdentity, TransferMetadata,
};
pub use error::VnidropError;
pub use runtime::{TargetedTransferPreparation, VnidropCore};

uniffi::setup_scaffolding!();

#[cfg(test)]
#[path = "tests.rs"]
mod core_tests;
