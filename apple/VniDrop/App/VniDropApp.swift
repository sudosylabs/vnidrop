import SwiftUI

/// Scene identifier for the single main window.
private let mainWindowId = "main"

/// Native app entry point for iOS, iPadOS, and macOS.
/// Opens `.vnd` invitations via `onOpenURL` and routes them to the receive flow.
@main
struct VniDropApp: App {
	@StateObject private var externalInvitations: ExternalInvitationController
	@StateObject private var session: AppSession
	#if DIRECT_DISTRIBUTION && os(macOS)
	// Sparkle auto-updater, present only in the direct-download (.dmg) build.
	@StateObject private var updater = SparkleUpdaterController()
	#endif

	init() {
		let invitations = ExternalInvitationController()
		_externalInvitations = StateObject(wrappedValue: invitations)
		_session = StateObject(wrappedValue: AppSession(
			dependencies: makeAppDependencies(externalInvitations: invitations)
		))
	}

	var body: some Scene {
		#if os(macOS)
		// A single-instance `Window` (not `WindowGroup`): the app must never open a
		// second window. `Window` also frees ⌘N for Send Files.
		Window(Text(verbatim: "VniDrop"), id: mainWindowId) {
			RootView(session: session)
				.ignoresSafeArea()
				// Set here, not inside RootView: its GeometryReader hides a minimum
				// from the window, and three columns clip below this size.
				.frame(minWidth: 900, minHeight: 600)
				.onOpenURL(perform: openInvitation)
		}
		.defaultSize(width: 1100, height: 720)
		.windowResizability(.contentMinSize)
		.commands {
			TransferCommands(session: session)
			#if DIRECT_DISTRIBUTION
			UpdatesCommands(controller: updater)
			#endif
		}

		Settings {
			SettingsWindow(session: session)
		}
		#else
		WindowGroup(id: mainWindowId) {
			RootView(session: session)
				.ignoresSafeArea()
				.onOpenURL(perform: openInvitation)
		}
		#endif
	}

	private func openInvitation(_ url: URL) {
		Task { await externalInvitations.openInvitation(from: url) }
	}
}

#if os(macOS)
/// File menu: the two primary actions, so they are discoverable and reachable by
/// keyboard and accessibility, mirroring the window toolbar.
private struct TransferCommands: Commands {
	let session: AppSession

	var body: some Commands {
		CommandGroup(replacing: .newItem) {
			Button(String(localized: L10n.Button.sendFiles)) { session.startSending(.files) }
				.keyboardShortcut("n")
			Button(String(localized: L10n.Button.sendFolder)) { session.startSending(.folder) }
				.keyboardShortcut("n", modifiers: [.command, .shift])
			Button(String(localized: L10n.Button.openInvitation), action: session.startReceiving)
				.keyboardShortcut("o")
		}
	}
}

/// The standard macOS Settings window (⌘,), sharing the main window's models.
private struct SettingsWindow: View {
	let session: AppSession
	@ObservedObject private var appModel: AppModel
	@Environment(\.controlActiveState) private var controlActiveState

	init(session: AppSession) {
		self.session = session
		appModel = session.appModel
	}

	var body: some View {
		SettingsScreen(model: session.settingsModel, receiveModel: session.receiveModel, windowClass: .desktop)
			.frame(minWidth: 560, idealWidth: 640, minHeight: 480, idealHeight: 560)
			.overlay {
				if appModel.isSettingsWindowKey {
					SnackbarHost(controller: session.graph.messages)
				}
			}
			// Settings asks for the receive folder; present the picker from this
			// window, where the request was made.
			.platformPickers(settingsModel: session.settingsModel)
			.appTheme(appModel.themeMode)
			.onChange(of: controlActiveState, initial: true) { _, state in
				appModel.isSettingsWindowKey = state == .key
			}
			.onDisappear { appModel.isSettingsWindowKey = false }
	}
}
#endif
