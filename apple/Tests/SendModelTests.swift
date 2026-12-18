import XCTest
@testable import VniDrop

/// Ports the send-side state-machine assertions from `feature/ViewModelsTest.kt`.
@MainActor
final class SendModelTests: XCTestCase {

	private func makeModel(
		_ core: FakeCoreGateway,
		thumbnails: ThumbnailMaking = FakeThumbnailMaker(drawable: []),
		messages: UiMessageController = UiMessageController()
	) -> SendModel {
		SendModel(
			repository: core,
			fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(),
			filePreviewRepository: FilePreviewRepository(appDataDir: NSTemporaryDirectory() + UUID().uuidString),
			messages: messages,
			thumbnailMaker: thumbnails
		)
	}

	func testPickedFilesGetTheirPreview() async {
		let thumbnails = FakeThumbnailMaker(drawable: ["/tmp/photo.jpg"])
		let model = makeModel(FakeCoreGateway(), thumbnails: thumbnails)
		model.onFilesPicked([
			PickedShareFile(value: "/tmp/photo.jpg", displayName: "photo.jpg"),
			PickedShareFile(value: "/tmp/notes.bin", displayName: "notes.bin"),
		])
		model.addPickedFiles([PickedShareFile(value: "/tmp/album", displayName: "album", isDirectory: true)])
		await waitUntil { thumbnails.requested.count == 2 }
		await waitUntil { model.state.selectedFiles.first?.thumbnailData != nil }
		XCTAssertEqual(model.state.selectedFiles.map(\.thumbnailData), [FakeThumbnailMaker.jpeg, nil, nil])
		XCTAssertEqual(Set(thumbnails.requested), ["/tmp/photo.jpg", "/tmp/notes.bin"], "folders are not drawn")
	}

	func testStartNewTransferRequestsPickerOfThatKind() {
		let model = makeModel(FakeCoreGateway())
		model.startNewTransfer(.folder)
		XCTAssertEqual(model.pendingNewTransferPick, .folder)
		XCTAssertFalse(model.state.isComposerOpen)
	}

	func testPickedFilesOpenTheReviewSheet() {
		let model = makeModel(FakeCoreGateway())
		model.startNewTransfer(.files)
		XCTAssertTrue(model.canAcceptNewTransferFiles)
		model.onFilesPicked([PickedShareFile(value: "/tmp/a.txt", displayName: "a.txt")])
		XCTAssertTrue(model.state.isComposerOpen)
		XCTAssertEqual(model.state.transferName, "a.txt")
		XCTAssertFalse(model.canAcceptNewTransferFiles)
	}

	func testOpenComposerStartsEmptyAndNamesTheFirstPick() {
		let model = makeModel(FakeCoreGateway())
		model.openComposer()
		XCTAssertTrue(model.state.isComposerOpen)
		XCTAssertEqual(model.state.selectedFiles, [])
		XCTAssertNil(model.pendingNewTransferPick, "the sheet asks first; no panel opens by itself")

		model.addPickedFiles([PickedShareFile(value: "/tmp/a.txt", displayName: "a.txt")])
		XCTAssertEqual(model.state.transferName, "a.txt")
	}

	func testOpenComposerKeepsAnOpenReview() {
		let model = makeModel(FakeCoreGateway())
		model.onFilesPicked([PickedShareFile(value: "/tmp/a.txt", displayName: "a.txt")])
		model.openComposer()
		XCTAssertEqual(model.state.selectedFiles.map(\.value), ["/tmp/a.txt"])
	}

	func testStartNewTransferIsIgnoredWhileReviewing() {
		let model = makeModel(FakeCoreGateway())
		model.onFilesPicked([PickedShareFile(value: "/tmp/a.txt", displayName: "a.txt")])
		model.startNewTransfer(.files)
		XCTAssertNil(model.pendingNewTransferPick)
		XCTAssertEqual(model.state.selectedFiles.map(\.value), ["/tmp/a.txt"])
	}

