#if os(iOS)
import XCTest
@testable import VniDrop

final class ReadableListWidthTests: XCTestCase {
	func testPhonesKeepTheSystemListMarginsAndWideScreensCentreAReadableColumn() {
		XCTAssertNil(ReadableListWidth.horizontalMargin(forWidth: 402), "an iPhone keeps native margins")
		XCTAssertNil(ReadableListWidth.horizontalMargin(forWidth: ReadableListWidth.maximum))
		XCTAssertEqual(ReadableListWidth.horizontalMargin(forWidth: 1032), 156, "a 13-inch iPad centres 720 pt")
	}
}
#endif
