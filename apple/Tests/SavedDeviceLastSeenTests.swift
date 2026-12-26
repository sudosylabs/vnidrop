import XCTest
@testable import VniDrop

final class SavedDeviceLastSeenTests: XCTestCase {
	private let now = Date(timeIntervalSince1970: 1_796_572_800)

	private func device(lastAuthenticatedAt: Int64?) -> SavedDeviceModel {
		SavedDeviceModel(
			endpointId: "peer", localLabel: nil, remoteDisplayName: "Pixel 9",
			createdAt: 0, lastAuthenticatedAt: lastAuthenticatedAt
		)
	}

	func testNoLastSeenBeforeTheFirstConnection() {
		XCTAssertNil(device(lastAuthenticatedAt: nil).lastSeenText(now: now))
	}

	func testLastSeenReadsTheCoreTimestampAsMilliseconds() {
		let dayAgoMs = Int64((now.timeIntervalSince1970 - 86_400) * 1000)
		let formatter = RelativeDateTimeFormatter()
		formatter.dateTimeStyle = .named
		let expected = L10n.Saved.devicesLastSeen(
			time: formatter.localizedString(for: now.addingTimeInterval(-86_400), relativeTo: now))
		XCTAssertEqual(device(lastAuthenticatedAt: dayAgoMs).lastSeenText(now: now), expected)
	}
}