	func testAddingFilesKeepsTheEarlierOnesAndRenamesAnUneditedName() {
		let model = makeModel(FakeCoreGateway())
		model.onFilesPicked([PickedShareFile(value: "/tmp/a.txt", displayName: "a.txt")])
		model.addPickedFiles([
			PickedShareFile(value: "/tmp/a.txt", displayName: "a.txt"),
			PickedShareFile(value: "/tmp/b.txt", displayName: "b.txt"),
		])
		XCTAssertEqual(model.state.selectedFiles.map(\.value), ["/tmp/a.txt", "/tmp/b.txt"])
		XCTAssertEqual(model.state.transferName, L10n.Transfer.fileCount(count: 2))

		model.setTransferName("Trip")
		model.addPickedFiles([PickedShareFile(value: "/tmp/c.txt", displayName: "c.txt")])
		XCTAssertEqual(model.state.selectedFiles.count, 3)
		XCTAssertEqual(model.state.transferName, "Trip")
	}

	func testDismissShareSheetsReportsOnlyAnOpenInvitation() {
		let model = makeModel(FakeCoreGateway())
		model.openTransfer(3)
		XCTAssertFalse(model.dismissShareSheets(), "no sheet is open, so nothing to wait for")
		model.openShareTarget(3)
		XCTAssertTrue(model.dismissShareSheets())
		XCTAssertNil(model.state.shareTargetId)
	}

	func testOpenAndCloseTransferDetails() {
		let model = makeModel(FakeCoreGateway())
		model.openTransfer(3)
		XCTAssertEqual(model.state.selectedTransferId, 3)
		model.closeTransferDetails()
		XCTAssertNil(model.state.selectedTransferId)
	}

	func testCreatedShareIsSelectedWithoutAToast() async {
		let core = FakeCoreGateway()
		_ = await core.initialize(appDataDir: "", networkConfiguration: Fixtures.preferences().preferences.relayConfiguration)
		core.shareResult = .success(Share(
			transferId: 5, ticket: "ticket", transferName: "a.txt", contentHash: "hash", fileCount: 1, totalSize: 3
		))
		let messages = UiMessageController()
		let model = makeModel(core, messages: messages)
		await waitUntil { model.coreState.isInitialized }
		model.onFilesPicked([PickedShareFile(value: "/tmp/a.txt", displayName: "a.txt")])

		model.createShare()
		await waitUntil { model.state.selectedTransferId == 5 }

		XCTAssertNil(messages.current)
		// Regression: a new share used to mark an invitation sheet as open that no
		// screen presents, so the next approval waited forever for it to close.
		XCTAssertFalse(model.dismissShareSheets())
	}

	func testDeleteTransferConfirmationFlow() async {
		let core = FakeCoreGateway()
		let model = makeModel(core)
		model.openTransfer(3)

		model.requestDeleteTransfer()
		XCTAssertTrue(model.state.isDeleteConfirmationOpen)

		model.confirmDeleteTransfer()
		// Must close immediately (not after the async delete) so the alert can't
		// re-present on macOS.
		XCTAssertFalse(model.state.isDeleteConfirmationOpen)
		await waitUntil { core.deletedTransfers.contains(3) }
		XCTAssertEqual(core.deletedTransfers, [3])
		XCTAssertNil(model.state.selectedTransferId)
		XCTAssertFalse(model.state.isDeleteConfirmationOpen)
	}

	func testStopSharingCancelsTheTransfer() async {
		let core = FakeCoreGateway()
		let model = makeModel(core)
		model.stopSharing(transferId: 4)
		await waitUntil { core.cancelledTransfers.contains(4) }
		XCTAssertEqual(core.cancelledTransfers, [4])
	}

	func testChangingAccessDuringAShareReachesTheCore() async {
		let core = FakeCoreGateway()
		let model = makeModel(core)
		model.changeAccessPolicy(transferId: 4, to: .anyoneWithTransfer)
		await waitUntil { !core.accessChanges.isEmpty }
		XCTAssertEqual(core.accessChanges.map(\.transferId), [4])
		XCTAssertEqual(core.accessChanges.map(\.policy), [.anyoneWithTransfer])
	}

	func testCancelReceiverRefusesTheRequest() async {
		let core = FakeCoreGateway()
		let model = makeModel(core)
		model.openTransfer(1)
		model.cancelReceiver(requestId: "req-1")
		await waitUntil { core.responses.contains { $0.id == "req-1" } }
		let response = core.responses.first { $0.id == "req-1" }
		XCTAssertEqual(response?.accepted, false)
	}

