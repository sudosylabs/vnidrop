import Foundation

struct SavedDevicesReadInputs: Equatable {
	let eligibilities: [PairingEligibilityModel]
	let relationships: [DeviceRelationshipModel]
	let savedDevices: [SavedDeviceModel]
	let pendingOffers: [PendingTargetedOfferModel]
	let targetedTransfers: [TargetedTransferModel]
	let blockedPeerIds: [String]

	init(
		eligibilities: [PairingEligibilityModel] = [],
		relationships: [DeviceRelationshipModel] = [],
		savedDevices: [SavedDeviceModel] = [],
		pendingOffers: [PendingTargetedOfferModel] = [],
		targetedTransfers: [TargetedTransferModel] = [],
		blockedPeerIds: [String] = []
	) {
		self.eligibilities = eligibilities
		self.relationships = relationships
		self.savedDevices = savedDevices
		self.pendingOffers = pendingOffers
		self.targetedTransfers = targetedTransfers
		self.blockedPeerIds = blockedPeerIds
	}
}

struct SavedDevicesReadSnapshot: Equatable {
	/// Peers this device can offer to remember: one per peer, newest session first. See
	/// `rememberable` for which peers are left out.
	let eligibilities: [PairingEligibilityModel]
	/// Requests waiting on either side, each carrying the best name known for its peer.
	let pendingRelationships: [DeviceRelationshipModel]
	let savedDevices: [SavedDeviceModel]
	let pendingOffers: [PendingTargetedOfferModel]
	let targetedTransfers: [SavedDeviceTransferItem]
	let senderDisplayNames: [String: String]
	let nextPairingPrompt: PairingPrompt?
}

/// Derives stable Saved Devices presentation facts from authoritative core
/// reads. Core events only trigger another read; they are deliberately absent.
struct SavedDevicesReadModel {
	func derive(
		_ inputs: SavedDevicesReadInputs,
		dismissedEligibilityIds: Set<String> = []
	) -> SavedDevicesReadSnapshot {
		let savedNames = inputs.savedDevices.reduce(into: [String: String]()) { names, device in
			if let name = device.displayNameOrNil { names[device.endpointId] = name }
		}
		let sessions = inputs.eligibilities.sorted { $0.createdAt > $1.createdAt }
		var newestSession: [String: PairingEligibilityModel] = [:]
		for session in sessions where newestSession[session.peerEndpointId] == nil {
			newestSession[session.peerEndpointId] = session
		}
		let pendingRelationships = inputs.relationships
			.filter { $0.state == .pendingIncoming || $0.state == .pendingOutgoing }
			.sorted { $0.updatedAt > $1.updatedAt }
			.map { relationship in
				var named = relationship
				named.remoteDisplayName = newestSession[relationship.remoteEndpointId]?.remoteDisplayName
					?? relationship.remoteDisplayName
					?? savedNames[relationship.remoteEndpointId]
				return named
			}
		let eligibilities = rememberable(sessions, inputs: inputs)

		return SavedDevicesReadSnapshot(
			eligibilities: eligibilities,
			pendingRelationships: pendingRelationships,
			savedDevices: inputs.savedDevices.sorted { $0.createdAt > $1.createdAt },
			pendingOffers: inputs.pendingOffers.sorted { $0.receivedAt < $1.receivedAt },
			targetedTransfers: inputs.targetedTransfers
				.filter { $0.state != .deleted }
				.sorted { $0.updatedAt > $1.updatedAt }
				.map { transferItem($0, savedNames: savedNames) },
			senderDisplayNames: savedNames,
			nextPairingPrompt: nextPairingPrompt(
				pendingRelationships,
				eligibilities: eligibilities,
				savedNames: savedNames,
				dismissedEligibilityIds: dismissedEligibilityIds
			)
		)
	}

	/// One Remember decision per peer, however many invitation sessions it has: the
	/// core picks the session itself (the pending one on a retry, otherwise the newest),
	/// so the UI never chooses between them. A peer gets no Remember decision while it is
	/// blocked or saved, or while a request is pending in either direction: eligibility
	/// outlives a request, and asking again would answer a question already asked.
	/// A revoked or declined relationship leaves the peer rememberable again.
	private func rememberable(
		_ sessions: [PairingEligibilityModel],
		inputs: SavedDevicesReadInputs
	) -> [PairingEligibilityModel] {
		var excluded = Set(inputs.blockedPeerIds).union(inputs.savedDevices.map(\.endpointId))
		for relationship in inputs.relationships {
			switch relationship.state {
			case .pendingIncoming, .pendingOutgoing, .saved, .blocked:
				excluded.insert(relationship.remoteEndpointId)
			case .revoked:
				break
			}
		}
		var seen = Set<String>()
		return sessions.filter { !excluded.contains($0.peerEndpointId) && seen.insert($0.peerEndpointId).inserted }
	}

	private func nextPairingPrompt(
		_ relationships: [DeviceRelationshipModel],
		eligibilities: [PairingEligibilityModel],
		savedNames: [String: String],
		dismissedEligibilityIds: Set<String>
	) -> PairingPrompt? {
		if let incoming = relationships.first(where: { $0.state == .pendingIncoming }) {
			return .incomingRequest(
				peerEndpointId: incoming.remoteEndpointId,
				remoteDisplayName: incoming.remoteDisplayName
			)
		}
		guard let eligibility = eligibilities.first(where: {
			!dismissedEligibilityIds.contains($0.peerEndpointId)
		}) else { return nil }
		return .eligibility(
			peerEndpointId: eligibility.peerEndpointId,
			remoteDisplayName: eligibility.remoteDisplayName
		)
	}

	private func transferItem(
		_ transfer: TargetedTransferModel,
		savedNames: [String: String]
	) -> SavedDeviceTransferItem {
		let outgoing = transfer.role == .sender
		let peerEndpointId = outgoing ? transfer.receiverEndpointId : transfer.senderEndpointId
		return SavedDeviceTransferItem(
			id: transfer.id,
			peerEndpointId: peerEndpointId,
			peerDisplayName: savedNames[peerEndpointId],
			direction: outgoing ? .outgoing : .incoming,
			transferName: transfer.transferName,
			fileCount: transfer.fileCount,
			totalSize: transfer.totalSize,
			verifiedBytes: transfer.verifiedBytes,
			state: transfer.state,
			createdAt: transfer.createdAt,
			updatedAt: transfer.updatedAt
		)
	}
}
