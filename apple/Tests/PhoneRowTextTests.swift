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

	func testDeviceTransferControlsMoveUnderTheNameAtAccessibilitySizes() {
		XCTAssertFalse(PhoneDirectTransferRow.stacksControls(for: .large))
		XCTAssertFalse(PhoneDirectTransferRow.stacksControls(for: .xxxLarge))
		XCTAssertTrue(PhoneDirectTransferRow.stacksControls(for: .accessibility1), "a bar and Cancel beside the name break its words")
		XCTAssertTrue(PhoneDirectTransferRow.stacksControls(for: .accessibility5))
	}
}
#endif
