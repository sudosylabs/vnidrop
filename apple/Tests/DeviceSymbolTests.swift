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
		XCTAssertEqual(phone.remoteKind.symbol, .iphone)
		let android = SavedDeviceModel(
			endpointId: "peer", localLabel: nil, remoteDisplayName: "Hammed S25",
			remotePlatform: .android, createdAt: 1, lastAuthenticatedAt: nil
		)
		XCTAssertEqual(android.remoteKind.symbol, .smartphone)
	}

	/// A peer too old to report a platform gets the generic icon, even when its
	/// name says "iPhone".
	func testADeviceThatReportedNoPlatformGetsTheGenericIcon() {
		let old = SavedDeviceModel(
			endpointId: "peer", localLabel: nil, remoteDisplayName: "iPhone 17 Pro",
			createdAt: 1, lastAuthenticatedAt: nil
		)
		XCTAssertEqual(old.remoteKind.symbol, .laptopcomputerAndIphone)
	}

	/// A Mac mini said it is a desktop, so it must not show as a MacBook.
	func testADesktopMacGetsADesktopIcon() {
		let mini = SavedDeviceModel(
			endpointId: "peer", localLabel: nil, remoteDisplayName: "Mac mini",
			remotePlatform: .macos, remoteFormFactor: .desktop, createdAt: 1, lastAuthenticatedAt: nil
		)
		XCTAssertEqual(mini.remoteKind.symbol, .desktopcomputer)
		XCTAssertEqual(DeviceKindModel(platform: .macos, formFactor: .laptop).symbol, .laptopcomputer)
		// A Mac from before form factors keeps the icon it had.
		XCTAssertEqual(DeviceKindModel(platform: .macos).symbol, .laptopcomputer)
	}

	func testAnIPadGetsATabletIconAndOtherTabletsNoAppleOne() {
		XCTAssertEqual(DeviceKindModel(platform: .ios, formFactor: .tablet).symbol, .ipad)
		XCTAssertEqual(DeviceKindModel(platform: .android, formFactor: .tablet).symbol, .smartphone)
		XCTAssertEqual(DeviceKindModel(platform: .linux, formFactor: .laptop).symbol, .laptopcomputer)
	}

	func testThisDeviceReadsItsShapeFromTheModelIdentifier() {
		XCTAssertEqual(LocalDeviceShape.formFactor(modelIdentifier: "iPhone18,2"), .phone)
		XCTAssertEqual(LocalDeviceShape.formFactor(modelIdentifier: "iPad16,3"), .tablet)
		XCTAssertEqual(LocalDeviceShape.formFactor(modelIdentifier: "arm64"), .unknown)
	}
}
