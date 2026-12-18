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
	/// What quitting would interrupt, read fresh at quit time; nil when no core is running.
	var runtimeObligations: (() async -> RuntimeObligationFactsModel?)?
	/// Shuts the core down so shares end and the database closes before the process exits.
	var closeCore: (() async -> Void)?
	private var isDecidingQuit = false

	/// Quitting mid-transfer asks first, as on Windows and Linux; then the core is closed
	/// before the process ends rather than torn down by exit.
	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		guard let runtimeObligations, !isDecidingQuit else { return .terminateNow }
		isDecidingQuit = true
		Task { @MainActor in
			let facts = await runtimeObligations()
			let quits = !BackgroundActivityPolicy.quitNeedsConfirmation(facts) || confirmQuit()
			if quits { await closeCore?() }
			isDecidingQuit = false
			sender.reply(toApplicationShouldTerminate: quits)
		}
		return .terminateLater
	}

	private func confirmQuit() -> Bool {
		let alert = NSAlert()
		alert.alertStyle = .warning
		alert.messageText = String(localized: L10n.Linux.closeTitle)
		alert.informativeText = String(localized: L10n.Linux.closeBody)
		let stop = alert.addButton(withTitle: String(localized: L10n.Linux.quitStop))
		stop.hasDestructiveAction = true
		alert.addButton(withTitle: String(localized: L10n.Button.cancel))
		NSApp.activate()
		return alert.runModal() == .alertFirstButtonReturn
	}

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
