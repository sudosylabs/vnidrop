import XCTest
import Combine
@testable import VniDrop

@MainActor
final class SavedDevicesModelTests: XCTestCase {
	private var gateway: FakeCoreGateway!
	private var fileSystem: FakeFileSystemService!
	private var messages: UiMessageController!

	override func setUp() async throws {
		gateway = FakeCoreGateway()
		fileSystem = FakeFileSystemService()
		messages = UiMessageController()
	}

	/// Builds the model and lets the initial refresh settle. The model loads on the
	/// combined (preferences, isInitialized) signal, so the core must look ready.
	private func makeModel() async -> SavedDevicesModel {
		var state = CoreState()
		state.isInitialized = true
		state.status = CoreStatus(endpointId: Self.localEndpoint, activeTransfers: 0, activeShares: 0)
		gateway.setState(state)
		let model = SavedDevicesModel(
			repository: gateway,
			fileSystemService: fileSystem,
			preferences: Fixtures.preferences(),
			messages: messages
		)
		await waitUntil { !model.state.isLoading }
		return model
	}

	private static let localEndpoint = "local-endpoint"
	private static let peer = "peer-endpoint"

	private func savedDevice(
		_ endpointId: String = peer,
		localLabel: String? = nil,
		remoteDisplayName: String? = "Remote Name",
		createdAt: Int64 = 1
	) -> SavedDeviceModel {
		SavedDeviceModel(
			endpointId: endpointId, localLabel: localLabel, remoteDisplayName: remoteDisplayName,
			createdAt: createdAt, lastAuthenticatedAt: nil
		)
	}

	private func pendingOffer(
		id: String = "t1",
		sender: String = peer
	) -> PendingTargetedOfferModel {
		PendingTargetedOfferModel(
			transferId: id, senderEndpointId: sender, receiverEndpointId: Self.localEndpoint,
			manifestId: "m1", contentHash: "hash", transferName: "Photos",
			fileCount: 1, totalSize: 100, protocolVersion: 1, receivedAt: 1
		)
	}

	private func transfer(
		id: String = "t1",
		sender: String = localEndpoint,
		receiver: String = peer,
		role: TargetedTransferRoleModel? = nil,
		state: TargetedTransferStateModel = .completed,
		verifiedBytes: UInt64 = 0,
		totalSize: UInt64 = 100,
		updatedAt: Int64 = 1
	) -> TargetedTransferModel {
		TargetedTransferModel(
			// Matches what the core records for a row created under the current
			// identity; pass `role` explicitly to model one that predates a reset.
			id: id, role: role ?? (sender == Self.localEndpoint ? .sender : .receiver),
			senderEndpointId: sender, receiverEndpointId: receiver, manifestId: "m",
			transferName: "Photos", fileCount: 2, totalSize: totalSize, verifiedBytes: verifiedBytes,
			state: state, createdAt: 1, updatedAt: updatedAt
		)
	}

	private func relationship(
		_ endpointId: String = peer,
		state: DeviceRelationshipStateModel,
		updatedAt: Int64 = 1
	) -> DeviceRelationshipModel {
		DeviceRelationshipModel(
			remoteEndpointId: endpointId, state: state, generation: 1,
			minimumProtocolVersion: 1, createdAt: 1, updatedAt: updatedAt
		)
	}

	private func eligibility(
		_ endpointId: String = peer,
		remoteDisplayName: String? = "Eligible Device",
		createdAt: Int64 = 1
	) -> PairingEligibilityModel {
		PairingEligibilityModel(
			peerEndpointId: endpointId, remoteDisplayName: remoteDisplayName, sessionId: "s",
			protocolVersion: 1, createdAt: createdAt, expiresAt: createdAt + 86_400
		)
	}

	// MARK: - Snapshot composition

	func testAttentionCountsDecisionsWaitingOnThisDeviceOnce() async {
		gateway.deviceRelationships = [
			relationship(state: .pendingIncoming),
			relationship("outgoing-peer", state: .pendingOutgoing),
		]
		// The first eligibility duplicates the incoming request's peer.
		gateway.pairingEligibilities = [eligibility(), eligibility("other-peer")]
		let model = await makeModel()

		XCTAssertEqual(model.state.eligibilities.map(\.peerEndpointId), ["other-peer"])
		XCTAssertEqual(model.state.attentionCount, 2)
	}

	func testUnblockRemovesTheDeviceFromTheBlockedList() async {
		gateway.blockedDevices = [Self.peer]
		let model = await makeModel()
		XCTAssertEqual(model.state.blockedPeerIds, [Self.peer])

		gateway.blockedDevices = []
		model.unblock(Self.peer)
		await waitUntil { model.state.blockedPeerIds.isEmpty }

		XCTAssertEqual(gateway.unblockedCalls, [Self.peer])
	}

	func testOpenDeviceSelectsItAndCloseClearsIt() async {
		let model = await makeModel()
		model.openDevice(Self.peer)
		XCTAssertEqual(model.state.selectedPeerId, Self.peer)
		model.closeDevice()
		XCTAssertNil(model.state.selectedPeerId)
	}


