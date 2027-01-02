import XCTest
@testable import VniDrop

final class SendingCountTests: XCTestCase {
	/// "Sending to 1" left people asking one what; the plural catalog entry must reach the formatter.
	func testTheSendingCountNamesDevices() {
		XCTAssertEqual(L10n.Progress.sendingToCount(count: 1), "Sending to 1 device")
		XCTAssertEqual(L10n.Progress.sendingToCount(count: 3), "Sending to 3 devices")
	}
}
