import XCTest
@testable import VniDrop

final class SavedDevicesReadModelTests: XCTestCase {
	private let readModel = SavedDevicesReadModel()

	func testTransferActionMatrixIsDerivedBeforeRendering() {
		let activeStates: [TargetedTransferStateModel] = [
			.preparing, .offering, .awaitingApproval, .approved,
			.connecting, .transferring, .interrupted,
		]
		let terminalStates: [TargetedTransferStateModel] = [
			.completed, .declined, .cancelled, .failed,
		]

		for state in activeStates {
			XCTAssertEqual(item(state, .sender).availableActions, [.cancel], "outgoing \(state)")
			let expected: [SavedDeviceTransferAction]
			switch state {
			case .approved: expected = [.receive, .cancel]
			case .interrupted: expected = [.resume, .cancel]
			default: expected = [.cancel]
			}
			XCTAssertEqual(item(state, .receiver).availableActions, expected, "incoming \(state)")
		}
		for state in terminalStates {
			for role: TargetedTransferRoleModel in [.sender, .receiver] {
				XCTAssertEqual(item(state, role).availableActions, [.delete], "\(role) \(state)")
			}
		}
	}

	func testPendingPeerKeepsTheNameFromItsRequestAfterTheEligibilityIsUsed() {
		var outgoing = relationship("emulator", .pendingOutgoing, 1)
		outgoing.remoteDisplayName = "Pixel 9"
		outgoing.remotePlatform = .android
		outgoing.remoteFormFactor = .phone
		var state = SavedDevicesState()
		state.pendingRelationships = [outgoing]

		XCTAssertEqual(state.pendingName(for: "emulator"), "Pixel 9")
		XCTAssertEqual(state.pendingKind(for: "emulator"), DeviceKindModel(platform: .android, formFactor: .phone))
	}

	func testIncomingPromptNamesThePeerFromItsRequest() {
		var incoming = relationship("phone", .pendingIncoming, 1)
		incoming.remoteDisplayName = "Ana’s phone"
		let snapshot = readModel.derive(SavedDevicesReadInputs(relationships: [incoming]))

		XCTAssertEqual(snapshot.nextPairingPrompt, .incomingRequest(peerEndpointId: "phone", remoteDisplayName: "Ana’s phone"))
	}

	func testDurableRoleOwnsDirectionEvenWhenEndpointIdentityHasChanged() {
		let outgoing = transfer(
			"outgoing", .sender, .completed, 1,
			senderEndpointId: "retired-local-identity", receiverEndpointId: "phone"
		)
		let incoming = transfer(
			"incoming", .receiver, .completed, 2,
			senderEndpointId: "laptop", receiverEndpointId: "retired-local-identity"
		)
		let items = Dictionary(
			uniqueKeysWithValues: readModel.derive(
				SavedDevicesReadInputs(targetedTransfers: [outgoing, incoming])
			).targetedTransfers.map { ($0.id, $0) }
		)

		XCTAssertEqual(items["outgoing"]?.direction, .outgoing)
		XCTAssertEqual(items["outgoing"]?.peerEndpointId, "phone")
		XCTAssertEqual(items["incoming"]?.direction, .incoming)
		XCTAssertEqual(items["incoming"]?.peerEndpointId, "laptop")
	}

	func testProgressFactsAreReceiverOnlyAndSurviveInterruption() {
		for state: TargetedTransferStateModel in [.connecting, .transferring, .interrupted] {
			XCTAssertEqual(item(state, .receiver).progressFraction ?? -1, 0.4, accuracy: 0.001)
			XCTAssertNil(item(state, .sender).progressFraction)
		}
		XCTAssertNil(item(.approved, .receiver).progressFraction)
		XCTAssertNil(item(.completed, .receiver).progressFraction)
	}

