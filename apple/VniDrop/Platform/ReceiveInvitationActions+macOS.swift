#if os(macOS)
import AppKit
import UniformTypeIdentifiers

@MainActor
func makeReceiveInvitationActions() -> ReceiveInvitationActions { MacReceiveInvitationActions() }

/// macOS invitation acquisition: file picker only. QR scanning is hidden
/// on the desktop, matching the availability model.
final class MacReceiveInvitationActions: ReceiveInvitationActions {
	var fileAvailability: ReceiveMethodAvailability { .available }
	var qrAvailability: ReceiveMethodAvailability { .hidden }

	func pickInvitation(onResult: @escaping (Result<String, Error>) -> Void) {
		let panel = NSOpenPanel()
		panel.canChooseFiles = true
		panel.canChooseDirectories = false
		panel.allowsMultipleSelection = false
		if let vnd = UTType(filenameExtension: vniDropInvitationExtension) {
			panel.allowedContentTypes = [vnd, .data, .text]
		}
		panel.begin { response in
			guard response == .OK, let url = panel.url else {
				onResult(.failure(InvitationError.cancelled))
				return
			}
			Task {
				onResult(await Task.detached { Result { try readInvitationFile(url) } }.value)
			}
		}
	}

	func scanQrCode(onOpenFile: @escaping () -> Void, onResult: @escaping (Result<String, Error>) -> Void) {
		onResult(.failure(InvitationError.qrUnavailable))
	}

	func cancel() {}
}
#endif
