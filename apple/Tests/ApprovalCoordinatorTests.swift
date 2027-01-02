import XCTest
import Combine
@testable import VniDrop

/// Ports `feature/approvals/ApprovalCoordinatorTest.kt` (the gateway-observable
/// parts; notification assertions require a notification-service seam we don't
/// have on Apple yet).
@MainActor
final class ApprovalCoordinatorTests: XCTestCase {

	private func makeCoordinator(_ core: FakeCoreGateway) -> ApprovalCoordinator {
		ApprovalCoordinator(
			repository: core,
			notifications: LocalNotificationService(),
			visibility: AppVisibility(),
			messages: UiMessageController()
		)
	}

	func testQueriesNewSharesAndExplicitApprovalUpdates() async {
		let core = FakeCoreGateway()
		let coordinator = makeCoordinator(core)
		let share = Fixtures.transfer(id: 1, direction: .send, status: .sharing)
		let newShare = Fixtures.transfer(id: 2, direction: .send, status: .sharing)
		core.setState(CoreState(isInitialized: true, transfers: [share]))
		await waitUntil { core.receiverRequestQueries == [1] }

		core.setState(CoreState(isInitialized: true, transfers: [share, newShare]))
		await waitUntil { core.receiverRequestQueries.contains(2) }
		core.emit(.approvalChanged(transferId: 1))
		await waitUntil { core.receiverRequestQueries.count >= 3 }
		XCTAssertEqual(core.receiverRequestQueries, [1, 2, 1])
		XCTAssertTrue(coordinator.state.pending.isEmpty)
	}

	func testOrdersPendingRequestsByRequestedAt() async {
		let core = FakeCoreGateway()
		core.requests[1] = [Fixtures.request(id: "new", requestedAt: 20),
							 Fixtures.request(id: "old", requestedAt: 10)]
		let coordinator = makeCoordinator(core)

		core.setState(CoreState(isInitialized: true, transfers: [Fixtures.transfer(id: 1, direction: .send, status: .sharing)]))
		core.emit(.approvalChanged(transferId: 1))

		await waitUntil { !coordinator.state.pending.isEmpty }
		XCTAssertEqual(coordinator.state.pending.map(\.id), ["old", "new"])
		XCTAssertEqual(coordinator.state.current?.id, "old")
	}

	func testFailedResponseKeepsRequestVisibleAndClearsResponding() async {
		let core = FakeCoreGateway()
		core.requests[1] = [Fixtures.request(id: "request", requestedAt: 10)]
		core.responseResult = .failure(TestError.unimplemented)
		let coordinator = makeCoordinator(core)

		core.setState(CoreState(isInitialized: true, transfers: [Fixtures.transfer(id: 1, direction: .send, status: .sharing)]))
		core.emit(.approvalChanged(transferId: 1))
		await waitUntil { coordinator.state.pending.contains { $0.id == "request" } }

		coordinator.accept("request")
		await waitUntil { coordinator.state.respondingIds.isEmpty && core.responses.count == 1 }

		XCTAssertTrue(coordinator.state.pending.contains { $0.id == "request" })
		XCTAssertTrue(coordinator.state.respondingIds.isEmpty)
		XCTAssertEqual(core.responses.first?.accepted, true)
	}

	func testAcceptRespondsPositivelyAndSingleFlights() async {
		let core = FakeCoreGateway()
		core.requests[1] = [Fixtures.request(id: "request", requestedAt: 10)]
		let coordinator = makeCoordinator(core)
		core.setState(CoreState(isInitialized: true, transfers: [Fixtures.transfer(id: 1, direction: .send, status: .sharing)]))
		core.emit(.approvalChanged(transferId: 1))
		await waitUntil { coordinator.state.current != nil }

		coordinator.accept("request")
		coordinator.accept("request") // second call must be ignored (single-flight)
		await waitUntil { core.responses.count >= 1 }
		try? await Task.sleep(nanoseconds: 50_000_000)

		XCTAssertEqual(core.responses.count, 1)
		XCTAssertEqual(core.responses.first?.id, "request")
	}

	/// The notification carries the alert's two buttons, and pressing one
	/// answers that request; a notification for a request no longer waiting
	/// answers nothing.
	func testNotificationButtonsAnswerTheRequestTheyWereShownFor() async {
		let core = FakeCoreGateway()
		core.requests[1] = [Fixtures.request(id: "request", requestedAt: 10)]
		let publisher = RecordingNotificationPublisher()
		let visibility = AppVisibility()
		visibility.setForeground(false)  // iOS notifies only from the background.
		let coordinator = ApprovalCoordinator(
			repository: core, notifications: publisher, visibility: visibility, messages: UiMessageController()
		)
		core.setState(CoreState(isInitialized: true, transfers: [Fixtures.transfer(id: 1, direction: .send, status: .sharing)]))
		core.emit(.approvalChanged(transferId: 1))
		await waitUntil { !publisher.published.isEmpty }
		XCTAssertEqual(publisher.published.map(\.answers), [.approveOrDecline])

		publisher.press("approval-gone", accepted: true)
		publisher.press(publisher.published[0].id, accepted: false)
		await waitUntil { !core.responses.isEmpty }

		XCTAssertEqual(core.responses.map(\.id), ["request"])
		XCTAssertEqual(core.responses.first?.accepted, false)
		withExtendedLifetime(coordinator) {}
	}
}
