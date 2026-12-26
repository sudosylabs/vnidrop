import XCTest
@testable import VniDrop

@MainActor
final class ReceivedPreviewLoaderTests: XCTestCase {
	private func makeLoader(
		_ core: FakeCoreGateway, previews: FilePreviewRepository, thumbnails: FakeThumbnailMaker
	) -> ReceivedPreviewLoader {
		ReceivedPreviewLoader(
			repository: core,
			fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(),
			previews: previews,
			thumbnailMaker: thumbnails
		)
	}

	private func previewStore() -> FilePreviewRepository {
		FilePreviewRepository(appDataDir: NSTemporaryDirectory() + "received-previews-" + UUID().uuidString)
	}

	func testFinishedReceiveGetsAPreviewFromItsSavedFiles() async {
		let core = FakeCoreGateway()
		core.artifacts = [
			ReceivedArtifactModel(transferLocalId: "local-7", locator: "/r/readme.txt", logicalSize: 10),
			ReceivedArtifactModel(transferLocalId: "local-7", locator: "/r/photo.heic", logicalSize: 10),
			ReceivedArtifactModel(transferLocalId: "local-8", locator: "/r/other.png", logicalSize: 10),
		]
		let thumbnails = FakeThumbnailMaker(drawable: ["/r/photo.heic", "/r/other.png"])
		let previews = previewStore()
		let loader = makeLoader(core, previews: previews, thumbnails: thumbnails)
		core.setState(CoreState(isInitialized: true, transfers: [
			Fixtures.transfer(id: 7, direction: .receive, status: .done),
			Fixtures.transfer(id: 8, direction: .receive, status: .receiving),
			Fixtures.transfer(id: 9, direction: .send, status: .sharing),
		]))
		await waitUntil { previews.previews[7] != nil }
		withExtendedLifetime(loader) {}
		XCTAssertEqual(previews.previews, [7: FakeThumbnailMaker.jpeg])
		XCTAssertEqual(thumbnails.requested, ["/r/readme.txt", "/r/photo.heic"])
	}

	func testEachReceiveIsReadOnce() async {
		let core = FakeCoreGateway()
		core.artifacts = [ReceivedArtifactModel(transferLocalId: "local-7", locator: "/r/data.bin", logicalSize: 1)]
		let thumbnails = FakeThumbnailMaker(drawable: [])
		let loader = makeLoader(core, previews: previewStore(), thumbnails: thumbnails)
		let done = CoreState(isInitialized: true, transfers: [Fixtures.transfer(id: 7, direction: .receive, status: .done)])
		core.setState(done)
		await waitUntil { thumbnails.requested.count == 1 }
		core.setState(done)
		try? await Task.sleep(nanoseconds: 50_000_000)
		withExtendedLifetime(loader) {}
		XCTAssertEqual(thumbnails.requested, ["/r/data.bin"])
		XCTAssertEqual(core.artifactQueries, 1)
	}
}