	func testShowReceivedTransferRevealsItInTheReceiveFolder() async {
		gateway.savedDevices = [savedDevice()]
		gateway.deviceRelationships = [relationship(state: .saved)]
		gateway.targetedTransfers = [
			transfer(id: "in", sender: Self.peer, receiver: Self.localEndpoint),
			transfer(id: "out"),
		]
		let model = await makeModel()

		model.showReceivedTransfer("out")
		model.showReceivedTransfer("in")
		await waitUntil { !self.fileSystem.revealedItems.isEmpty }

		XCTAssertEqual(fileSystem.revealedItems, [["/tmp/vnidrop-tests/Photos"]])
	}

	func testLoadsSnapshotAndKeepsTransfersOutOfTheDeviceList() async {
		gateway.savedDevices = [savedDevice()]
		gateway.deviceRelationships = [relationship(state: .saved)]
		gateway.targetedTransfers = [transfer()]
		let model = await makeModel()

		XCTAssertEqual(model.state.savedDevices.map(\.endpointId), [Self.peer])
		// A saved relationship is not "pending" and must not appear as one.
		XCTAssertTrue(model.state.pendingRelationships.isEmpty)
		// Transfers are reachable only per-device, never as a global list on screen.
		XCTAssertEqual(model.state.transfers(for: Self.peer).map(\.id), ["t1"])
	}

	func testDirectionSurvivesAnIdentityReset() async {
		// A row created before the reset names an endpoint this device no longer
		// has. Inferring direction from the sender made these read as incoming
		// from the device's own retired identity — a phantom peer in the list.
		let retiredLocal = "retired-local-endpoint"
		gateway.savedDevices = [savedDevice()]
		gateway.targetedTransfers = [
			transfer(id: "stale-out", sender: retiredLocal, receiver: Self.peer, role: .sender),
			transfer(id: "stale-in", sender: Self.peer, receiver: retiredLocal, role: .receiver),
		]
		let model = await makeModel()

		let byId = Dictionary(uniqueKeysWithValues: model.state.targetedTransfers.map { ($0.id, $0) })
		XCTAssertEqual(byId["stale-out"]?.direction, .outgoing)
		XCTAssertEqual(byId["stale-in"]?.direction, .incoming)
		// The peer must stay the other device, never this device's old identity.
		XCTAssertEqual(byId["stale-out"]?.peerEndpointId, Self.peer)
		XCTAssertEqual(byId["stale-in"]?.peerEndpointId, Self.peer)
	}

	func testResolvesDirectionFromTheRecordedRole() async {
		gateway.savedDevices = [savedDevice()]
		gateway.targetedTransfers = [
			transfer(id: "out", sender: Self.localEndpoint, receiver: Self.peer),
			transfer(id: "in", sender: Self.peer, receiver: Self.localEndpoint),
		]
		let model = await makeModel()

		let byId = Dictionary(uniqueKeysWithValues: model.state.targetedTransfers.map { ($0.id, $0) })
		XCTAssertEqual(byId["out"]?.direction, .outgoing)
		XCTAssertEqual(byId["in"]?.direction, .incoming)
		// Either way the peer is the *other* device.
		XCTAssertEqual(byId["out"]?.peerEndpointId, Self.peer)
		XCTAssertEqual(byId["in"]?.peerEndpointId, Self.peer)
	}

	func testHidesDeletedTransfers() async {
		gateway.targetedTransfers = [transfer(id: "kept"), transfer(id: "gone", state: .deleted)]
		let model = await makeModel()

		XCTAssertEqual(model.state.targetedTransfers.map(\.id), ["kept"])
	}

	func testPrefersLocalLabelOverRemoteDisplayName() async {
		gateway.savedDevices = [savedDevice(localLabel: "My Laptop", remoteDisplayName: "hostname")]
		gateway.targetedTransfers = [transfer()]
		let model = await makeModel()

		XCTAssertEqual(model.state.targetedTransfers.first?.peerDisplayName, "My Laptop")
	}

	func testBlankLocalLabelFallsBackToRemoteDisplayName() async {
		gateway.savedDevices = [savedDevice(localLabel: "   ", remoteDisplayName: "hostname")]
		gateway.targetedTransfers = [transfer()]
		let model = await makeModel()

		XCTAssertEqual(model.state.targetedTransfers.first?.peerDisplayName, "hostname")
	}

	func testFailedLoadIsReportedRatherThanRenderedPartially() async {
		gateway.savedDevicesResult = .failure(TestError.unimplemented)
		let model = await makeModel()

		XCTAssertTrue(model.state.loadFailed)
		XCTAssertTrue(model.state.savedDevices.isEmpty)
	}

	// MARK: - Pairing prompt

	func testIncomingRequestOutranksEligibility() async {
		gateway.deviceRelationships = [relationship(state: .pendingIncoming)]
		gateway.pairingEligibilities = [eligibility("other-peer")]
		let model = await makeModel()

		guard case .incomingRequest(let peerId, _) = model.state.pairingPrompt.prompt else {
			return XCTFail("expected an incoming request to take priority")
		}
		XCTAssertEqual(peerId, Self.peer)
	}

