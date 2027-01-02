import XCTest
@testable import VniDrop

/// Ports selected `shared/src/commonTest/.../ui/state` assertions to verify the
/// progress-derivation logic matches the Kotlin implementation.
final class ProgressDerivationTests: XCTestCase {

	func testFormatBytes() {
		// One format for every size on screen, so a list and an inspector agree.
		let english = Locale(identifier: "en_US")
		XCTAssertEqual(formatBytes(0, locale: english), "0 bytes")
		XCTAssertEqual(formatBytes(27, locale: english), "27 bytes")
		XCTAssertEqual(formatBytes(7_500, locale: english), "8 kB")
		XCTAssertEqual(formatBytes(1_500_000, locale: english), "1.5 MB")
		XCTAssertEqual(formatBytes(1_500_000, locale: Locale(identifier: "pt_PT")), "1,5 MB")
	}

	func testWindowClassThresholds() {
		XCTAssertEqual(windowClassFor(width: 320), .phone)
		XCTAssertEqual(windowClassFor(width: 599), .phone)
		XCTAssertEqual(windowClassFor(width: 600), .tablet)
		XCTAssertEqual(windowClassFor(width: 919), .tablet)
		XCTAssertEqual(windowClassFor(width: 920), .desktop)
	}

	func testParseProgressPrefersExported() {
		XCTAssertEqual(parseProgress("{\"exported\":50,\"file_size\":100}"), 0.5)
		XCTAssertEqual(parseProgress("{\"downloaded\":25,\"total_size\":100}"), 0.25)
		XCTAssertNil(parseProgress("{\"foo\":1}"))
		XCTAssertEqual(parseProgress("{\"offset\":200,\"size\":100}"), 1.0) // clamped
	}

	func testFindStringSkipsNull() {
		XCTAssertEqual(findString("{\"endpoint_id\":\"abc\"}", key: "endpoint_id"), "abc")
		XCTAssertNil(findString("{\"endpoint_id\":null}", key: "endpoint_id"))
		XCTAssertNil(findString("{\"endpoint_id\":123}", key: "endpoint_id"))
	}

	func testProgressForTransferUsesLatestNewestFirst() {
		let events = [
			event(phase: "import", kind: "copy-progress", json: "{\"exported\":30,\"file_size\":100}"),
			event(phase: "import", kind: "started", json: "{}"),
		]
		let progress = progressForTransfer(events: events, transferId: 1)
		XCTAssertEqual(progress?.labelKey, L10n.Progress.preparing)
		XCTAssertEqual(progress?.progress, 0.3)
	}

	func testAwaitingSenderApprovalUntilGrantedOrDownloading() {
		let requested = event(phase: "handshake", kind: "approval-requesting", json: "{}")
		XCTAssertTrue(isAwaitingSenderApproval(events: [requested], transferId: 1))
		let granted = event(phase: "handshake", kind: "approval-granted", json: "{}")
		XCTAssertFalse(isAwaitingSenderApproval(events: [granted, requested], transferId: 1))
		let downloading = event(phase: "download", kind: "progress", json: "{\"downloaded\":1,\"total_size\":2}")
		XCTAssertFalse(isAwaitingSenderApproval(events: [downloading, granted, requested], transferId: 1))
		XCTAssertFalse(isAwaitingSenderApproval(events: [requested], transferId: 2))
	}

	func testSenderActivityIsOnlyThatReceiversLiveRequestsOnThatShare() {
		func sample(_ transfer: TransferIdentityModel, _ key: String, _ request: UInt64, _ bytes: UInt64) -> SenderProgressModel {
			SenderProgressModel(transfer: transfer, receiverKey: key, requestId: request, requestPayloadBytes: bytes)
		}
		let samples = [
			sample(.invitation(id: 7), "key-a", 1, 40),
			sample(.invitation(id: 7), "key-a", 2, 5),
			sample(.invitation(id: 7), "key-b", 1, 90),
			sample(.invitation(id: 8), "key-a", 1, 70),
			// A targeted transfer is a different identity even with a similar-looking ID.
			sample(.targeted(id: "7"), "key-a", 1, 60),
		]
		XCTAssertEqual(senderActivityBytes(samples: samples, transferId: 7, receiverKey: "key-a"), 45)
		XCTAssertNil(senderActivityBytes(samples: samples, transferId: 7, receiverKey: "key-c"))
		XCTAssertNil(senderActivityBytes(samples: [], transferId: 7, receiverKey: "key-a"))
	}

	func testStatusLabelKeys() {
		XCTAssertEqual(statusLabelKey(.sharing), L10n.Status.available)
		XCTAssertEqual(statusLabelKey(.receiving), L10n.Status.receiving)
		XCTAssertEqual(statusLabelKey(.done), L10n.Status.completed)
	}

	private func event(phase: String, kind: String, json: String) -> CoreEventModel {
		CoreEventModel(
			id: UUID().uuidString, revision: 1, timestamp: 0, scope: "transfer", transferId: 1,
			direction: "send", phase: phase, kind: kind, dataJson: json
		)
	}
}
