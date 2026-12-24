import SwiftUI
import SFSafeSymbols
import CoreImage.CIFilterBuiltins

enum TransferInvitationPresentation: Equatable {
	case preparing
	case ready(String)
	case unavailable
}

extension Transfer {
	var invitationPresentation: TransferInvitationPresentation {
		switch status {
		case .importing:
			return .preparing
		case .sharing:
			guard let ticket, !ticket.isEmpty else { return .preparing }
			return .ready(ticket)
		case .receiving, .done, .failed, .cancelled, .stopped:
			return .unavailable
		}
	}
}

// MARK: - QR generation (CoreImage)

enum QRCode {
	static func generate(from string: String) -> Image? {
		let context = CIContext()
		let filter = CIFilter.qrCodeGenerator()
		filter.message = Data(string.utf8)
		filter.correctionLevel = "M"
		guard let output = filter.outputImage else { return nil }
		let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
		guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
		#if os(iOS)
		return Image(uiImage: UIImage(cgImage: cgImage))
		#else
		return Image(nsImage: NSImage(cgImage: cgImage, size: .zero))
		#endif
	}
}

extension ReceiverDeliveryStatus {
	/// The short outcome under a finished receiver's name in the compact rows; nil while the
	/// request is still open. An expired request says so: "Failed" would suggest something
	/// broke when the request simply ran out of time.
	var outcomeTextKey: String.LocalizationValue? {
		switch self {
		case .requested, .accepted, .completed: return nil
		case .refused: return L10n.Status.declined
		case .expired: return L10n.Transfer.receiverExpired
		case .failed, .unknown: return L10n.Status.failed
		}
	}

	var statusTextKey: String.LocalizationValue {
		switch self {
		case .requested: return L10n.Transfer.receiverRequested
		case .accepted: return L10n.Transfer.receiverAccepted
		case .refused: return L10n.Transfer.receiverRefused
		case .expired: return L10n.Transfer.receiverExpired
		case .completed: return L10n.Transfer.receiverCompleted
		case .failed: return L10n.Transfer.receiverFailed
		case .unknown: return L10n.Transfer.receiverUnknown
		}
	}
}

#if os(iOS)
import UIKit
#else
import AppKit
#endif