	func testDismissingEligibilityDoesNotConsumeItInTheCore() async {
		gateway.pairingEligibilities = [eligibility()]
		let model = await makeModel()
		XCTAssertNotNil(model.state.pairingPrompt.prompt)

		model.dismissPairingPrompt()

		XCTAssertNil(model.state.pairingPrompt.prompt)
		// Dismissal is local suppression, not a decline: the single-use capability
		// must survive so the device stays actionable from the list.
		XCTAssertTrue(gateway.declinedEligibilities.isEmpty)
		XCTAssertEqual(model.state.eligibilities.count, 1)
	}

	func testADeferredEligibilityStaysReachableFromHome() async {
		gateway.pairingEligibilities = [eligibility()]
		let model = await makeModel()

		model.dismissPairingPrompt()

		XCTAssertEqual(model.state.attentionItems.map(\.peerEndpointId), [Self.peer],
			"Not now must defer the question, not lose it until relaunch")
		XCTAssertEqual(model.state.attentionItems.first?.kind, .readyToRemember)
	}

	func testHomeAttentionListsIncomingRequestsButNotOutgoingOnes() async {
		gateway.deviceRelationships = [
			relationship(state: .pendingIncoming),
			relationship("outgoing-peer", state: .pendingOutgoing),
		]
		gateway.pairingEligibilities = [eligibility("other-peer")]
		let model = await makeModel()

		XCTAssertEqual(model.state.attentionItems.map(\.peerEndpointId), [Self.peer, "other-peer"])
		XCTAssertEqual(model.state.attentionItems.map(\.kind), [.incomingRequest, .readyToRemember])
	}

	func testDismissedEligibilityDoesNotReappearOnRefresh() async {
		gateway.pairingEligibilities = [eligibility()]
		let model = await makeModel()
		model.dismissPairingPrompt()

		gateway.emit(.pairingChanged)
		await waitUntil { !model.state.isLoading }

		XCTAssertNil(model.state.pairingPrompt.prompt)
	}

	/// Same re-presentation hazard as the targeted offer: the prompt must stop being
	/// presentable the moment it is answered, not when the core response lands.
	func testAnsweredPairingPromptLeavesImmediately() async {
		gateway.deviceRelationships = [relationship(state: .pendingIncoming)]
		let model = await makeModel()
		let prompt = try! XCTUnwrap(model.state.pairingPrompt.prompt)

		model.acceptPairingPrompt(prompt)

		XCTAssertNil(model.state.pairingPrompt.prompt)
	}

	func testFailedPairingResponseRestoresThePrompt() async {
		gateway.deviceRelationships = [relationship(state: .pendingIncoming)]
		gateway.respondToPairingResult = .failure(TestError.unimplemented)
		let model = await makeModel()

		model.acceptPairingPrompt(try! XCTUnwrap(model.state.pairingPrompt.prompt))
		await waitUntil { !model.state.pairingPrompt.busy && !model.state.isLoading }

		XCTAssertNotNil(model.state.pairingPrompt.prompt)
	}

	func testARememberThatTheCoreRefusesIsReportedNotTakenAsSuccess() async {
		gateway.pairingEligibilities = [eligibility()]
		gateway.requestPairingResult = .success(false)
		let model = await makeModel()

		model.rememberEligible(Self.peer)
		await waitUntil { model.state.busyPeerIds.isEmpty && !model.state.isLoading && self.messages.current != nil }

		XCTAssertEqual(messages.current?.text, .resource(L10n.Pairing.requestUnsuccessful))
		XCTAssertEqual(messages.current?.tone, .error)
	}

	func testAnAnswerToARequestNoLongerWaitingSaysSo() async {
		gateway.deviceRelationships = [relationship(state: .pendingIncoming)]
		gateway.respondToPairingResult = .success(false)
		let model = await makeModel()

		model.acceptPairingPrompt(try! XCTUnwrap(model.state.pairingPrompt.prompt))
		await waitUntil { !model.state.pairingPrompt.busy && self.messages.current != nil }

		XCTAssertEqual(messages.current?.text, .resource(L10n.Pairing.responseUnsuccessful))
	}

	func testPendingRequestCanBeRetriedWithoutAnotherConsentPrompt() async {
		gateway.deviceRelationships = [relationship(state: .pendingOutgoing), relationship("waiting", state: .pendingOutgoing)]
		gateway.pairingEligibilities = [eligibility(), eligibility(Self.peer, createdAt: 5)]
		let model = await makeModel()
		XCTAssertNil(model.state.pairingPrompt.prompt)
		XCTAssertEqual(model.state.attentionItems.map(\.id), [Self.peer])
		XCTAssertEqual(model.state.attentionItems.first?.kind, .retryOutgoing)
	}

	func testHomeListsOneDecisionPerPeerHoweverManySessionsItHas() async {
		gateway.pairingEligibilities = [
			eligibility(Self.peer, createdAt: 1),
			eligibility(Self.peer, remoteDisplayName: "Site laptop", createdAt: 5),
			eligibility("other-peer", createdAt: 3),
		]
		let model = await makeModel()

		XCTAssertEqual(model.state.attentionItems.map(\.id), [Self.peer, "other-peer"])
		XCTAssertEqual(model.state.attentionItems.first?.name, "Site laptop")
		XCTAssertEqual(Set(model.state.attentionItems.map(\.id)).count, model.state.attentionItems.count)
	}

