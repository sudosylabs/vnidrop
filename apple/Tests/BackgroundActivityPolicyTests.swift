import XCTest
@testable import VniDrop

final class BackgroundActivityPolicyTests: XCTestCase {
	func testEveryNeutralObligationRetainsTheRuntime() {
		let facts: [RuntimeObligationFactsModel] = [
			facts(activeInvitationTransfers: 1),
			facts(invitationProviderAvailability: 1),
			facts(targetedPreparations: 1),
			facts(activeTargetedTransfers: 1),
			facts(targetedProviderAvailability: 1),
		]
		XCTAssertTrue(facts.allSatisfy(BackgroundActivityPolicy.requiresAssertion))
	}

	func testNoObligationsReleasesTheRuntime() {
		XCTAssertFalse(BackgroundActivityPolicy.requiresAssertion(facts()))
	}

	func testForegroundIdleHoldTracksWorkAndIgnoresAvailableShares() {
		let active = [
			facts(activeInvitationTransfers: 1), facts(targetedPreparations: 1),
			facts(activeTargetedTransfers: 1), facts(activeOutgoingRequests: 1),
		]
		XCTAssertTrue(active.allSatisfy(BackgroundActivityPolicy.requiresForegroundIdleHold))
		XCTAssertFalse(BackgroundActivityPolicy.requiresForegroundIdleHold(facts()))
		XCTAssertFalse(BackgroundActivityPolicy.requiresForegroundIdleHold(
			facts(invitationProviderAvailability: 1, targetedProviderAvailability: 1)
		))
	}

	func testQuittingAsksFirstWhenAShareOrTransferWouldEndOrNothingIsKnown() {
		XCTAssertEqual(BackgroundActivityPolicy.quitConfirmation(.read(facts(invitationProviderAvailability: 1))), .activeWork,
			"an invitation others may still use ends on quit")
		XCTAssertEqual(BackgroundActivityPolicy.quitConfirmation(.read(facts(activeTargetedTransfers: 1))), .activeWork)
		XCTAssertNil(BackgroundActivityPolicy.quitConfirmation(.read(facts())))
		XCTAssertNil(BackgroundActivityPolicy.quitConfirmation(.noCore), "no core, nothing to interrupt")
		XCTAssertEqual(BackgroundActivityPolicy.quitConfirmation(.unavailable), .unknown, "unread facts are not idle")
	}

	@MainActor
	func testARepeatedQuitWhileDecidingNeitherEndsTheAppNorAsksTwice() async {
		var asked: [QuitConfirmation] = []
		var closed = 0
		var answer: CheckedContinuation<Bool, Never>?
		let decider = QuitDecider(
			readFacts: { .unavailable },
			confirm: { reason in
				asked.append(reason)
				return await withCheckedContinuation { answer = $0 }
			},
			close: { closed += 1 }
		)

		let first = Task { await decider.decide() }
		await waitUntil { answer != nil }
		XCTAssertTrue(decider.isDeciding)
		let repeated = await decider.decide()
		XCTAssertNil(repeated, "the first request still owns the decision")

		answer?.resume(returning: true)
		let firstResult = await first.value
		XCTAssertEqual(firstResult, true)
		XCTAssertEqual(asked, [.unknown])
		XCTAssertEqual(closed, 1)
		XCTAssertFalse(decider.isDeciding)
	}

	@MainActor
	func testKeepingTheAppOpenLeavesTheCoreRunning() async {
		var closed = 0
		let decider = QuitDecider(
			readFacts: { [facts = facts(activeInvitationTransfers: 1)] in .read(facts) },
			confirm: { _ in false },
			close: { closed += 1 }
		)
		let quits = await decider.decide()
		XCTAssertEqual(quits, false)
		XCTAssertEqual(closed, 0)
	}

	private func facts(
		activeInvitationTransfers: UInt64 = 0,
		invitationProviderAvailability: UInt64 = 0,
		targetedPreparations: UInt64 = 0,
		activeTargetedTransfers: UInt64 = 0,
		targetedProviderAvailability: UInt64 = 0,
		activeOutgoingRequests: UInt64 = 0
	) -> RuntimeObligationFactsModel {
		RuntimeObligationFactsModel(
			activeInvitationTransfers: activeInvitationTransfers,
			invitationProviderAvailability: invitationProviderAvailability,
			targetedPreparations: targetedPreparations,
			activeTargetedTransfers: activeTargetedTransfers,
			targetedProviderAvailability: targetedProviderAvailability,
			activeOutgoingRequests: activeOutgoingRequests
		)
	}
}
