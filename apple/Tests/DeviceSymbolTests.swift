import SFSafeSymbols
import XCTest
@testable import VniDrop

final class DeviceSymbolTests: XCTestCase {
	/// The icon follows what the device's app reported, so a local label or a
	/// peer-chosen name cannot change it.
	func testARenamedDeviceKeepsItsPlatformIcon() {
		let phone = SavedDeviceModel(
			endpointId: "peer", localLabel: "Bedroom", remoteDisplayName: "Studio",
			remotePlatform: .ios, createdAt: 1, lastAuthenticatedAt: nil
		)
		XCTAssertEqual(phone.remotePlatform.symbol, .iphone)
		let android = SavedDeviceModel(
			endpointId: "peer", localLabel: nil, remoteDisplayName: "Hammed S25",
			remotePlatform: .android, createdAt: 1, lastAuthenticatedAt: nil
		)
		XCTAssertEqual(android.remotePlatform.symbol, .smartphone)
	}

	/// A peer too old to report a platform gets the generic icon, even when its
	/// name says "iPhone".
	func testADeviceThatReportedNoPlatformGetsTheGenericIcon() {
		let old = SavedDeviceModel(
			endpointId: "peer", localLabel: nil, remoteDisplayName: "iPhone 17 Pro",
			createdAt: 1, lastAuthenticatedAt: nil
		)
		XCTAssertEqual(old.remotePlatform.symbol, .laptopcomputerAndIphone)
	}
}