	func testDecliningEligibilityConsumesItInTheCore() async {
		gateway.pairingEligibilities = [eligibility()]
		let model = await makeModel()

		model.declinePairingPrompt(try! XCTUnwrap(model.state.pairingPrompt.prompt))
		await waitUntil { !model.state.pairingPrompt.busy }

		XCTAssertEqual(gateway.declinedEligibilities, [Self.peer])
	}

	/// The peer's own request can replace "Let this device send to you?" while
	/// that question is on screen. Both ask to remember the same device, so
	/// Remember tapped on the old question accepts the new request. Before, the
	/// answer was dropped and the request stayed waiting.
	func testAnswerToAReplacedPromptAppliesToTheSameDevice() async {
		gateway.pairingEligibilities = [eligibility()]
		let model = await makeModel()
		let shown = try! XCTUnwrap(model.state.pairingPrompt.prompt)

		gateway.deviceRelationships = [relationship(state: .pendingIncoming)]
		gateway.emit(.pairingChanged)
		await waitUntil {
			if case .incomingRequest = model.state.pairingPrompt.prompt { return true }
			return false
		}
		model.acceptPairingPrompt(shown)
		await waitUntil { !self.gateway.pairingResponses.isEmpty }

		XCTAssertEqual(gateway.pairingResponses.map(\.peerEndpointId), [Self.peer])
		XCTAssertEqual(gateway.pairingResponses.first?.accepted, true)
		XCTAssertTrue(gateway.requestedPairings.isEmpty)
	}

	/// An answer given for one device never answers another device's prompt.
	func testAnswerForAnotherDeviceIsIgnored() async {
		gateway.deviceRelationships = [relationship(state: .pendingIncoming)]
		let model = await makeModel()
		model.acceptPairingPrompt(.incomingRequest(peerEndpointId: "someone-else", remoteDisplayName: nil))
		try? await Task.sleep(for: .milliseconds(200))

		XCTAssertTrue(gateway.pairingResponses.isEmpty)
		if case .incomingRequest = model.state.pairingPrompt.prompt {} else {
			XCTFail("the incoming request must still be waiting for an answer")
		}
	}

	// MARK: - Label editing

	func testLabelSaveTrimsAndClosesEditorOnSuccess() async {
		gateway.savedDevices = [savedDevice()]
		let model = await makeModel()
		model.openLabelEditor(Self.peer)
		model.setLabelDraft("  Studio Mac  ")

		model.saveLabel()
		await waitUntil { !model.state.isSavingLabel }

		XCTAssertEqual(gateway.setLabels.map(\.label), ["Studio Mac"])
		XCTAssertNil(model.state.labelingPeerId)
		XCTAssertEqual(model.state.labelDraft, "")
	}

	func testLabelFailurePreservesDraftAndEditor() async {
		gateway.savedDevices = [savedDevice()]
		gateway.setLabelResult = .failure(TestError.unimplemented)
		let model = await makeModel()
		model.openLabelEditor(Self.peer)
		model.setLabelDraft("Studio Mac")

		model.saveLabel()
		await waitUntil { !model.state.isSavingLabel }

		// The retry path depends on both surviving.
		XCTAssertEqual(model.state.labelingPeerId, Self.peer)
		XCTAssertEqual(model.state.labelDraft, "Studio Mac")
	}

	func testEditorCannotBeDismissedOrEditedWhileSaving() async {
		gateway.savedDevices = [savedDevice()]
		let model = await makeModel()
		model.openLabelEditor(Self.peer)
		model.setLabelDraft("Studio Mac")

		model.saveLabel()
		// Still in flight: conflicting actions must be refused, not queued.
		model.setLabelDraft("Something Else")
		model.dismissLabelEditor()
		XCTAssertEqual(model.state.labelDraft, "Studio Mac")
		XCTAssertEqual(model.state.labelingPeerId, Self.peer)

		await waitUntil { !model.state.isSavingLabel }
		XCTAssertEqual(gateway.setLabels.map(\.label), ["Studio Mac"])
	}

	func testClearingLabelSendsNil() async {
		gateway.savedDevices = [savedDevice(localLabel: "Old")]
		let model = await makeModel()
		model.openLabelEditor(Self.peer)

		model.clearLabel()
		await waitUntil { !model.state.isSavingLabel }

		XCTAssertEqual(gateway.setLabels.count, 1)
		XCTAssertNil(gateway.setLabels[0].label)
	}

	func testBlankDraftClearsTheLabel() async {
		gateway.savedDevices = [savedDevice(localLabel: "Old")]
		let model = await makeModel()
		model.openLabelEditor(Self.peer)
		model.setLabelDraft("   ")

		model.saveLabel()
		await waitUntil { !model.state.isSavingLabel }

		XCTAssertNil(gateway.setLabels[0].label)
	}

	// MARK: - Targeted offers

	func testApprovingOfferStartsTheReceivePull() async {
		gateway.offerResponseResult = .success(.approved(transferId: "t1"))
		let model = await makeModel()

		model.acceptTargetedOffer("t1")
		await waitUntil { self.gateway.offerResponses.count == 1 && !model.state.isLoading }

		XCTAssertEqual(gateway.offerResponses.map(\.accepted), [true])
		XCTAssertEqual(gateway.targetedReceives.map(\.transferId), ["t1"])
	}

