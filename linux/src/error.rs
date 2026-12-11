use vnidrop::VnidropError;

pub type Result<T> = std::result::Result<T, &'static str>;

pub fn message_key(error: VnidropError) -> &'static str {
    match error {
        VnidropError::Initialization { .. } => "error_initialization",
        VnidropError::Ticket { .. } => "error_invalid_ticket",
        VnidropError::Filesystem { .. } | VnidropError::FilesystemPermission { .. } => {
            "error_filesystem"
        }
        VnidropError::DestinationExists { .. } => "error_destination_exists",
        VnidropError::StorageFull { .. } => "error_storage_full",
        VnidropError::Network { .. }
        | VnidropError::DeviceUnavailable { .. }
        | VnidropError::OfferTimeout { .. } => "error_network",
        VnidropError::RelayPolicyIncompatible { .. }
        | VnidropError::ProtocolIncompatible { .. } => "error_transfer",
        VnidropError::Transfer { .. } => "error_transfer",
        VnidropError::Permission { .. } => "error_permission",
        VnidropError::Repository { .. } => "error_repository",
        VnidropError::Cancelled { .. } => "progress_cancelled",
        VnidropError::InvalidInput { .. } | VnidropError::InvalidTransition { .. } => {
            "error_invalid_input"
        }
        VnidropError::SecureStorageLocked { .. } => "linux_keyring_locked",
        VnidropError::SecureStorageMissing { .. } | VnidropError::SecureStorageCorrupted { .. } => {
            "linux_identity_unavailable"
        }
        VnidropError::SecureStorageUnavailable { .. } => "linux_keyring_unavailable",
        VnidropError::Internal { .. } => "error_generic",
    }
}

/// The message for a core error code carried in a failure event.
pub fn code_key(code: &str) -> &'static str {
    match code {
        "invalid_ticket" => "error_invalid_ticket",
        "filesystem" | "filesystem_permission_denied" => "error_filesystem",
        "destination_exists" => "error_destination_exists",
        "storage_full" => "error_storage_full",
        "network" | "device_unavailable" | "offer_timeout" => "error_network",
        "relay_policy_incompatible" | "protocol_incompatible" | "transfer" => "error_transfer",
        "permission_denied" => "error_permission",
        "repository" => "error_repository",
        "cancelled" => "progress_cancelled",
        _ => "error_generic",
    }
}