	func testOnlyActiveShareExposesStoredInvitationTicket() {
		XCTAssertEqual(
			Fixtures.transfer(id: 1, direction: .send, status: .sharing).invitationPresentation,
			.ready("ticket")
		)
		XCTAssertEqual(
			Fixtures.transfer(id: 2, direction: .send, status: .importing).invitationPresentation,
			.preparing
		)
		for status in [TransferStatus.stopped, .failed, .cancelled, .done] {
			XCTAssertEqual(
				Fixtures.transfer(id: 3, direction: .send, status: status).invitationPresentation,
				.unavailable
			)
		}
	}

	func testApprovalAloneIsNotSendingAndAVanishedSampleIsNotDelivery() async {
		let core = FakeCoreGateway()
		let model = makeModel(core)
		let share = Fixtures.transfer(id: 7, direction: .send, status: .sharing)
		let approved = ReceiverRequestModel(
			id: "r1", transferId: 7, remoteEndpointId: "peer", transferName: "Market day",
			receiverName: "Site laptop", receiverDeviceName: nil, appVersion: "1", status: .accepted,
			reason: nil, requestedAt: 1, respondedAt: 2, completedAt: nil, progressKey: "key-a"
		)
		let sample = SenderProgressModel(transfer: .invitation(id: 7), receiverKey: "key-a", requestId: 1, requestPayloadBytes: 2_000)
		let elsewhere = SenderProgressModel(transfer: .targeted(id: "7"), receiverKey: "key-a", requestId: 2, requestPayloadBytes: 9)

		var state = CoreState()
		state.senderProgress = [elsewhere]
		core.setState(state)
		await waitUntil { model.coreState.senderProgress == [elsewhere] }
		XCTAssertNil(model.receiverProgress(for: approved, of: share), "approved, nothing moving yet")
		XCTAssertTrue(model.downloadingReceivers(of: share, among: [approved]).isEmpty)

		state.senderProgress = [sample, elsewhere]
		core.setState(state)
		await waitUntil { model.coreState.senderProgress.count == 2 }
		let sending = model.receiverProgress(for: approved, of: share)
		XCTAssertEqual(sending?.labelKey, L10n.Progress.sending)
		XCTAssertEqual(sending?.detail, formatBytes(2_000))
		XCTAssertNil(sending?.progress, "a request's bytes are never a fraction of the transfer")
		XCTAssertEqual(model.downloadingReceivers(of: share, among: [approved]).count, 1)

		state.senderProgress = []
		core.setState(state)
		await waitUntil { model.coreState.senderProgress.isEmpty }
		XCTAssertNil(model.receiverProgress(for: approved, of: share))
		XCTAssertEqual(approved.status, .accepted, "only the durable status can say the files arrived")
	}

	func testOversizedInvitationReportsQRCodeUnavailable() {
		XCTAssertNil(QRCode.generate(from: String(repeating: "x", count: 10_000)))
	}
}

final class SenderProgressTests: XCTestCase {
	func testFinishedShareIsDeliveredNotAFullBar() {
		XCTAssertEqual(SenderProgressDisplay(live: nil, deliveredCount: 1), .delivered)
	}

	func testLiveDownloadShowsItsFraction() {
		XCTAssertEqual(SenderProgressDisplay(live: 0.4, deliveredCount: 1), .live(0.4))
	}

	func testNothingSentYetIsIdle() {
		XCTAssertEqual(SenderProgressDisplay(live: nil, deliveredCount: 0), .idle)
	}
}

final class TransferArtworkTests: XCTestCase {
	func testAGroupCoverSitsWholeOnTheTile() {
		XCTAssertFalse(TransferArtwork.fillsTile(.folder))
		XCTAssertFalse(TransferArtwork.fillsTile(.document))
	}

	func testAPhotoFillsTheTile() {
		XCTAssertTrue(TransferArtwork.fillsTile(.image))
		XCTAssertTrue(TransferArtwork.fillsTile(.movie))
	}
}
