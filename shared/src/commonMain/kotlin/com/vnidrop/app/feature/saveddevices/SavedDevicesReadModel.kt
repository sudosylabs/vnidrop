package com.vnidrop.app.feature.saveddevices

import com.vnidrop.app.core.DeviceRelationshipModel
import com.vnidrop.app.core.DeviceRelationshipStateModel
import com.vnidrop.app.core.PairingEligibilityModel
import com.vnidrop.app.core.PendingTargetedOfferModel
import com.vnidrop.app.core.SavedDeviceModel
import com.vnidrop.app.core.TargetedTransferModel
import com.vnidrop.app.core.TargetedTransferRoleModel
import com.vnidrop.app.core.TargetedTransferStateModel

internal data class SavedDevicesReadInputs(
	val eligibilities: List<PairingEligibilityModel> = emptyList(),
	val relationships: List<DeviceRelationshipModel> = emptyList(),
	val savedDevices: List<SavedDeviceModel> = emptyList(),
	val pendingOffers: List<PendingTargetedOfferModel> = emptyList(),
	val targetedTransfers: List<TargetedTransferModel> = emptyList(),
	val blockedPeerIds: List<String> = emptyList(),
)

internal data class SavedDevicesReadSnapshot(
	/** Peers this device can offer to remember: one per peer, newest session first. See [rememberable]. */
	val eligibilities: List<PairingEligibilityModel>,
	/** Requests waiting on either side, each carrying the best name known for its peer. */
	val pendingRelationships: List<DeviceRelationshipModel>,
	val retryPeerIds: Set<String>,
	val savedDevices: List<SavedDeviceModel>,
	val pendingOffers: List<PendingTargetedOfferModel>,
	val targetedTransfers: List<SavedDeviceTransferItem>,
	val senderDisplayNames: Map<String, String>,
	val nextPairingPrompt: PairingPrompt?,
	val blockedPeerIds: List<String>,
)

/**
 * Derives stable Saved Devices presentation facts from authoritative core reads.
 * Core events only trigger another read; they are deliberately absent here.
 */
internal class SavedDevicesReadModel {
	fun derive(
		inputs: SavedDevicesReadInputs,
		dismissedEligibilityIds: Set<String> = emptySet(),
	): SavedDevicesReadSnapshot {
		val savedNames = buildMap {
			inputs.savedDevices.forEach { device ->
				device.displayNameOrNull()?.let { name -> put(device.endpointId, name) }
			}
		}
		val sessions = inputs.eligibilities.sortedByDescending(PairingEligibilityModel::createdAt)
		val newestSession = sessions.distinctBy(PairingEligibilityModel::peerEndpointId).associateBy(PairingEligibilityModel::peerEndpointId)
		val pendingRelationships = inputs.relationships
			.filter { relationship ->
				relationship.state == DeviceRelationshipStateModel.PendingIncoming ||
					relationship.state == DeviceRelationshipStateModel.PendingOutgoing
			}
			.sortedByDescending(DeviceRelationshipModel::updatedAt)
			.map { relationship ->
				relationship.copy(
					remoteDisplayName = newestSession[relationship.remoteEndpointId]?.remoteDisplayName
						?: relationship.remoteDisplayName
						?: savedNames[relationship.remoteEndpointId],
				)
			}
		val eligibilities = rememberable(sessions, inputs)

		return SavedDevicesReadSnapshot(
			eligibilities = eligibilities,
			pendingRelationships = pendingRelationships,
			// A timeout retains eligibility. The core checks the original session on an explicit retry.
			retryPeerIds = pendingRelationships.filter {
				it.state == DeviceRelationshipStateModel.PendingOutgoing &&
					it.remoteEndpointId in newestSession && it.remoteEndpointId !in inputs.blockedPeerIds
			}.mapTo(mutableSetOf()) { it.remoteEndpointId },
			savedDevices = inputs.savedDevices.sortedByDescending(SavedDeviceModel::createdAt),
			pendingOffers = inputs.pendingOffers.sortedBy(PendingTargetedOfferModel::receivedAt),
			targetedTransfers = inputs.targetedTransfers
				.filter { transfer -> transfer.state != TargetedTransferStateModel.Deleted }
				.sortedByDescending(TargetedTransferModel::updatedAt)
				.map { transfer -> transfer.toExperienceItem(savedNames) },
			senderDisplayNames = savedNames,
			// Blocking deletes the relationship, so the core keeps only the ID: no name or date.
			blockedPeerIds = inputs.blockedPeerIds.distinct(),
			nextPairingPrompt = nextPairingPrompt(
				pendingRelationships,
				eligibilities,
				savedNames,
				dismissedEligibilityIds,
			),
		)
	}

