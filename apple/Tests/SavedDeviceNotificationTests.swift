import XCTest
@testable import VniDrop

@MainActor
final class SavedDeviceNotificationTests: XCTestCase {
	private static let peer = "peer-endpoint"

	private func state(
		pendingRelationships: [DeviceRelationshipModel] = [],
		eligibilities: [PairingEligibilityModel] = [],
		savedDevices: [SavedDeviceModel] = [],
		offers: [PendingTargetedOfferModel] = [],
		senderDisplayNames: [String: String] = [:],
		transfers: [SavedDeviceTransferItem] = []
	) -> SavedDevicesState {
		var state = SavedDevicesState()
		state.isLoading = false
		state.pendingRelationships = pendingRelationships
		state.eligibilities = eligibilities
		state.savedDevices = savedDevices
		state.targetedOffers.pending = offers
		state.targetedOffers.senderDisplayNames = senderDisplayNames
		state.targetedTransfers = transfers
		return state
	}

	private func relationship(_ state: DeviceRelationshipStateModel) -> DeviceRelationshipModel {
		DeviceRelationshipModel(
			remoteEndpointId: Self.peer, state: state, generation: 1,
			minimumProtocolVersion: 1, createdAt: 1, updatedAt: 1
		)
	}

	private func offer(_ transferId: String = "t1") -> PendingTargetedOfferModel {
		PendingTargetedOfferModel(
			transferId: transferId, senderEndpointId: Self.peer, receiverEndpointId: "me",
			manifestId: "m", contentHash: "h", transferName: "Photos", fileCount: 1,
			totalSize: 10, protocolVersion: 1, receivedAt: 1
		)
	}

	private func transferItem(
		id: String = "t1",
		state: TargetedTransferStateModel,
		direction: SavedDeviceTransferDirection = .incoming
	) -> SavedDeviceTransferItem {
		SavedDeviceTransferItem(
			id: id, peerEndpointId: Self.peer, peerDisplayName: "Studio Mac",
			direction: direction, transferName: "Photos", fileCount: 1, totalSize: 10,
			verifiedBytes: 10, state: state, createdAt: 1, updatedAt: 1
		)
	}

	// MARK: - Prompts

	func testIncomingPairingRequestIsPlanned() {
		let planned = plannedSavedDevicePrompts(state(pendingRelationships: [relationship(.pendingIncoming)]))

		XCTAssertEqual(planned.map(\.kind), [.pairingRequest])
		XCTAssertEqual(planned.first?.id, "pairing-request-\(Self.peer)")
	}

	func testOutgoingPairingRequestIsNotPlanned() {
		// We are the ones waiting; there is nothing for the user to answer.
		let planned = plannedSavedDevicePrompts(state(pendingRelationships: [relationship(.pendingOutgoing)]))

		XCTAssertTrue(planned.isEmpty)
	}

	func testPairingRequestUsesEligibilityNameWhenAvailable() {
		let eligibility = PairingEligibilityModel(
			peerEndpointId: Self.peer, remoteDisplayName: "Alice's Mac", sessionId: "s",
			protocolVersion: 1, createdAt: 1, expiresAt: 2
		)
		// The read model resolves the request's name from the eligibility, as in the app.
		let snapshot = SavedDevicesReadModel().derive(SavedDevicesReadInputs(
			eligibilities: [eligibility],
			relationships: [relationship(.pendingIncoming)]
		))
		let planned = plannedSavedDevicePrompts(state(pendingRelationships: snapshot.pendingRelationships))

		XCTAssertEqual(planned.first?.deviceName, "Alice's Mac")
	}

	func testPendingOfferIsPlannedWithSenderNameOnlyWhenSaved() {
		let unnamed = plannedSavedDevicePrompts(state(offers: [offer()]))
		XCTAssertEqual(unnamed.map(\.kind), [.targetedOffer])
		// An unsaved sender has no name we can vouch for.
		XCTAssertNil(unnamed.first?.deviceName)

		let named = plannedSavedDevicePrompts(state(
			offers: [offer()],
			senderDisplayNames: [Self.peer: "Studio Mac"]
		))
		XCTAssertEqual(named.first?.deviceName, "Studio Mac")
	}

	func testPromptIdsAreStablePerSubject() {
		// Stable ids are what let the coordinator withdraw a prompt once answered.
		let first = plannedSavedDevicePrompts(state(offers: [offer()]))
		let second = plannedSavedDevicePrompts(state(offers: [offer()]))

		XCTAssertEqual(first.map(\.id), second.map(\.id))
	}