	func testDurableReadsProduceOneSortedJoinedPlatformSnapshot() {
		let snapshot = readModel.derive(
			SavedDevicesReadInputs(
				eligibilities: [eligibility("dismissed", 4), eligibility("eligible", 2)],
				relationships: [
					relationship("old-outgoing", .pendingOutgoing, 1),
					relationship("incoming", .pendingIncoming, 3),
					relationship("saved", .saved, 5),
				],
				savedDevices: [
					device("peer", "Desk", "Remote", 2),
					device("older", nil, "Laptop", 1),
				],
				pendingOffers: [offer("later", 9), offer("earlier", 7)],
				targetedTransfers: [
					transfer("old", .sender, .completed, 1),
					transfer("deleted", .sender, .deleted, 3),
					transfer("new", .receiver, .interrupted, 2),
				]
			),
			dismissedEligibilityIds: ["dismissed"]
		)

		XCTAssertEqual(snapshot.eligibilities.map(\.peerEndpointId), ["dismissed", "eligible"])
		XCTAssertEqual(snapshot.pendingRelationships.map(\.remoteEndpointId), ["incoming", "old-outgoing"])
		XCTAssertEqual(snapshot.savedDevices.map(\.endpointId), ["peer", "older"])
		XCTAssertEqual(snapshot.pendingOffers.map(\.transferId), ["earlier", "later"])
		XCTAssertEqual(snapshot.targetedTransfers.map(\.id), ["new", "old"])
		XCTAssertEqual(snapshot.targetedTransfers.first { $0.id == "old" }?.peerDisplayName, "Desk")
		XCTAssertEqual(snapshot.nextPairingPrompt, .incomingRequest(peerEndpointId: "incoming", remoteDisplayName: nil))
	}

	func testSeveralInvitationSessionsForOnePeerMakeOneRememberDecisionNamedByTheNewest() {
		let older = session("laptop", "s1", 1, name: "Old name")
		let newer = session("laptop", "s2", 5, name: "Site laptop")
		let snapshot = readModel.derive(SavedDevicesReadInputs(eligibilities: [older, newer, session("phone", "s3", 3)]))

		XCTAssertEqual(snapshot.eligibilities.map(\.sessionId), ["s2", "s3"])
		XCTAssertEqual(snapshot.nextPairingPrompt, .eligibility(peerEndpointId: "laptop", remoteDisplayName: "Site laptop"))
	}

	func testAPeerWithARequestInEitherDirectionSavedOrBlockedOffersNoRememberDecision() {
		var incoming = relationship("incoming", .pendingIncoming, 1)
		incoming.remoteDisplayName = "Kept with request"
		let snapshot = readModel.derive(
			SavedDevicesReadInputs(
				eligibilities: ["incoming", "outgoing", "saved", "blocked", "declined-before", "fresh"].enumerated()
					.map { session($1, "s-\($1)", Int64($0), name: $1 == "incoming" ? "Market day" : nil) },
				relationships: [
					incoming,
					relationship("outgoing", .pendingOutgoing, 2),
					relationship("declined-before", .revoked, 3),
				],
				savedDevices: [device("saved", nil, "Desk", 1)],
				blockedPeerIds: ["blocked"]
			)
		)

		XCTAssertEqual(snapshot.eligibilities.map(\.peerEndpointId), ["fresh", "declined-before"])
		// The request outranks the eligibility, and carries the newest session's name.
		XCTAssertEqual(snapshot.nextPairingPrompt, .incomingRequest(peerEndpointId: "incoming", remoteDisplayName: "Market day"))
		XCTAssertEqual(snapshot.pendingRelationships.first { $0.remoteEndpointId == "incoming" }?.remoteDisplayName, "Market day")
	}

	func testAfterRememberTheLingeringEligibilityDoesNotAskAgain() {
		let snapshot = readModel.derive(
			SavedDevicesReadInputs(
				eligibilities: [session("laptop", "s1", 1)],
				relationships: [relationship("laptop", .pendingOutgoing, 2)]
			)
		)

		XCTAssertTrue(snapshot.eligibilities.isEmpty)
		XCTAssertNil(snapshot.nextPairingPrompt)
	}

	func testRelationshipRowsDoNotSynthesizeSavedDevicesOrTerminalDecisions() {
		let snapshot = readModel.derive(
			SavedDevicesReadInputs(
				relationships: [
					relationship("saved-without-device", .saved, 4),
					relationship("revoked", .revoked, 3),
					relationship("blocked", .blocked, 2),
					relationship("pending", .pendingOutgoing, 1),
				]
			)
		)

		XCTAssertEqual(snapshot.pendingRelationships.map(\.remoteEndpointId), ["pending"])
		XCTAssertTrue(snapshot.savedDevices.isEmpty)
		XCTAssertNil(snapshot.nextPairingPrompt)
	}

