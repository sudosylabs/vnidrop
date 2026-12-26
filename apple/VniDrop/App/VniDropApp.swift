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
	@AppStorage(MacMenuBar.storageKey) private var showsMenuBarItem = true
	#endif

	init() {
		let invitations = ExternalInvitationController()
		_externalInvitations = StateObject(wrappedValue: invitations)
		_session = StateObject(wrappedValue: AppSession(
			dependencies: makeAppDependencies(externalInvitations: invitations)
		))
		#if os(iOS)
		// The fill of an alert's default button. The accent asset it would otherwise use is a
		// light purple in dark mode, too light for the button's white label.
		UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = UIColor {
			UIColor(($0.userInterfaceStyle == .dark ? VniDropColors.dark : .light).accentFilled)
		}
		#endif
	}

	var body: some Scene {
		#if os(macOS)
		// A single-instance `Window` (not `WindowGroup`): the app must never open a
		// second window.
		Window(Text(verbatim: "VniDrop"), id: mainWindowId) {
			RootView(session: session)
				// Set here, not inside RootView: its GeometryReader has no size of
				// its own to give the fixed window.
				.frame(width: MacMetrics.contentWidth, height: MacMetrics.contentHeight)
				.onOpenURL(perform: openInvitation)
				.modifier(DockMenuActions(delegate: appDelegate, session: session, windowId: mainWindowId))
		}
		.windowResizability(.contentSize)
		.windowToolbarStyle(.unifiedCompact)
		.commands {
			MacCommands(session: session)
			#if DIRECT_DISTRIBUTION
			UpdatesCommands(controller: updater)
			#endif
		}

		Settings {
			SettingsWindow(session: session)
		}

		MenuBarExtra(isInserted: $showsMenuBarItem) {
			MacMenuBarMenu(
				session: session, windowId: mainWindowId,
				sendModel: session.sendModel, receiveModel: session.receiveModel
			)
		} label: {
			Image(nsImage: BrandMark.menuBarImage())
				.accessibilityLabel(Text(verbatim: "VniDrop"))
		}
		.menuBarExtraStyle(.menu)

		// A Window scene is listed in the Window menu; its shortcut is ⌘Y, as History is in Safari.
		Window(Text(String(localized: L10n.Receive.historyTitle)), id: macHistoryWindowId) {
			MacHistoryView(
				sendModel: session.sendModel, receiveModel: session.receiveModel,
				savedDevicesModel: session.savedDevicesModel
			)
			.appTheme(session.appModel.themeMode)
		}
		.defaultSize(width: 400, height: 420)
		.keyboardShortcut("y", modifiers: .command)
		.restorationBehavior(.disabled)

		Window(Text(String(localized: L10n.Mac.reportProblem)), id: macReportWindowId) {
			MacReportWindow(model: session.settingsModel)
				.appTheme(session.appModel.themeMode)
		}
		.windowResizability(.contentSize)
		.restorationBehavior(.disabled)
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
/// closed so the picker has somewhere to appear, and moves the app between the
/// Dock and the menu bar as the window opens and closes.
private struct DockMenuActions: ViewModifier {
	let delegate: MacAppDelegate
	let session: AppSession
	let windowId: String
	@Environment(\.openWindow) private var openWindow

	func body(content: Content) -> some View {
		content
			.onAppear {
				NSApp.setActivationPolicy(.regular)
				delegate.sendFiles = {
					openWindow(id: windowId)
					session.startSending(.files)
				}
				delegate.openInvitation = {
					openWindow(id: windowId)
					session.startReceiving()
				}
				delegate.reopenWindow = {
					NSApp.setActivationPolicy(.regular)
					openWindow(id: windowId)
				}
				let repository = session.graph.coreRepository
				delegate.quitDecider = QuitDecider(
					readFacts: {
						guard repository.state.isInitialized else { return .noCore }
						switch await repository.runtimeObligationFacts() {
						case .success(let facts): return .read(facts)
						case .failure: return .unavailable
						}
					},
					confirm: { MacAppDelegate.confirmQuit($0) },
					close: { await session.graph.close() }
				)
			}
			// With the window closed the app lives in the menu bar only, so it
			// leaves the Dock and the app switcher until the window returns.
			.onDisappear {
				if MacMenuBar.isEnabled { NSApp.setActivationPolicy(.accessory) }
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
		MacSettingsView(
			model: session.settingsModel,
			receiveModel: session.receiveModel,
			savedDevicesModel: session.savedDevicesModel
		)
			.overlay {
				if appModel.isSettingsWindowKey {
					SnackbarHost(controller: session.graph.messages)
				}
			}
			// Settings asks for the receive folder; present the picker from this
			// window, where the request was made.
			.platformPickers(settingsModel: session.settingsModel)
			.appTheme(appModel.themeMode)
			.environmentObject(session.graph.messages)
			.onChange(of: controlActiveState, initial: true) { _, state in
				appModel.isSettingsWindowKey = state == .key
			}
			.onDisappear { appModel.isSettingsWindowKey = false }
	}
}
#endif