	// MARK: - Terminal outcomes

	func testCompletedAndFailedTransfersArePlanned() {
		let planned = plannedTargetedOutcomes(
			[transferItem(id: "a", state: .completed), transferItem(id: "b", state: .failed)],
			published: []
		)

		XCTAssertEqual(planned.map(\.kind), [.targetedReceiveCompleted, .targetedReceiveFailed])
	}

	func testOutcomeWordingFollowsDirection() {
		// On the sending device it is the *peer* that finished downloading. Using
		// the receive wording here told the sender it had downloaded its own files.
		let outgoing = plannedTargetedOutcomes(
			[
				transferItem(id: "a", state: .completed, direction: .outgoing),
				transferItem(id: "b", state: .failed, direction: .outgoing),
			],
			published: []
		)
		XCTAssertEqual(outgoing.map(\.kind), [.targetedSendCompleted, .targetedSendFailed])

		let incoming = plannedTargetedOutcomes(
			[transferItem(id: "c", state: .completed, direction: .incoming)],
			published: []
		)
		XCTAssertEqual(incoming.map(\.kind), [.targetedReceiveCompleted])
	}

	func testIdsDoNotCollideAcrossDirections() {
		let incoming = plannedTargetedOutcomes([transferItem(state: .completed)], published: [])
		let outgoing = plannedTargetedOutcomes(
			[transferItem(state: .completed, direction: .outgoing)], published: []
		)

		XCTAssertNotEqual(incoming.first?.id, outgoing.first?.id)
	}

	func testUserDrivenTerminalStatesAreNotPlanned() {
		// The user already knows: they cancelled or declined it themselves.
		let planned = plannedTargetedOutcomes(
			[
				transferItem(id: "a", state: .cancelled),
				transferItem(id: "b", state: .declined),
				transferItem(id: "c", state: .transferring),
			],
			published: []
		)

		XCTAssertTrue(planned.isEmpty)
	}

	func testAlreadyPublishedOutcomesAreNotReplanned() {
		let first = plannedTargetedOutcomes([transferItem(state: .completed)], published: [])
		XCTAssertEqual(first.count, 1)

		let second = plannedTargetedOutcomes(
			[transferItem(state: .completed)],
			published: Set(first.map(\.id))
		)
		XCTAssertTrue(second.isEmpty)
	}

	/// Saved-device transfers that ended before launch must not notify. The
	/// coordinator starts before the list loads, as in `AppSession`, so it must
	/// not take the empty pre-load state as the history to skip.
	func testOutcomesFromBeforeLaunchDoNotNotify() async {
		let gateway = FakeCoreGateway()
		var core = CoreState()
		core.isInitialized = true
		core.status = CoreStatus(endpointId: "local", activeTransfers: 0, activeShares: 0)
		gateway.setState(core)
		gateway.targetedTransfers = [targeted("old")]
		let publisher = RecordingNotificationPublisher()
		let visibility = AppVisibility()
		visibility.setForeground(false)  // iOS notifies only from the background.
		let model = SavedDevicesModel(
			repository: gateway, fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(), messages: UiMessageController()
		)
		let coordinator = SavedDeviceNotificationCoordinator(
			model: model, notifications: publisher, visibility: visibility, messages: UiMessageController()
		)
		await waitUntil { model.state.targetedTransfers.count == 1 }

		gateway.targetedTransfers.append(targeted("new"))
		gateway.emit(.targetedTransferChanged)

		await waitUntil { !publisher.published.isEmpty }
		XCTAssertEqual(publisher.published.map(\.id), ["targeted-receive-completed-new"])
		withExtendedLifetime(coordinator) {}
	}

