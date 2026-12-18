import XCTest
@testable import VniDrop

/// The sender's receivers list explains why a request ended in words the
/// sender can act on, and says nothing when the status already covers it.
final class ReceiverReasonTests: XCTestCase {
	func testExpiredReasonsExplainWhatHappened() {
		XCTAssertEqual(
			senderSideReceiverReason(status: .expired, reason: "approval timed out"),
			String(localized: L10n.Receiver.reasonTimedOut))
		XCTAssertEqual(
			senderSideReceiverReason(status: .expired, reason: "receiver withdrew the request"),
			String(localized: L10n.Receiver.reasonWithdrew))
		XCTAssertEqual(
			senderSideReceiverReason(status: .expired, reason: "application restarted before approval"),
			String(localized: L10n.Receiver.reasonRestarted))
	}

	func testOwnDeclineAddsNothingToDeclined() {
		XCTAssertNil(senderSideReceiverReason(status: .refused, reason: "sender-refused"))
		XCTAssertEqual(
			senderSideReceiverReason(status: .refused, reason: "share-stopped"),
			String(localized: L10n.Receiver.reasonShareStopped))
	}

	func testUnknownOrMissingReasonsShowNothing() {
		XCTAssertNil(senderSideReceiverReason(status: .expired, reason: "something internal"))
		XCTAssertNil(senderSideReceiverReason(status: .completed, reason: nil))
	}
}
