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

	/// The size probe that opens every receive connection, newest first: it reads each
	/// blob's last chunk, so its offsets reach the sizes without the file moving.
	private var probe: [CoreEventModel] { [
		receiverEvent(kind: "completed", json: "{\"connection_id\":1,\"request_id\":0,\"endpoint_id\":\"peer-a\"}"),
		receiverEvent(kind: "progress", json: "{\"connection_id\":1,\"request_id\":0,\"endpoint_id\":\"peer-a\",\"end_offset\":100}"),
		receiverEvent(kind: "started", json: "{\"connection_id\":1,\"request_id\":0,\"endpoint_id\":\"peer-a\",\"index\":1,\"size\":100}"),
	] }

	private func receiverProgress(_ events: [CoreEventModel]) -> TransferProgress? {
		progressForReceiver(events: events, transferId: 1, remoteEndpointId: "peer-a", totalSizeHint: 100)
	}

	func testReceiverCompletionAfterProgressIsTerminal() {
		let fetch = [
			receiverEvent(kind: "completed", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\"}"),
			receiverEvent(kind: "progress", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"end_offset\":100}"),
			receiverEvent(kind: "started", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"index\":1,\"size\":100}"),
		]

		let progress = receiverProgress(fetch + probe)
		XCTAssertEqual(progress?.kind, .completed)
		XCTAssertEqual(progress?.labelKey, L10n.Progress.completed)
		XCTAssertEqual(progress?.progress, 1)
	}

	func testSizeProbeIsNotReadAsSentBytes() {
		XCTAssertEqual(receiverProgress(probe)?.kind, .progress)
		XCTAssertNil(receiverProgress(probe)?.progress)

		let fetch = [
			receiverEvent(kind: "progress", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"end_offset\":30}"),
			receiverEvent(kind: "started", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"index\":1,\"size\":100}"),
		]
		XCTAssertEqual(receiverProgress(fetch + probe)?.progress, 0.3)
	}

	func testFetchCountsEachBlobAndResumesAcrossConnections() {
		let events = [
			// Reconnected: a new probe, then the fetch resumes the second file.
			receiverEvent(kind: "progress", json: "{\"connection_id\":2,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"end_offset\":50}"),
			receiverEvent(kind: "started", json: "{\"connection_id\":2,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"index\":2,\"size\":60}"),
			receiverEvent(kind: "completed", json: "{\"connection_id\":2,\"request_id\":0,\"endpoint_id\":\"peer-a\"}"),
			receiverEvent(kind: "started", json: "{\"connection_id\":2,\"request_id\":0,\"endpoint_id\":\"peer-a\",\"index\":2,\"size\":60}"),
			receiverEvent(kind: "aborted", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\"}"),
			receiverEvent(kind: "progress", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"end_offset\":20}"),
			receiverEvent(kind: "started", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"index\":2,\"size\":60}"),
			receiverEvent(kind: "progress", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"end_offset\":10}"),
			receiverEvent(kind: "started", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"index\":1,\"size\":40}"),
		] + probe

		// The first file (40) finished when the second started; the second stands at 50 of 60.
		XCTAssertEqual(receiverProgress(events)?.progress, 0.9)
	}

	func testReceiverThatStopsReadsAsInterrupted() {
		let events = [
			receiverEvent(kind: "aborted", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\"}"),
			receiverEvent(kind: "progress", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"end_offset\":30}"),
			receiverEvent(kind: "started", json: "{\"connection_id\":1,\"request_id\":1,\"endpoint_id\":\"peer-a\",\"index\":1,\"size\":100}"),
		] + probe
		XCTAssertEqual(receiverProgress(events)?.kind, .aborted)
		XCTAssertNil(receiverProgress(events)?.progress)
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

	private func receiverEvent(kind: String, json: String) -> CoreEventModel {
		event(phase: "transfer", kind: kind, json: json)
	}
}
