import SwiftUI

/// Invitation delivery actions, ported from `TransferShareActions` (iosMain).
/// Platform implementations perform export and native share.
@MainActor
protocol TransferShareActions: AnyObject {
	var canUseNativeShare: Bool { get }

	func exportInvitation(ticket: String, transferName: String, onResult: @escaping (Result<Void, Error>) -> Void)
	func shareInvitation(ticket: String, transferName: String, onResult: @escaping (Result<Void, Error>) -> Void)
}
