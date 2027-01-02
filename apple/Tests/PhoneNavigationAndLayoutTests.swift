#if os(iOS)
import SwiftUI
import UIKit
import XCTest
@testable import VniDrop

/// Regressions found testing the iPhone app by hand.
@MainActor
final class PhoneNavigationAndLayoutTests: XCTestCase {
	/// Opening a device from Settings selects it, and Home used to push it too,
	/// so the page opened a second time once Settings closed.
	func testSelectingADeviceFromSettingsDoesNotPushItOnHome() {
		XCTAssertNil(PhoneRoute.deviceToPush(selected: "mac", path: [], showsSettings: true))
	}

	func testSelectingADeviceFromANotificationPushesItOnce() {
		XCTAssertEqual(PhoneRoute.deviceToPush(selected: "mac", path: [], showsSettings: false), .device("mac"))
		XCTAssertNil(PhoneRoute.deviceToPush(selected: "mac", path: [.device("mac")], showsSettings: false))
		XCTAssertNil(PhoneRoute.deviceToPush(selected: nil, path: [], showsSettings: false))
	}

	/// Share Invitation and Save to Files were thin capsules, under the 44-point
	/// minimum tap height, and a taller style then cut "Share Invitation" off.
	func testInvitationActionsAreTallAndFitTheirLabels() {
		let actions = PhoneInvitationActions(canShare: true, onShare: {}, onSave: {})
		for width: CGFloat in [320, 360, 402] {
			let host = UIHostingController(rootView: actions)
			let size = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
			XCTAssertGreaterThanOrEqual(size.height, 44, "width \(width)")
			// Labels never shrink below their natural width, so nothing is truncated.
			XCTAssertLessThanOrEqual(size.width, width, "width \(width)")
		}
	}
}
#endif