	func testDecliningOfferDoesNotPull() async {
		gateway.offerResponseResult = .success(.declined)
		let model = await makeModel()

		model.declineTargetedOffer("t1")
		await waitUntil { self.gateway.offerResponses.count == 1 }

		XCTAssertEqual(gateway.offerResponses.map(\.accepted), [false])
		XCTAssertTrue(gateway.targetedReceives.isEmpty)
	}

	func testAlreadySettledOfferDoesNotStartASecondPull() async {
		// The idempotent replay path returns the existing result; re-pulling would
		// duplicate work against a transfer that is already resolved.
		gateway.offerResponseResult = .success(.alreadySettled(transferId: "t1"))
		let model = await makeModel()

		model.acceptTargetedOffer("t1")
		await waitUntil { self.gateway.offerResponses.count == 1 }

		XCTAssertTrue(gateway.targetedReceives.isEmpty)
	}

	/// The alert is bound to `current`, and answering it dismisses the alert before
	/// the core has settled the offer. A still-current offer re-presents the alert on
	/// the next update — the macOS "asked three times" bug.
	func testAnsweredOfferStopsBeingCurrentImmediately() async {
		gateway.pendingTargetedOffers = [pendingOffer()]
		gateway.offerResponseResult = .success(.declined)
		let model = await makeModel()
		XCTAssertNotNil(model.state.targetedOffers.current)

		model.declineTargetedOffer("t1")

		// Synchronously, in the same turn as the button press: no window exists in
		// which the offer is both answered and presentable.
		XCTAssertNil(model.state.targetedOffers.current)
	}

	/// A failed response leaves the offer unanswered, so it has to come back rather
	/// than stay hidden behind the optimistic clear.
	func testFailedOfferResponseRestoresThePrompt() async {
		gateway.pendingTargetedOffers = [pendingOffer()]
		gateway.offerResponseResult = .failure(TestError.unimplemented)
		let model = await makeModel()

		model.declineTargetedOffer("t1")
		await waitUntil { !model.state.targetedOffers.respondingIds.contains("t1") }

		XCTAssertNotNil(model.state.targetedOffers.current)
	}

	func testConcurrentResponsesToTheSameOfferAreIgnored() async {
		gateway.offerResponseResult = .success(.declined)
		let model = await makeModel()

		model.declineTargetedOffer("t1")
		model.declineTargetedOffer("t1")
		await waitUntil { !model.state.targetedOffers.respondingIds.contains("t1") }

		XCTAssertEqual(gateway.offerResponses.count, 1)
	}

	// MARK: - Transfer lifecycle

	func testARunningReceiveKeepsCancelUsableAndBlocksOnlyWhatConflicts() async {
		gateway.targetedTransfers = [transfer(sender: Self.peer, receiver: Self.localEndpoint, state: .approved)]
		var release: CheckedContinuation<Void, Never>?
		gateway.targetedReceiveGate = { await withCheckedContinuation { release = $0 } }
		let model = await makeModel()
		gateway.targetedTransfers = [
			transfer(sender: Self.peer, receiver: Self.localEndpoint, state: .transferring, verifiedBytes: 40),
		]

		model.receiveTargetedTransfer("t1")
		await waitUntil { release != nil }
		gateway.emit(.targetedTransferChanged)
		await waitUntil { model.state.targetedTransfers.first?.state == .transferring }
		let running = model.state.targetedTransfers[0]

		XCTAssertTrue(model.state.pullingTransferIds.contains("t1"))
		XCTAssertTrue(model.state.canUse(.cancel, on: running), "Cancel is what a running receive needs")
		XCTAssertEqual(running.progressFraction, 0.4)

		model.cancelTargetedTransfer("t1")
		await waitUntil { !model.state.busyTransferIds.contains("t1") }
		XCTAssertEqual(gateway.cancelledTargetedTransfers, ["t1"])

		gateway.targetedTransfers = [
			transfer(sender: Self.peer, receiver: Self.localEndpoint, state: .interrupted, verifiedBytes: 40),
		]
		gateway.emit(.targetedTransferChanged)
		await waitUntil { model.state.targetedTransfers.first?.state == .interrupted }
		let interrupted = model.state.targetedTransfers[0]
		XCTAssertFalse(model.state.canUse(.resume, on: interrupted), "no second pull while the first is open")
		XCTAssertEqual(interrupted.progressFraction, 0.4, "interrupted progress stays visible")

		release?.resume()
		await waitUntil { !model.state.pullingTransferIds.contains("t1") }
		XCTAssertTrue(model.state.canUse(.resume, on: model.state.targetedTransfers[0]))
	}