	/**
	 * One Remember decision per peer, however many invitation sessions it has: the core
	 * picks the session itself (the pending one on a retry, otherwise the newest), so the
	 * UI never chooses between them. A peer gets no Remember decision while it is blocked
	 * or saved, or while a request is pending in either direction: eligibility outlives a
	 * request, and asking again would answer a question already asked. A revoked or
	 * declined relationship leaves the peer rememberable again.
	 */
	private fun rememberable(
		sessions: List<PairingEligibilityModel>,
		inputs: SavedDevicesReadInputs,
	): List<PairingEligibilityModel> {
		val excluded = buildSet {
			addAll(inputs.blockedPeerIds)
			inputs.savedDevices.forEach { add(it.endpointId) }
			inputs.relationships.forEach { relationship ->
				when (relationship.state) {
					DeviceRelationshipStateModel.PendingIncoming,
					DeviceRelationshipStateModel.PendingOutgoing,
					DeviceRelationshipStateModel.Saved,
					DeviceRelationshipStateModel.Blocked,
					-> add(relationship.remoteEndpointId)
					DeviceRelationshipStateModel.Revoked -> Unit
				}
			}
		}
		return sessions.filter { it.peerEndpointId !in excluded }.distinctBy(PairingEligibilityModel::peerEndpointId)
	}

	private fun nextPairingPrompt(
		relationships: List<DeviceRelationshipModel>,
		eligibilities: List<PairingEligibilityModel>,
		savedNames: Map<String, String>,
		dismissedEligibilityIds: Set<String>,
	): PairingPrompt? {
		val incoming = relationships.firstOrNull { it.state == DeviceRelationshipStateModel.PendingIncoming }
		if (incoming != null) return PairingPrompt.IncomingRequest(incoming.remoteEndpointId, incoming.remoteDisplayName)
		return eligibilities.firstOrNull { it.peerEndpointId !in dismissedEligibilityIds }?.let {
			PairingPrompt.Eligibility(it.peerEndpointId, it.remoteDisplayName)
		}
	}

	private fun TargetedTransferModel.toExperienceItem(
		savedNames: Map<String, String>,
	): SavedDeviceTransferItem {
		val outgoing = role == TargetedTransferRoleModel.Sender
		val peerEndpointId = if (outgoing) receiverEndpointId else senderEndpointId
		val direction = if (outgoing) SavedDeviceTransferDirection.Outgoing else SavedDeviceTransferDirection.Incoming
		return SavedDeviceTransferItem(
			id = id,
			peerEndpointId = peerEndpointId,
			peerDisplayName = savedNames[peerEndpointId],
			direction = direction,
			transferName = transferName,
			fileCount = fileCount,
			totalSize = totalSize,
			verifiedBytes = verifiedBytes,
			state = state,
			createdAt = createdAt,
			updatedAt = updatedAt,
			availableActions = savedDeviceTransferActions(direction, state),
			progressFraction = savedDeviceTransferProgress(direction, state, verifiedBytes, totalSize),
		)
	}
}

private fun SavedDeviceModel.displayNameOrNull(): String? =
	localLabel?.takeIf(String::isNotBlank) ?: remoteDisplayName?.takeIf(String::isNotBlank)
