package com.vnidrop.app.core

/**
 * App-facing models for saved devices and targeted transfers. Maps UniFFI types;
 * features must not depend on `uniffi.vnidrop` for these flows except share
 * sources / output sinks already used by invitation receive.
 */

data class SavedDeviceModel(
	val endpointId: String,
	val localLabel: String?,
	val remoteDisplayName: String?,
	val createdAt: Long,
	val lastAuthenticatedAt: Long?,
	/** What the device last said it is; unknown until it has told us. */
	val remotePlatform: uniffi.vnidrop.DevicePlatform = uniffi.vnidrop.DevicePlatform.UNKNOWN,
	val remoteFormFactor: uniffi.vnidrop.DeviceFormFactor = uniffi.vnidrop.DeviceFormFactor.UNKNOWN,
)

enum class DeviceRelationshipStateModel {
	PendingOutgoing,
	PendingIncoming,
	Saved,
	Revoked,
	Blocked,
}

data class DeviceRelationshipModel(
	val remoteEndpointId: String,
	val state: DeviceRelationshipStateModel,
	val generation: ULong,
	val minimumProtocolVersion: UShort,
	val createdAt: Long,
	val updatedAt: Long,
	/** Untrusted hint kept from the transfer that allowed pairing; a pending peer's only name. */
	val remoteDisplayName: String? = null,
)

data class PairingEligibilityModel(
	val peerEndpointId: String,
	val remoteDisplayName: String?,
	val sessionId: String,
	val protocolVersion: UShort,
	val createdAt: Long,
	val expiresAt: Long,
)

data class PendingTargetedOfferModel(
	val transferId: String,
	val senderEndpointId: String,
	val receiverEndpointId: String,
	val manifestId: String,
	val contentHash: String,
	val transferName: String,
	val fileCount: ULong,
	val totalSize: ULong,
	val protocolVersion: UShort,
	val receivedAt: Long,
)

enum class TargetedTransferStateModel {
	Preparing,
	Offering,
	AwaitingApproval,
	Approved,
	Connecting,
	Transferring,
	Interrupted,
	Completed,
	Declined,
	Cancelled,
	Failed,
	Deleted,
}

enum class TargetedTransferRoleModel {
	Sender,
	Receiver,
}

data class TargetedTransferModel(
	val id: String,
	val role: TargetedTransferRoleModel,
	val senderEndpointId: String,
	val receiverEndpointId: String,
	val manifestId: String,
	val transferName: String,
	val fileCount: ULong,
	val totalSize: ULong,
	val verifiedBytes: ULong,
	val state: TargetedTransferStateModel,
	val createdAt: Long,
	val updatedAt: Long,
)

sealed interface TargetedOfferResponseModel {
	data class Approved(val transferId: String) : TargetedOfferResponseModel
	data object Declined : TargetedOfferResponseModel
	data class AlreadySettled(val transferId: String) : TargetedOfferResponseModel
}
