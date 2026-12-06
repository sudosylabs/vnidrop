import XCTest
@testable import VniDrop

final class TransferRowDateLabelTests: XCTestCase {
	private var calendar: Calendar {
		var calendar = Calendar(identifier: .gregorian)
		calendar.locale = Locale(identifier: "en_US")
		calendar.timeZone = TimeZone(identifier: "UTC")!
		return calendar
	}

	/// Sunday 6 December 2026, 16:00 UTC.
	private let now = Date(timeIntervalSince1970: 1_796_572_800)

	private func label(hoursAgo: Double) -> String {
		// Times use a narrow no-break space before AM/PM.
		TransferRow.dateLabel(now.addingTimeInterval(-hoursAgo * 3600), now: now, calendar: calendar)
			.replacingOccurrences(of: "\u{202F}", with: " ")
	}

	func testLabelNarrowsFromTimeToDateAsTransfersAge() {
		XCTAssertEqual(
			[label(hoursAgo: 4.5), label(hoursAgo: 24), label(hoursAgo: 72), label(hoursAgo: 24 * 10)],
			["11:30 AM", "Yesterday", "Thu", "Nov 26"]
		)
	}

	func testMidnightStartsYesterday() {
		// 00:30 today is still today; 23:30 the night before is Yesterday.
		XCTAssertEqual(label(hoursAgo: 15.5), "12:30 AM")
		XCTAssertEqual(label(hoursAgo: 16.5), "Yesterday")
	}
}
