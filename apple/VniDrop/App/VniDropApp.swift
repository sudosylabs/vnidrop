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
	#if os(macOS)
	@NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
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
				// from the window.
				.frame(minWidth: 760, minHeight: 520)
				.onOpenURL(perform: openInvitation)
				.modifier(DockMenuActions(delegate: appDelegate, session: session, windowId: mainWindowId))
		}
		.defaultSize(width: 1000, height: 660)
		.windowResizability(.contentMinSize)
		.commands {
			MacCommands(session: session)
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
/// Points the Dock menu at the session, reopening the window first when it was
/// closed so the picker has somewhere to appear.
private struct DockMenuActions: ViewModifier {
	let delegate: MacAppDelegate
	let session: AppSession
	let windowId: String
	@Environment(\.openWindow) private var openWindow

	func body(content: Content) -> some View {
		content.onAppear {
			delegate.sendFiles = {
				openWindow(id: windowId)
				session.startSending(.files)
			}
			delegate.openInvitation = {
				openWindow(id: windowId)
				session.startReceiving()
			}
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
			// A fixed width, as Mac Settings windows have; only the height can change.
			.frame(width: 520)
			.frame(minHeight: 420, idealHeight: 520)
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
