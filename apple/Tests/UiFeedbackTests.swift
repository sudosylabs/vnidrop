import XCTest
import VnidropCore
@testable import VniDrop

/// Ports `ui/feedback/UiMessageControllerTest.kt` and `UserFacingErrorTest.kt`.
@MainActor
final class UiMessageControllerTests: XCTestCase {

	func testQueuesAndAdvances() {
		let c = UiMessageController()
		c.show(UiMessage(text: .dynamic("first")))
		c.show(UiMessage(text: .dynamic("second")))
		XCTAssertEqual(c.current?.text, .dynamic("first"))

		c.advance()
		XCTAssertEqual(c.current?.text, .dynamic("second"))

		c.advance()
		XCTAssertNil(c.current)
	}

	func testOnlyTheLatestHostDrawsAndAClosedSheetHandsBack() {
		let c = UiMessageController()
		let window = UUID(), sheet = UUID(), nested = UUID()
		c.attachHost(window)
		XCTAssertEqual(c.activeHost, window)
		c.attachHost(sheet)
		XCTAssertEqual(c.activeHost, sheet, "a sheet covers the window's host")
		c.attachHost(nested)
		c.detachHost(nested)
		XCTAssertEqual(c.activeHost, sheet)
		c.detachHost(sheet)
		XCTAssertEqual(c.activeHost, window)
	}

	func testAStaleDismissDoesNotSkipTheNextMessage() {
		let c = UiMessageController()
		let first = UiMessage(text: .dynamic("first"))
		c.show(first)
		c.show(UiMessage(text: .dynamic("second")))
		c.advance(dismissing: first.id)
		// The host that drew "first" before a sheet opened times out late.
		c.advance(dismissing: first.id)
		XCTAssertEqual(c.current?.text, .dynamic("second"))
	}

	func testErrorSuppressesUserCancellation() {
		let c = UiMessageController()
		c.error(InvitationError.cancelled)
		XCTAssertNil(c.current) // cancellations are swallowed
	}

	func testErrorShowsNonCancellation() {
		let c = UiMessageController()
		c.error(InvitationError.raw("The transfer was refused"))
		XCTAssertEqual(c.current?.tone, .error)
	}
}

@MainActor
final class UserFacingErrorTests: XCTestCase {

	func testIsUserCancellation() {
		XCTAssertTrue(InvitationError.cancelled.isUserCancellation)
		XCTAssertTrue(CancellationError().isUserCancellation)
		XCTAssertTrue(CocoaError(.userCancelled).isUserCancellation)
		XCTAssertTrue(URLError(.cancelled).isUserCancellation)
		XCTAssertFalse(InvitationError.raw("A database error occurred").isUserCancellation)
		XCTAssertFalse(NSError(
			domain: "VniDrop.TestTransport", code: NSUserCancelledError,
			userInfo: [NSLocalizedDescriptionKey: ""]
		).isUserCancellation)
	}

	func testRemoteCancellationTextDoesNotHideAnError() {
		XCTAssertFalse(InvitationError.raw("The sender canceled the connection unexpectedly").isUserCancellation)
	}

	func testToUiTextMapsKnownReasons() {
		// Typed cases map directly at the UI boundary.
		XCTAssertEqual(InvitationError.shareEmpty.toUiText(), .resource(L10n.Error.shareEmpty))
		XCTAssertEqual(InvitationError.cameraUnavailable.toUiText(), .resource(L10n.Error.camera))
		// Dynamic `.raw` payloads still fall through the substring hints.
		XCTAssertEqual(InvitationError.raw("The transfer was refused").toUiText(), .resource(L10n.Error.permission))
		XCTAssertEqual(InvitationError.raw("invalid ticket").toUiText(), .resource(L10n.Error.invalidTicket))
	}

	func testToUiTextFallsBackToGeneric() {
		XCTAssertEqual(InvitationError.raw("something entirely unexpected").toUiText(), .resource(L10n.Error.generic))
	}

	func testSavedDeviceFailuresSayWhatWentWrongWithoutCallingThePeerTheSender() {
		let expected: [UiText] = [
			.resource(L10n.Error.deviceUnavailable),
			.resource(L10n.Error.offerTimeout),
			.resource(L10n.Error.relayPolicyIncompatible),
			.resource(L10n.Error.protocolIncompatible),
		]
		XCTAssertEqual(
			[
				VnidropError.DeviceUnavailable(reason: "device is not reachable").toUiText(),
				VnidropError.OfferTimeout(reason: "no answer").toUiText(),
				VnidropError.RelayPolicyIncompatible(reason: "strict relay").toUiText(),
				VnidropError.ProtocolIncompatible(reason: "version 1").toUiText(),
			],
			expected
		)
		XCTAssertEqual(
			["device_unavailable", "offer_timeout", "relay_policy_incompatible", "protocol_incompatible"].map(receiverReasonUiText),
			expected
		)
	}

	func testToUiTextMapsTypedTransferFailures() {
		XCTAssertEqual(VnidropError.FilesystemPermission(reason: "read-only folder").toUiText(), .resource(L10n.Error.filesystem))
		XCTAssertEqual(VnidropError.DestinationExists(reason: "target exists").toUiText(), .resource(L10n.Error.destinationExists))
		XCTAssertEqual(VnidropError.StorageFull(reason: "disk full").toUiText(), .resource(L10n.Error.storageFull))
		XCTAssertEqual(VnidropError.Network(reason: "offline").toUiText(), .resource(L10n.Error.network))
		XCTAssertEqual(VnidropError.InvalidInput(reason: "bad path").toUiText(), .resource(L10n.Error.invalidInput))
		XCTAssertFalse(VnidropError.FilesystemPermission(reason: "read-only").canRetryWithoutChangingInput)
		XCTAssertFalse(VnidropError.DestinationExists(reason: "target exists").canRetryWithoutChangingInput)
		XCTAssertFalse(VnidropError.SecureStorageMissing(reason: "credential is missing").canRetryWithoutChangingInput)
		XCTAssertFalse(VnidropError.SecureStorageCorrupted(reason: "credential is corrupted").canRetryWithoutChangingInput)
		XCTAssertTrue(VnidropError.Network(reason: "offline").canRetryWithoutChangingInput)
		XCTAssertTrue(VnidropError.SecureStorageLocked(reason: "credential store is locked").canRetryWithoutChangingInput)
		// Unreachable, not busy: retrying re-enters the call that just failed.
		XCTAssertFalse(
			VnidropError.SecureStorageUnavailable(reason: "credential store is unavailable")
				.canRetryWithoutChangingInput
		)
	}
}