	func testLifecycleInputsRemainIndependentDurableHistoryFacts() {
		let snapshot = readModel.derive(
			SavedDevicesReadInputs(
				pendingOffers: [offer("pending-live-offer", 1)],
				targetedTransfers: [
					transfer("cancelled", .sender, .cancelled, 4),
					transfer("approval-race", .receiver, .cancelled, 3),
					transfer("failed-attempt", .sender, .failed, 2),
					transfer("retry", .sender, .offering, 1),
				]
			)
		)

		XCTAssertEqual(
			snapshot.targetedTransfers.map(\.id),
			["cancelled", "approval-race", "failed-attempt", "retry"]
		)
		XCTAssertEqual(snapshot.targetedTransfers.first { $0.id == "cancelled" }?.availableActions, [.delete])
		XCTAssertEqual(snapshot.targetedTransfers.first { $0.id == "approval-race" }?.availableActions, [.delete])
		XCTAssertEqual(snapshot.targetedTransfers.first { $0.id == "failed-attempt" }?.availableActions, [.delete])
		XCTAssertEqual(snapshot.targetedTransfers.first { $0.id == "retry" }?.availableActions, [.cancel])
		XCTAssertEqual(snapshot.pendingOffers.map(\.transferId), ["pending-live-offer"])
	}

	func testRefreshAndRestartNeedOnlyDurableReadsNotAnEventPayload() {
		let inputs = SavedDevicesReadInputs(
			savedDevices: [device("peer", nil, "Phone", 1)],
			targetedTransfers: [transfer("transfer", .sender, .failed, 1)]
		)
		XCTAssertEqual(readModel.derive(inputs), SavedDevicesReadModel().derive(inputs))
	}

	private func item(
		_ state: TargetedTransferStateModel,
		_ role: TargetedTransferRoleModel
	) -> SavedDeviceTransferItem {
		readModel.derive(
			SavedDevicesReadInputs(targetedTransfers: [transfer("id", role, state, 1)])
		).targetedTransfers[0]
	}

	private func session(_ peer: String, _ id: String, _ createdAt: Int64, name: String? = nil) -> PairingEligibilityModel {
		PairingEligibilityModel(
			peerEndpointId: peer, remoteDisplayName: name, sessionId: id,
			protocolVersion: 1, createdAt: createdAt, expiresAt: createdAt + 10
		)
	}

	private func eligibility(_ peer: String, _ createdAt: Int64) -> PairingEligibilityModel {
		PairingEligibilityModel(
			peerEndpointId: peer, remoteDisplayName: nil, sessionId: "session-\(peer)",
			protocolVersion: 1, createdAt: createdAt, expiresAt: createdAt + 10
		)
	}

	private func relationship(
		_ peer: String,
		_ state: DeviceRelationshipStateModel,
		_ updatedAt: Int64
	) -> DeviceRelationshipModel {
		DeviceRelationshipModel(
			remoteEndpointId: peer, state: state, generation: 1,
			minimumProtocolVersion: 1, createdAt: 0, updatedAt: updatedAt
		)
	}

	private func device(
		_ id: String,
		_ label: String?,
		_ remoteName: String?,
		_ createdAt: Int64
	) -> SavedDeviceModel {
		SavedDeviceModel(
			endpointId: id, localLabel: label, remoteDisplayName: remoteName,
			createdAt: createdAt, lastAuthenticatedAt: createdAt
		)
	}

	private func offer(_ id: String, _ receivedAt: Int64) -> PendingTargetedOfferModel {
		PendingTargetedOfferModel(
			transferId: id, senderEndpointId: "peer", receiverEndpointId: "local",
			manifestId: "manifest-\(id)", contentHash: "hash-\(id)", transferName: id,
			fileCount: 1, totalSize: 100, protocolVersion: 1, receivedAt: receivedAt
		)
	}

	private func transfer(
		_ id: String,
		_ role: TargetedTransferRoleModel,
		_ state: TargetedTransferStateModel,
		_ updatedAt: Int64,
		senderEndpointId: String? = nil,
		receiverEndpointId: String? = nil
	) -> TargetedTransferModel {
		TargetedTransferModel(
			id: id, role: role,
			senderEndpointId: senderEndpointId ?? (role == .sender ? "local" : "peer"),
			receiverEndpointId: receiverEndpointId ?? (role == .sender ? "peer" : "local"),
			manifestId: "manifest-\(id)",
			transferName: id, fileCount: 1,
			totalSize: 100, verifiedBytes: 40, state: state,
			createdAt: 0, updatedAt: updatedAt
		)
	}
}
