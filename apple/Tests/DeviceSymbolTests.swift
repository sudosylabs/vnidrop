import SFSafeSymbols
import XCTest
@testable import VniDrop

final class DeviceSymbolTests: XCTestCase {
	func testPhonesTabletsLaptopsAndDesktopsGetTheirOwnShapes() {
		XCTAssertEqual(DeviceSymbol.forName("iPhone 17 Pro"), .iphone)
		XCTAssertEqual(DeviceSymbol.forName("Pixel 9"), .iphone)
		XCTAssertEqual(DeviceSymbol.forName("Ada’s iPad"), .ipad)
		XCTAssertEqual(DeviceSymbol.forName("Amara’s MacBook Air"), .laptopcomputer)
		XCTAssertEqual(DeviceSymbol.forName("Hammed’s Mac mini"), .desktopcomputer)
	}

	func testAnUnknownOrMissingNameGetsAGenericDisplay() {
		XCTAssertEqual(DeviceSymbol.forName("Studio"), .display)
		XCTAssertEqual(DeviceSymbol.forName(nil), .display)
	}
}
