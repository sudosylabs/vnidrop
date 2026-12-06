import XCTest
@testable import VniDrop

/// The Transfers screen lists running transfers under Now and finished ones under
/// Earlier, in both directions, keeping the core's order within each section.
@MainActor
final class TransferSectionsTests: XCTestCase {
	func testRunningTransfersOfBothDirectionsAreNowAndTheRestEarlier() {
		let sharing = Fixtures.transfer(id: 1, direction: .send, status: .sharing)
		let done = Fixtures.transfer(id: 2, direction: .receive, status: .done)
		let receiving = Fixtures.transfer(id: 3, direction: .receive, status: .receiving)
		let failed = Fixtures.transfer(id: 4, direction: .send, status: .failed)
		let importing = Fixtures.transfer(id: 5, direction: .send, status: .importing)
		let stopped = Fixtures.transfer(id: 6, direction: .send, status: .stopped)
		let cancelled = Fixtures.transfer(id: 7, direction: .receive, status: .cancelled)

		let sections = TransferSections([sharing, done, receiving, failed, importing, stopped, cancelled])

		XCTAssertEqual(sections.now, [sharing, receiving, importing])
		XCTAssertEqual(sections.earlier, [done, failed, stopped, cancelled])
		XCTAssertFalse(sections.isEmpty)
	}

	func testFinishedReceiveFromAnUnknownSenderReadsReceived() {
		let receiveModel = ReceiveModel(
			repository: FakeCoreGateway(),
			fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(),
			messages: UiMessageController()
		)
		let sendModel = SendModel(
			repository: FakeCoreGateway(),
			fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(),
			filePreviewRepository: FilePreviewRepository(appDataDir: NSTemporaryDirectory() + UUID().uuidString),
			messages: UiMessageController(),
			thumbnailMaker: FakeThumbnailMaker(drawable: [])
		)
		let done = Fixtures.transfer(id: 2, direction: .receive, status: .done)

		let presentation = TransferPresenter.present(
			done, sendModel: sendModel, receiveModel: receiveModel, savedDevices: []
		)

		XCTAssertEqual(presentation.status, String(localized: L10n.Status.received))
	}

	func testNoTransfersIsEmpty() {
		XCTAssertTrue(TransferSections([]).isEmpty)
	}
}
