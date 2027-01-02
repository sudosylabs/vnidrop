import XCTest
@testable import VniDrop

final class TransferFileNameTests: XCTestCase {
	private func files(_ names: String...) -> [TransferFileModel] {
		names.map { TransferFileModel(name: $0, size: 1) }
	}

	func testAFolderSharedByEveryFileIsDropped() {
		XCTAssertEqual(
			files("Thesis/fig-01.png", "Thesis/raw/data.csv").withoutSharedFolder,
			files("fig-01.png", "raw/data.csv")
		)
	}

	func testNamesWithoutACommonFolderAreKept() {
		XCTAssertEqual(files("a.txt", "Photos/b.jpg").withoutSharedFolder, files("a.txt", "Photos/b.jpg"))
		XCTAssertEqual(files("Photos/a.jpg", "Photoshop/b.psd").withoutSharedFolder, files("Photos/a.jpg", "Photoshop/b.psd"))
	}
}
