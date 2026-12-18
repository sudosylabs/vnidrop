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

	func testQuittingAsksFirstWhenAShareOrTransferWouldEnd() {
		XCTAssertTrue(BackgroundActivityPolicy.quitNeedsConfirmation(facts(invitationProviderAvailability: 1)),
			"an invitation others may still use ends on quit")
		XCTAssertTrue(BackgroundActivityPolicy.quitNeedsConfirmation(facts(activeTargetedTransfers: 1)))
		XCTAssertFalse(BackgroundActivityPolicy.quitNeedsConfirmation(facts()))
		XCTAssertFalse(BackgroundActivityPolicy.quitNeedsConfirmation(nil), "no core, nothing to interrupt")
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
