import Foundation

enum ReceiveMethodAvailability { case available, unavailable, hidden }

/// Invitation acquisition actions, ported from `ReceiveInvitationActions` (iosMain).
@MainActor
protocol ReceiveInvitationActions: AnyObject {
	var fileAvailability: ReceiveMethodAvailability { get }
	var qrAvailability: ReceiveMethodAvailability { get }

	func pickInvitation(onResult: @escaping (Result<String, Error>) -> Void)
	/// `onOpenFile` runs when the person leaves the scanner for the file picker.
	func scanQrCode(onOpenFile: @escaping () -> Void, onResult: @escaping (Result<String, Error>) -> Void)
	func cancel()
}