	/// Offers and pairing requests carry their alert's buttons, and a press
	/// answers the request that notification was shown for.
	func testNotificationButtonsAnswerOffersAndPairingRequests() async {
		let gateway = FakeCoreGateway()
		var core = CoreState()
		core.isInitialized = true
		core.status = CoreStatus(endpointId: "local", activeTransfers: 0, activeShares: 0)
		gateway.setState(core)
		gateway.pendingTargetedOffers = [offer("t1")]
		gateway.deviceRelationships = [relationship(.pendingIncoming)]
		let publisher = RecordingNotificationPublisher()
		let visibility = AppVisibility()
		visibility.setForeground(false)  // iOS notifies only from the background.
		let model = SavedDevicesModel(
			repository: gateway, fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(), messages: UiMessageController()
		)
		let coordinator = SavedDeviceNotificationCoordinator(
			model: model, notifications: publisher, visibility: visibility, messages: UiMessageController()
		)
		await waitUntil { publisher.published.count == 2 }
		let answers = Dictionary(uniqueKeysWithValues: publisher.published.map { ($0.id, $0.answers) })
		XCTAssertEqual(answers, [
			"pairing-request-\(Self.peer)": .rememberOrDecline,
			"targeted-offer-t1": .approveOrDecline,
		])

		publisher.press("targeted-offer-gone", accepted: true)
		publisher.press("targeted-offer-t1", accepted: false)
		publisher.press("pairing-request-\(Self.peer)", accepted: true)
		await waitUntil { !gateway.offerResponses.isEmpty && !gateway.pairingResponses.isEmpty }

		XCTAssertEqual(gateway.offerResponses.map(\.transferId), ["t1"])
		XCTAssertEqual(gateway.offerResponses.first?.accepted, false)
		XCTAssertEqual(gateway.pairingResponses.map(\.peerEndpointId), [Self.peer])
		XCTAssertEqual(gateway.pairingResponses.first?.accepted, true)
		withExtendedLifetime(coordinator) {}
	}

	/// Regression: a pairing request alerted again each time the app went back to
	/// the background, because foregrounding forgot which requests had alerted.
	func testWaitingPairingRequestAlertsOnceAcrossForegrounding() async {
		let gateway = FakeCoreGateway()
		var core = CoreState()
		core.isInitialized = true
		core.status = CoreStatus(endpointId: "local", activeTransfers: 0, activeShares: 0)
		gateway.setState(core)
		gateway.deviceRelationships = [relationship(.pendingIncoming)]
		let publisher = RecordingNotificationPublisher()
		let visibility = AppVisibility()
		visibility.setForeground(false)
		let model = SavedDevicesModel(
			repository: gateway, fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(), messages: UiMessageController()
		)
		let coordinator = SavedDeviceNotificationCoordinator(
			model: model, notifications: publisher, visibility: visibility, messages: UiMessageController()
		)
		await waitUntil { publisher.published.count == 1 }

		// The coordinator reads visibility when its task runs, so let each change land.
		for _ in 0..<3 {
			visibility.setForeground(true)
			try? await Task.sleep(for: .milliseconds(50))
			visibility.setForeground(false)
			try? await Task.sleep(for: .milliseconds(50))
		}
		gateway.emit(.pairingChanged)
		try? await Task.sleep(for: .milliseconds(200))
		XCTAssertEqual(publisher.published.map(\.id), ["pairing-request-\(Self.peer)"])

		// Once the request is gone, a new request from the same device alerts again.
		gateway.deviceRelationships = []
		gateway.emit(.pairingChanged)
		await waitUntil { model.state.pendingRelationships.isEmpty }
		gateway.deviceRelationships = [relationship(.pendingIncoming)]
		gateway.emit(.pairingChanged)
		await waitUntil { publisher.published.count == 2 }
		withExtendedLifetime(coordinator) {}
	}

	/// Regression: Remember pressed on a notification while the app was not
	/// running arrived before saved-device state loaded, and was dropped.
	func testNotificationAnswerBeforeFirstLoadIsKept() async {
		let gateway = FakeCoreGateway()
		gateway.deviceRelationships = [relationship(.pendingIncoming)]
		let publisher = RecordingNotificationPublisher()
		let model = SavedDevicesModel(
			repository: gateway, fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(), messages: UiMessageController()
		)
		let coordinator = SavedDeviceNotificationCoordinator(
			model: model, notifications: publisher, visibility: AppVisibility(), messages: UiMessageController()
		)
		XCTAssertTrue(model.state.isLoading)
		publisher.press("pairing-request-\(Self.peer)", accepted: true)

		var core = CoreState()
		core.isInitialized = true
		core.status = CoreStatus(endpointId: "local", activeTransfers: 0, activeShares: 0)
		gateway.setState(core)
		await waitUntil { !gateway.pairingResponses.isEmpty }
		XCTAssertEqual(gateway.pairingResponses.map(\.peerEndpointId), [Self.peer])
		XCTAssertEqual(gateway.pairingResponses.first?.accepted, true)
		withExtendedLifetime(coordinator) {}
	}

	private func targeted(_ id: String) -> TargetedTransferModel {
		TargetedTransferModel(
			id: id, role: .receiver, senderEndpointId: "peer", receiverEndpointId: "local", manifestId: "m",
			transferName: "Photos", fileCount: 1, totalSize: 1, verifiedBytes: 1,
			state: .completed, createdAt: 1, updatedAt: 1
		)
	}
}