	func testAnOutgoingDirectTransferSaysSendingOnlyWhileTheProviderServesIt() async {
		gateway.targetedTransfers = [transfer(state: .approved, verifiedBytes: 0)]
		let model = await makeModel()
		let outgoing = model.state.targetedTransfers[0]
		XCTAssertEqual(outgoing.direction, .outgoing)
		XCTAssertNil(outgoing.progressFraction, "the sender never shows a fraction")
		XCTAssertEqual(model.statusLine(for: outgoing), outgoing.state.label)

		var state = gateway.state
		state.senderProgress = [
			SenderProgressModel(transfer: .targeted(id: "t1"), receiverKey: "k", requestId: 1, requestPayloadBytes: 1_500),
			SenderProgressModel(transfer: .invitation(id: 1), receiverKey: "k", requestId: 2, requestPayloadBytes: 7),
		]
		gateway.setState(state)
		await waitUntil { model.senderProgress.count == 2 }
		XCTAssertEqual(
			model.statusLine(for: outgoing),
			L10n.Format.separatedPair(first: String(localized: L10n.Progress.sending), second: formatBytes(1_500))
		)

		state.senderProgress = []
		gateway.setState(state)
		await waitUntil { model.senderProgress.isEmpty }
		XCTAssertEqual(model.statusLine(for: outgoing), outgoing.state.label, "a vanished sample is not completion")
	}

	func testResumeUsesTheResumePath() async {
		let model = await makeModel()

		model.resumeTargetedTransfer("t1")
		model.cancelTargetedTransfer("t1")
		await waitUntil { !model.state.pullingTransferIds.contains("t1") && !model.state.busyTransferIds.contains("t1") }
		XCTAssertEqual(gateway.cancelledTargetedTransfers, ["t1"])

		XCTAssertEqual(gateway.targetedResumes.map(\.id), ["t1"])
		XCTAssertTrue(gateway.targetedReceives.isEmpty)
	}

	func testCancelAndDeleteReachTheCore() async {
		let model = await makeModel()

		model.cancelTargetedTransfer("t1")
		await waitUntil { !model.state.busyTransferIds.contains("t1") }
		model.deleteTargetedTransfer("t2")
		await waitUntil { !model.state.busyTransferIds.contains("t2") }

		XCTAssertEqual(gateway.cancelledTargetedTransfers, ["t1"])
		XCTAssertEqual(gateway.deletedTargetedTransfers, ["t2"])
	}

	func testBusyTransferIgnoresRepeatedCommands() async {
		let model = await makeModel()

		model.cancelTargetedTransfer("t1")
		model.cancelTargetedTransfer("t1")
		await waitUntil { !model.state.busyTransferIds.contains("t1") }

		XCTAssertEqual(gateway.cancelledTargetedTransfers, ["t1"])
	}

	// MARK: - Destructive actions

	func testForgetAndBlockReachTheCoreAndRefresh() async {
		gateway.savedDevices = [savedDevice()]
		let model = await makeModel()

		model.forget(Self.peer)
		await waitUntil { !model.state.busyPeerIds.contains(Self.peer) }
		model.block(Self.peer)
		await waitUntil { !model.state.busyPeerIds.contains(Self.peer) }

		XCTAssertEqual(gateway.forgottenDevices, [Self.peer])
		XCTAssertEqual(gateway.blockedCalls, [Self.peer])
	}

	func testBusyPeerIgnoresRepeatedCommands() async {
		gateway.savedDevices = [savedDevice()]
		let model = await makeModel()

		model.forget(Self.peer)
		model.forget(Self.peer)
		await waitUntil { !model.state.busyPeerIds.contains(Self.peer) }

		XCTAssertEqual(gateway.forgottenDevices, [Self.peer])
	}

	// MARK: - Transfer actions

	func testOnlyTheReceivingSideIsOfferedReceiveAndResume() async {
		gateway.savedDevices = [savedDevice()]
		gateway.targetedTransfers = [
			transfer(id: "in-approved", sender: Self.peer, receiver: Self.localEndpoint, state: .approved),
			transfer(id: "out-approved", sender: Self.localEndpoint, receiver: Self.peer, state: .approved),
			transfer(id: "in-interrupted", sender: Self.peer, receiver: Self.localEndpoint, state: .interrupted),
			transfer(id: "out-interrupted", sender: Self.localEndpoint, receiver: Self.peer, state: .interrupted),
		]
		let model = await makeModel()
		let byId = Dictionary(uniqueKeysWithValues: model.state.targetedTransfers.map { ($0.id, $0) })

		XCTAssertEqual(byId["in-approved"]?.availableActions.contains(.receive), true)
		XCTAssertEqual(byId["in-interrupted"]?.availableActions.contains(.resume), true)
		// The sender has nothing to pull: it is the one holding the files. Offering
		// "Receive" there asked it to download its own outgoing transfer.
		XCTAssertEqual(byId["out-approved"]?.availableActions.contains(.receive), false)
		XCTAssertEqual(byId["out-interrupted"]?.availableActions.contains(.resume), false)
	}

	// MARK: - Targeted send

	private func picked(_ name: String, isDirectory: Bool = false) -> PickedShareFile {
		PickedShareFile(
			value: "/tmp/\(name)", displayName: name, sizeBytes: 10,
			isTemporaryCopy: true, isDirectory: isDirectory
		)
	}

	func testSendRequiresDestinationSourcesAndName() async {
		gateway.savedDevices = [savedDevice()]
		let model = await makeModel()
		XCTAssertFalse(model.state.canCreateTargetedTransfer)

		model.beginSend(to: Self.peer)
		XCTAssertFalse(model.state.canCreateTargetedTransfer, "no sources yet")

		model.onSendFilesPicked([picked("a.txt")])
		XCTAssertTrue(model.state.canCreateTargetedTransfer)

		model.setSendTransferName("   ")
		XCTAssertFalse(model.state.canCreateTargetedTransfer, "a blank name is not a name")
	}

