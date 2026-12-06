import XCTest
@testable import VniDrop

final class SavedDeviceAttentionRequestTests: XCTestCase {
	private func relationship(_ peer: String, _ state: DeviceRelationshipStateModel) -> DeviceRelationshipModel {
		DeviceRelationshipModel(
			remoteEndpointId: peer, state: state, generation: 1,
			minimumProtocolVersion: 1, createdAt: 1, updatedAt: 1
		)
	}

	private func eligibility(_ peer: String) -> PairingEligibilityModel {
		PairingEligibilityModel(
			peerEndpointId: peer, remoteDisplayName: nil, sessionId: "s",
			protocolVersion: 1, createdAt: 1, expiresAt: 2
		)
	}

	func testRequestsInNeedsAttentionCanBeSelected() {
		var state = SavedDevicesState()
		state.pendingRelationships = [relationship("incoming", .pendingIncoming)]
		state.eligibilities = [eligibility("eligible")]

		XCTAssertEqual(
			["incoming", "eligible", "saved"].map(state.hasAttentionRequest),
			[true, true, false]
		)
	}
}
