#if os(iOS)
import SwiftUI
import XCTest
@testable import VniDrop

final class PhoneRowTextTests: XCTestCase {
	func testRowsStayOneLineAtOrdinarySizesAndWrapAtAccessibilitySizes() {
		XCTAssertEqual(PhoneRowText.lineLimit(for: .large), 1)
		XCTAssertEqual(PhoneRowText.lineLimit(for: .xxxLarge), 1)
		XCTAssertGreaterThan(PhoneRowText.lineLimit(for: .accessibility1), 1, "the receiving device's name must not be cut")
		XCTAssertGreaterThan(PhoneRowText.lineLimit(for: .accessibility5), 1)
	}
}
#endif
