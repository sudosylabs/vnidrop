import XCTest
@testable import VniDrop

/// The wording a transfer row shows for its state.
@MainActor
final class TransferPresenterTests: XCTestCase {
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
}