	func testSeveralFilesAreNamedLikeAnInvitation() async {
		gateway.savedDevices = [savedDevice()]
		let model = await makeModel()
		model.beginSend(to: Self.peer)

		model.onSendFilesPicked([picked("a.txt"), picked("b.txt")])

		XCTAssertEqual(model.state.sendTransferName, L10n.Transfer.fileCount(count: 2))
	}

	func testAddingFilesKeepsTheSelectionAndAnEditedName() async {
		gateway.savedDevices = [savedDevice()]
		let model = await makeModel()
		model.beginSend(to: Self.peer)

		model.addSendFiles([picked("a.txt")])
		model.addSendFiles([picked("b.txt"), picked("a.txt")])
		XCTAssertEqual(model.state.sendFiles.map(\.displayName), ["a.txt", "b.txt"])
		XCTAssertEqual(model.state.sendTransferName, L10n.Transfer.fileCount(count: 2))

		model.setSendTransferName("Site visit")
		model.addSendFiles([picked("c.txt")])
		XCTAssertEqual(model.state.sendFiles.count, 3)
		XCTAssertEqual(model.state.sendTransferName, "Site visit")
	}

	func testSendCreatesTargetedTransferAndClosesComposition() async {
		gateway.savedDevices = [savedDevice()]
		gateway.createTargetedTransferResult = .success(transfer())
		let model = await makeModel()
		model.beginSend(to: Self.peer)
		model.onSendFilesPicked([picked("a.txt")])

		model.createTargetedTransfer()
		await waitUntil { !model.state.isCreatingSend }

		XCTAssertEqual(gateway.createdTargetedTransfers.map(\.receiverEndpointId), [Self.peer])
		XCTAssertEqual(gateway.createdTargetedTransfers.first?.transferName, "a.txt")
		XCTAssertNil(model.state.sendTargetPeerId)
		XCTAssertTrue(model.state.sendFiles.isEmpty)
		// The core owns the bytes once the transfer exists; the picker copy goes.
		XCTAssertEqual(fileSystem.discardedFiles, ["/tmp/a.txt"])
	}

	/// Holds import/registration open so stop can be exercised concurrently.
	private func stalledSend(_ model: SavedDevicesModel) async {
		gateway.holdsTargetedCreate = true
		model.beginSend(to: Self.peer)
		model.onSendFilesPicked([picked("a.txt")])
		model.createTargetedTransfer()
		await waitUntil { self.gateway.isHoldingTargetedCreate }
		XCTAssertTrue(model.state.isCreatingSend)
	}

	func testSkippedPicksAreReportedAndNoneIsQuiet() async {
		let model = await makeModel()
		model.onPicksSkipped(0)
		XCTAssertNil(messages.current)

		model.onPicksSkipped(2)
		XCTAssertEqual(messages.current?.tone, .warning)
		XCTAssertEqual(messages.current?.text, .dynamic(L10n.Picker.itemsSkipped(count: 2)))
	}

	func testCloseDuringPreparationAbandonsItLikeEveryCloseControl() async {
		gateway.savedDevices = [savedDevice()]
		gateway.createTargetedTransferResult = .success(transfer(id: "t-closed"))
		let model = await makeModel()
		await stalledSend(model)

		// The iPhone Cancel button and swipe-down both call closeSend; before the
		// fix the phone's Cancel called a close that ignored a send in progress.
		model.closeSend()

		await waitUntil { self.gateway.stoppedTargetedPreparations == 1 }
		XCTAssertFalse(model.state.isCreatingSend)
		XCTAssertNil(model.state.sendTargetPeerId)
		gateway.releaseTargetedCreate()
	}

	func testAbandonStopsPreparationWhileSendIsStillRunning() async {
		gateway.savedDevices = [savedDevice()]
		gateway.createTargetedTransferResult = .success(transfer(id: "t-inflight"))
		let model = await makeModel()
		await stalledSend(model)

		model.closeSend()

		await waitUntil { self.gateway.stoppedTargetedPreparations == 1 }
		XCTAssertFalse(model.state.isCreatingSend)
		XCTAssertNil(model.state.sendTargetPeerId)
		XCTAssertTrue(gateway.cancelledTargetedTransfers.isEmpty)
		XCTAssertTrue(gateway.deletedTargetedTransfers.isEmpty)

		gateway.releaseTargetedCreate()
		await waitUntil { !self.fileSystem.discardedFiles.isEmpty }
		XCTAssertEqual(fileSystem.discardedFiles, ["/tmp/a.txt"])
		XCTAssertGreaterThanOrEqual(gateway.closedTargetedPreparations, 1)
	}

	func testAbandonedPreparationFailureDoesNotRestoreTheComposer() async {
		gateway.savedDevices = [savedDevice()]
		gateway.createTargetedTransferResult = .failure(TestError.unimplemented)
		let model = await makeModel()
		await stalledSend(model)
		model.closeSend()
		gateway.releaseTargetedCreate()
		await waitUntil { !self.fileSystem.discardedFiles.isEmpty }
		XCTAssertTrue(model.state.sendFiles.isEmpty)
		XCTAssertNil(model.state.sendTargetPeerId)
	}

