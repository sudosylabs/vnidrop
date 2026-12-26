import XCTest
@testable import VniDrop

final class ReceiverOutcomeTests: XCTestCase {
	func testAnExpiredRequestSaysItExpiredRatherThanFailed() {
		XCTAssertEqual(ReceiverDeliveryStatus.expired.outcomeTextKey, L10n.Transfer.receiverExpired)
		XCTAssertNotEqual(ReceiverDeliveryStatus.expired.outcomeTextKey, ReceiverDeliveryStatus.failed.outcomeTextKey)
	}

	func testOpenRequestsHaveNoOutcomeYet() {
		XCTAssertNil(ReceiverDeliveryStatus.requested.outcomeTextKey)
		XCTAssertNil(ReceiverDeliveryStatus.accepted.outcomeTextKey)
		XCTAssertNil(ReceiverDeliveryStatus.completed.outcomeTextKey)
	}
}
