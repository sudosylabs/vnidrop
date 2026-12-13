#if os(macOS)
import AppKit
import SwiftUI

/// The selected transfer's commands for the Transfer menu, published by the
/// transfer list; a nil action is a command that does not apply to it.
struct TransferMenuActions {
	var showDetails: (() -> Void)?
	var showInvitation: (() -> Void)?
	var showInFinder: (() -> Void)?
	var stopSharing: (() -> Void)?
	var delete: (() -> Void)?
}

private struct TransferMenuActionsKey: FocusedValueKey {
	typealias Value = TransferMenuActions
}

extension FocusedValues {
	var transferMenuActions: TransferMenuActions? {
		get { self[TransferMenuActionsKey.self] }
		set { self[TransferMenuActionsKey.self] = newValue }
	}
}

/// The menu bar's commands, as on the canvas: the File menu holds both ways to
/// start, and Help holds Report a Problem….
struct MacCommands: Commands {
	let session: AppSession
	@Environment(\.openWindow) private var openWindow

	var body: some Commands {
		CommandGroup(replacing: .newItem) {
			Button(String(localized: L10n.Button.sendFilesEllipsis)) {
				openWindow(id: macMainWindowId)
				session.startSending(.files)
			}
			.keyboardShortcut("o")
			Button(String(localized: L10n.Mac.openInvitationFile)) {
				openWindow(id: macMainWindowId)
				session.startReceiving()
			}
			.keyboardShortcut("o", modifiers: [.command, .shift])
		}
		CommandGroup(after: .help) {
			Divider()
			Button(String(localized: L10n.Mac.reportProblemEllipsis)) { openWindow(id: macReportWindowId) }
		}
	}
}

let macMainWindowId = "main"
let macReportWindowId = "report"

/// The Dock icon's menu: the two ways to start, as in the File menu.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
	var sendFiles: (() -> Void)?
	var openInvitation: (() -> Void)?
	var reopenWindow: (() -> Void)?

	/// The menu bar item keeps the app, and its shares, running without a window.
	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
		!MacMenuBar.isEnabled
	}

	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
		if !flag { reopenWindow?() }
		return true
	}

	func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
		let menu = NSMenu()
		let send = NSMenuItem(
			title: String(localized: L10n.Button.sendFilesEllipsis),
			action: #selector(dockSendFiles), keyEquivalent: ""
		)
		send.target = self
		let open = NSMenuItem(
			title: String(localized: L10n.Button.openInvitationEllipsis),
			action: #selector(dockOpenInvitation), keyEquivalent: ""
		)
		open.target = self
		menu.addItem(send)
		menu.addItem(open)
		return menu
	}

	@objc private func dockSendFiles() { sendFiles?() }
	@objc private func dockOpenInvitation() { openInvitation?() }
}
#endif