	func testCancelledResultDoesNotDisturbANewerSend() async {
		gateway.savedDevices = [savedDevice()]
		gateway.createTargetedTransferResult = .success(transfer(id: "t-inflight"))
		let model = await makeModel()
		await stalledSend(model)
		model.closeSend()

		// The user starts composing again while the first call is still pending.
		model.beginSend(to: Self.peer)
		model.onSendFilesPicked([picked("b.txt")])
		gateway.releaseTargetedCreate()
		await waitUntil { !self.fileSystem.discardedFiles.isEmpty }

		XCTAssertEqual(model.state.sendTargetPeerId, Self.peer)
		XCTAssertEqual(model.state.sendFiles.map(\.value), ["/tmp/b.txt"])
		XCTAssertFalse(model.state.isCreatingSend)
	}

	func testSendFailureKeepsCompositionForRetry() async {
		gateway.savedDevices = [savedDevice()]
		gateway.createTargetedTransferResult = .failure(TestError.unimplemented)
		let model = await makeModel()
		model.beginSend(to: Self.peer)
		model.onSendFilesPicked([picked("a.txt")])
		model.setSendTransferName("Report")

		model.createTargetedTransfer()
		await waitUntil { !model.state.isCreatingSend }

		// Retrying must not require re-picking the sources.
		XCTAssertEqual(model.state.sendTargetPeerId, Self.peer)
		XCTAssertEqual(model.state.sendFiles.map(\.value), ["/tmp/a.txt"])
		XCTAssertEqual(model.state.sendTransferName, "Report")
		XCTAssertTrue(fileSystem.discardedFiles.isEmpty, "sources must survive a failed create")
	}

	func testRemovingASourceRederivesOnlyAGeneratedName() async {
		let model = await makeModel()
		model.beginSend(to: Self.peer)
		model.onSendFilesPicked([picked("a.txt"), picked("b.txt")])
		model.setSendTransferName("My Name")

		model.removeSendFile("/tmp/b.txt")

		XCTAssertEqual(model.state.sendTransferName, "My Name")
		XCTAssertEqual(model.state.sendFiles.map(\.value), ["/tmp/a.txt"])
	}

	func testReplacingSelectionDiscardsThePreviousPickerCopies() async {
		let model = await makeModel()
		model.beginSend(to: Self.peer)
		model.onSendFilesPicked([picked("a.txt")])

		model.onSendFilesPicked([picked("b.txt")])
		await waitUntil { !self.fileSystem.discardedFiles.isEmpty }

		XCTAssertEqual(fileSystem.discardedFiles, ["/tmp/a.txt"])
		XCTAssertEqual(model.state.sendFiles.map(\.value), ["/tmp/b.txt"])
	}

	func testCancellingSendDiscardsSources() async {
		let model = await makeModel()
		model.beginSend(to: Self.peer)
		model.onSendFilesPicked([picked("a.txt")])

		model.closeSend()
		await waitUntil { !self.fileSystem.discardedFiles.isEmpty }

		XCTAssertNil(model.state.sendTargetPeerId)
		XCTAssertEqual(fileSystem.discardedFiles, ["/tmp/a.txt"])
	}

	func testFolderSourcesAreSupported() async {
		gateway.savedDevices = [savedDevice()]
		gateway.createTargetedTransferResult = .success(transfer())
		let model = await makeModel()
		model.beginSend(to: Self.peer)
		model.onSendFilesPicked([picked("Photos", isDirectory: true)])

		model.createTargetedTransfer()
		await waitUntil { !model.state.isCreatingSend }

		XCTAssertEqual(fileSystem.targetedSends.first?.files.first?.isDirectory, true)
	}

	// MARK: - Prompts

	func testRememberPromptNamesTheDeviceItWouldRemember() {
		let named = PairingPrompt.eligibility(peerEndpointId: Self.peer, remoteDisplayName: "Site laptop")
		XCTAssertEqual(named.message, "Site laptop\n" + String(localized: L10n.Pairing.allowBody))
		let unnamed = PairingPrompt.eligibility(peerEndpointId: Self.peer, remoteDisplayName: nil)
		XCTAssertTrue(unnamed.message.hasPrefix(String(localized: L10n.Saved.devicesUnnamed) + "\n"))
	}

	// MARK: - Signals

	func testPairingSignalTriggersRefresh() async {
		let model = await makeModel()
		gateway.savedDevices = [savedDevice()]

		gateway.emit(.pairingChanged)
		await waitUntil { model.state.savedDevices.count == 1 }

		XCTAssertEqual(model.state.savedDevices.map(\.endpointId), [Self.peer])
	}

	func testInvitationSignalsDoNotTriggerRefresh() async {
		let model = await makeModel()
		gateway.savedDevices = [savedDevice()]

		gateway.emit(.transfersChanged(transferId: 1))
		gateway.emit(.approvalChanged(transferId: 1))
		try? await Task.sleep(nanoseconds: 100_000_000)

		// The saved-device domain is unaffected by invitation-share activity.
		XCTAssertTrue(model.state.savedDevices.isEmpty)
	}
}
