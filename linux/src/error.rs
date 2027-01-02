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
        VnidropError::Network { .. } => "error_network",
        // Raised between saved devices in either direction, so none of these says "sender".
        VnidropError::DeviceUnavailable { .. } => "error_device_unavailable",
        VnidropError::OfferTimeout { .. } => "error_offer_timeout",
        VnidropError::RelayPolicyIncompatible { .. } => "error_relay_policy_incompatible",
        VnidropError::ProtocolIncompatible { .. } => "error_protocol_incompatible",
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
        "network" => "error_network",
        "device_unavailable" => "error_device_unavailable",
        "offer_timeout" => "error_offer_timeout",
        "relay_policy_incompatible" => "error_relay_policy_incompatible",
        "protocol_incompatible" => "error_protocol_incompatible",
        "transfer" => "error_transfer",
        "permission_denied" => "error_permission",
        "repository" => "error_repository",
        "cancelled" => "progress_cancelled",
        _ => "error_generic",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn saved_device_failures_say_what_went_wrong_without_calling_the_peer_the_sender() {
        let expected = [
            "error_device_unavailable",
            "error_offer_timeout",
            "error_relay_policy_incompatible",
            "error_protocol_incompatible",
        ];
        let reason = || "detail".to_owned();
        assert_eq!(
            [
                message_key(VnidropError::DeviceUnavailable { reason: reason() }),
                message_key(VnidropError::OfferTimeout { reason: reason() }),
                message_key(VnidropError::RelayPolicyIncompatible { reason: reason() }),
                message_key(VnidropError::ProtocolIncompatible { reason: reason() }),
            ],
            expected
        );
        assert_eq!(
            [
                "device_unavailable",
                "offer_timeout",
                "relay_policy_incompatible",
                "protocol_incompatible",
            ]
            .map(code_key),
            expected
        );
    }
}
