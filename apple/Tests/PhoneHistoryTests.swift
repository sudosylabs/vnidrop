#if os(iOS)
import XCTest
@testable import VniDrop

final class PhoneHistoryTests: XCTestCase {
	private func transfer(_ id: UInt64, _ direction: TransferDirection, _ status: TransferStatus, updated: Int64) -> Transfer {
		Transfer(
			localId: "local-\(id)", transferId: id, direction: direction, status: status,
			peerId: nil, transferName: "Market day", contentHash: nil, fileCount: 1, totalSize: 1024,
			ticket: nil, accessPolicy: .requireApproval, createdAt: 0, updatedAt: updated
		)
	}

	/// Only transfers that can no longer change, both directions, newest first.
	/// Running work stays on Home.
	func testListsFinishedFailedCancelledAndStoppedTransfersNewestFirst() {
		let all = [
			transfer(1, .send, .done, updated: 10),
			transfer(2, .send, .sharing, updated: 99),
			transfer(3, .receive, .failed, updated: 30),
			transfer(4, .receive, .receiving, updated: 98),
			transfer(5, .send, .stopped, updated: 20),
			transfer(6, .receive, .cancelled, updated: 40),
			transfer(7, .send, .importing, updated: 97),
			transfer(8, .send, .cancelled, updated: 5),
		]

		XCTAssertEqual(PhoneHistory.finished(all).map(\.transferId), [6, 3, 5, 1, 8])
	}
}
#endif
