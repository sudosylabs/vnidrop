#if os(iOS)
import SwiftUI
import XCTest
@testable import VniDrop

final class PhoneRowArtworkTests: XCTestCase {
	func testArtworkFollowsTextUpToTwiceItsRegularSize() {
		XCTAssertEqual(PhoneRowArtwork.capped(30, regular: 30), 30, "the regular size is unchanged")
		XCTAssertEqual(PhoneRowArtwork.capped(42, regular: 30), 42, "larger text sizes grow the thumbnail")
		XCTAssertEqual(PhoneRowArtwork.capped(93, regular: 30), 60, "accessibility sizes stop at twice the regular size")
		XCTAssertEqual(PhoneRowArtwork.capped(17, regular: 20), 17, "smaller text sizes shrink the arrow")
	}
}
#endif
