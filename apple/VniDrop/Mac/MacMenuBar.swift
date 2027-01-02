#if os(macOS)
import AppKit
import SwiftUI

/// Whether VniDrop keeps a menu bar item. With it, closing the window leaves
/// the app running so shares, requests and saved-device transfers continue.
enum MacMenuBar {
	static let storageKey = "show_in_menu_bar"

	static var isEnabled: Bool {
		UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true
	}
}

/// The menu bar item's menu: what is running, receivers waiting for an
/// answer, then the same actions as the Dock menu.
struct MacMenuBarMenu: View {
	let session: AppSession
	let windowId: String
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	@Environment(\.openWindow) private var openWindow

	private var activeTransfers: [Transfer] {
		sendModel.coreState.transfers
			.filter { transfer in
				switch (transfer.direction, transfer.status) {
				case (.send, .sharing), (.send, .importing), (.receive, .receiving): true
				default: false
				}
			}
			.sorted { $0.updatedAt > $1.updatedAt }
	}

	private var requests: [ReceiverRequestModel] {
		activeTransfers
			.filter { $0.direction == .send }
			.flatMap { sendModel.receiversByTransfer[$0.transferId] ?? [] }
			.filter { $0.status == .requested }
	}

	var body: some View {
		if !requests.isEmpty {
			ForEach(requests, id: \.id) { receiver in
				Button(L10n.Menu.barRequest(device: receiver.displayName)) {
					showWindow { sendModel.openTransfer(receiver.transferId) }
				}
			}
			Divider()
		}
		if !activeTransfers.isEmpty {
			Section(String(localized: L10n.Mac.active)) {
				ForEach(activeTransfers, id: \.localId) { transfer in
					Button(transfer.displayName) {
						showWindow {
							if transfer.direction == .receive {
								receiveModel.openTransfer(transfer.transferId)
							} else {
								sendModel.openTransfer(transfer.transferId)
							}
						}
					}
				}
			}
			Divider()
		}
		Button(String(localized: L10n.Button.openApp)) { showWindow {} }
		Button(String(localized: L10n.Button.sendFilesEllipsis)) {
			showWindow { session.startSending(.files) }
		}
		Button(String(localized: L10n.Mac.receiveEllipsis)) {
			showWindow { session.startReceiving() }
		}
		Divider()
		SettingsLink { Text(String(localized: L10n.Menu.settingsEllipsis)) }
			.keyboardShortcut(",")
		Divider()
		Button(String(localized: L10n.Tray.quit)) { NSApp.terminate(nil) }
			.keyboardShortcut("q")
	}

	private func showWindow(then action: () -> Void) {
		NSApp.setActivationPolicy(.regular)
		openWindow(id: windowId)
		NSApp.activate()
		action()
	}
}
#endif
