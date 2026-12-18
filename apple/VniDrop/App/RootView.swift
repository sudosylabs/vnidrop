import SFSafeSymbols
import SwiftUI

/// Main-window root. Wires the adaptive shell, snackbar host and approval modal
/// to the models owned by `AppSession`.
struct RootView: View {
	let session: AppSession
	@ObservedObject private var appModel: AppModel
	@ObservedObject private var sendModel: SendModel
	@ObservedObject private var receiveModel: ReceiveModel
	@ObservedObject private var settingsModel: SettingsModel
	@State private var showsStartupNetworkSettings = false
	@ObservedObject private var savedDevicesModel: SavedDevicesModel

	@Environment(\.scenePhase) private var scenePhase

	init(session: AppSession) {
		self.session = session
		appModel = session.appModel
		sendModel = session.sendModel
		receiveModel = session.receiveModel
		settingsModel = session.settingsModel
		savedDevicesModel = session.savedDevicesModel
	}

	private var graph: AppGraph { session.graph }

	/// The Mac invitation on screen answers its own requests inline, so the
	/// modal is only for requests that arrive while another step is up.
	private var inlineApprovalTransferId: UInt64? {
		#if os(macOS)
		if case .invitation(let id) = MacStep.current(send: sendModel, receive: receiveModel, devices: savedDevicesModel) {
			return id
		}
		#endif
		return nil
	}

	var body: some View {
		GeometryReader { proxy in
			let windowClass = windowClassFor(width: proxy.size.width)
			ZStack {
				navigation(windowClass: windowClass)
					#if os(macOS)
					.newTransferPicker(model: sendModel)
					#endif
					// Hosted at the root so a pairing request or targeted offer is
					// answerable from any tab, and suppressed while a transfer approval
					// is up so two blocking decisions never stack.
					.savedDevicePrompts(
						model: savedDevicesModel,
						suppressed: graph.approvalCoordinator.state.current != nil
					)
				// Observe the coordinator/messages from the *persisted* `graph`
				// StateObject. Deriving them in `init` bound the view to a throwaway
				// AppGraph rebuilt on every re-init, whose coordinator never receives
				// core events — so the approval modal never appeared.
				#if os(macOS)
				ApprovalLayer(
					approvals: graph.approvalCoordinator,
					sendModel: sendModel,
					inlineTransferId: inlineApprovalTransferId
				)
				#endif
				// Top-most so the toast is never covered by the approval overlay's
				// full-bleed clear layer. Observes the live `graph.messages` directly.
				if !appModel.isSettingsWindowKey {
					SnackbarHost(controller: graph.messages)
				}
			}
			.overlay {
				// A small, unobtrusive indicator while the core finishes its async
				// startup — otherwise the lists look empty and the app feels stalled.
				if !sendModel.coreState.isInitialized {
					CoreStartingOverlay(
						error: appModel.startupError,
						detail: appModel.startupErrorDetail,
						onRetry: appModel.retryStartup,
						onNetworkSettings: appModel.startupNeedsNetworkSettings ? { showsStartupNetworkSettings = true } : nil,
						recovery: appModel.startupRecovery,
						isResettingIdentity: appModel.isResettingIdentity,
						onResetIdentity: {
							Task { await appModel.resetUnrecoverableIdentity() }
						}
					)
					.sheet(isPresented: $showsStartupNetworkSettings) {
						StartupNetworkSettingsSheet(model: settingsModel)
							.messageHost()
					}
				}
			}
			.animation(.easeInOut(duration: 0.25), value: sendModel.coreState.isInitialized)
			.appTheme(appModel.themeMode)
		}
		// Sheets read it for their own snackbar host; see `messageHost()`.
		.environmentObject(graph.messages)
		#if os(iOS)
		// macOS asks for the folder from the Settings window instead (see
		// `SettingsWindow`), so the picker presents where it was requested.
		.rootFilePicker(sendModel: sendModel, settingsModel: settingsModel)
		#endif
		.task { await consumeExternalInvitations() }
		// Launch pass; `.onChange(of: scenePhase)` doesn't fire for the initial value.
		.task {
			settingsModel.purgeUnreachableTrash()
			TemporaryInvitation.pruneStaleFiles()
		}
		.onChange(of: scenePhase) { _, phase in
			switch phase {
			case .active:
				graph.visibility.setForeground(true)
				graph.backgroundActivity.didBecomeForeground()
				settingsModel.refreshNotificationPermission()
				// Files deleted from the app's Documents while it was away land in a
				// trash the user can't reach on iOS; take them out on the way back in.
				settingsModel.purgeUnreachableTrash()
				// Reconcile against the durable snapshot: while the window was
				// unfocused/occluded (common on macOS) live events may not have
				// rendered, leaving progress/status stale.
				Task { _ = await graph.coreRepository.refresh() }
			case .background:
				graph.visibility.setForeground(false)
				// Hold the process open for iOS's grace window so an active
				// transfer can finish and notify before suspension.
				graph.backgroundActivity.didEnterBackground()
			case .inactive:
				graph.visibility.setForeground(false)
			@unknown default:
				break
			}
		}
		#if os(iOS)
		.onChange(of: scenePhase, initial: true) { _, phase in
			graph.backgroundActivity.updateForegroundIdleTimer(active: phase == .active)
		}
		#elseif os(macOS)
		// macOS keeps `scenePhase == .active` even when the app loses focus, so
		// drive foreground/background off NSApplication's active state instead —
		// otherwise notifications (only posted when unfocused) never fire.
		.onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
			graph.visibility.setForeground(false)
		}
		.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
			graph.visibility.setForeground(true)
			settingsModel.refreshNotificationPermission()
			Task { _ = await graph.coreRepository.refresh() }
		}
		#endif
	}

	/// iOS: one navigation stack with sheets (`PhoneRoot`). macOS: one fixed window
	/// whose steps replace each other (`MacWindow`); Settings is its own scene.
	@ViewBuilder
	private func navigation(windowClass: WindowClass) -> some View {
		#if os(macOS)
		MacWindow(
			session: session,
			sendModel: sendModel,
			receiveModel: receiveModel,
			savedDevicesModel: savedDevicesModel,
			settingsModel: settingsModel,
			approvals: graph.approvalCoordinator
		)
		#else
		PhoneRoot(
			session: session,
			sendModel: sendModel,
			receiveModel: receiveModel,
			savedDevicesModel: savedDevicesModel,
			settingsModel: settingsModel,
			approvals: graph.approvalCoordinator
		)
		#endif
	}



	private func consumeExternalInvitations() async {
		let controller = graph.dependencies.externalInvitations
		let (observer, changes) = controller.observePendingInvitations()
		defer { controller.stopObserving(observer) }
		for await _ in changes {
			while let invitation = controller.nextInvitation {
				appModel.selectDestination(.transfers)
				if case .success = invitation.result {
					guard await receiveModel.waitUntilReadyForExternalInvitation() else { return }
				}
				guard !Task.isCancelled else { return }
				guard let delivery = controller.takeInvitation(invitation.id) else { continue }
				receiveModel.onInvitationResult(.invitationFile, delivery.result)
			}
		}
	}
}


/// Hosts the approval modal, observing the coordinator passed in from the persisted
/// `AppGraph`. Kept as a child view so the `@ObservedObject` subscription is
/// established here (in `body`) against the live instance, rather than in
/// `RootView.init` against a throwaway graph.
private struct ApprovalLayer: View {
	@ObservedObject var approvals: ApprovalCoordinator
	let sendModel: SendModel
	let inlineTransferId: UInt64?

	/// Drives the approval sheet; toggled from the pending-approval `onChange` so the
	/// presentation can be deferred until the Share/QR sheet has dismissed on macOS.
	@State private var showApproval = false

	/// macOS-only: an approval arrived while a share/QR sheet was still up. We close
	/// that sheet and present the approval once its dismissal completes (see
	/// `sendModel.shareSheetsDismissed`), since macOS drops a sheet shown mid-dismissal.
	@State private var approvalAwaitingSheetDismiss = false

	var body: some View {
		ApprovalModalHost(
			isPresented: Binding(
				get: { showApproval && approvals.state.current?.transferId != inlineTransferId },
				set: { showApproval = $0 }
			),
			state: approvals.state,
			onAccept: approvals.accept,
			onRefuse: approvals.refuse
		)
		// A pending approval is a blocking modal. Close any open share/QR sheet first
		// (the detail-view panel *or* the list-level share sheet), then present the
		// approval sheet: the approval is presented from the app root and neither
		// platform reliably stacks it over a sheet owned by the Send screen.
		.onChange(of: approvals.state.current?.id) { _, id in
			guard id != nil else {
				showApproval = false
				approvalAwaitingSheetDismiss = false
				return
			}
			let wasShowingSheet = sendModel.dismissShareSheets()
			#if os(macOS)
			// macOS silently drops a sheet presented while another is still dismissing,
			// so wait for that sheet's real dismissal completion before presenting.
			if wasShowingSheet {
				approvalAwaitingSheetDismiss = true
			} else {
				showApproval = true
			}
			#else
			_ = wasShowingSheet
			showApproval = true
			#endif
		}
		#if os(macOS)
		.onReceive(sendModel.shareSheetsDismissed) { _ in
			guard approvalAwaitingSheetDismiss else { return }
			approvalAwaitingSheetDismiss = false
			if approvals.state.current != nil { showApproval = true }
		}
		#endif
	}
}

/// A full-window cover shown while the core is starting — or, when startup fails,
/// the reason and a retry. This overlay sits above the snackbar host, so a failure
/// reported only through a toast would be invisible behind it and the app would
/// look like it was loading forever.
private struct CoreStartingOverlay: View {
	let error: UiText?
	/// Debug builds only; nil in Release.
	let detail: String?
	let onRetry: () -> Void
	/// Set when an unreachable strict relay stopped startup.
	let onNetworkSettings: (() -> Void)?
	let recovery: AppStartupRecovery?
	let isResettingIdentity: Bool
	let onResetIdentity: () -> Void
	@State private var confirmsIdentityReset = false

	var body: some View {
		ZStack {
			backgroundColor.ignoresSafeArea()
			// A repairable identity comes first: it is the one failure the user can
			// actually act on, and its own copy explains the consequences.
			if recovery == .identityUnrecoverable {
				StartupStateView(
					symbol: .exclamationmarkTriangleFill,
					title: String(localized: L10n.App.identityResetTitle),
					message: String(localized: L10n.App.identityResetMessage),
					detail: nil
				) {
					Button(role: .destructive) {
						confirmsIdentityReset = true
					} label: {
						if isResettingIdentity {
							ProgressView()
						} else {
							Text(String(localized: L10n.App.identityResetAction))
						}
					}
					.buttonStyle(.borderedProminent)
					.disabled(isResettingIdentity)
				}
			// An unreachable secret store is often temporary (a locked device, a
			// busy keychain service), so Retry comes first. Reinstalling is only the
			// last resort the message names, because it makes this a new device.
			} else if recovery == .secureStorageUnavailable {
				StartupStateView(
					symbol: .lockSlashFill,
					title: String(localized: L10n.App.secureStorageUnavailableTitle),
					message: String(localized: L10n.App.secureStorageUnavailableMessage),
					detail: detail
				) {
					Button(String(localized: L10n.Button.retry), action: onRetry)
						.prominentButtonStyle()
				}
			} else if let error {
				// Not "Starting…": startup has stopped, and saying otherwise
				// while showing an error contradicts itself.
				StartupStateView(
					symbol: onNetworkSettings == nil ? .exclamationmarkTriangleFill : .wifiExclamationmark,
					title: String(localized: L10n.Startup.failedTitle),
					// Strict mode can explain the failure but does not prove it: keep the real error first.
					message: onNetworkSettings == nil
						? error.resolved()
						: error.resolved() + " " + String(localized: L10n.Startup.strictRelayBody),
					detail: detail
				) {
					VStack(spacing: 10) {
						Button(String(localized: L10n.Button.retry), action: onRetry)
							.prominentButtonStyle()
						if let onNetworkSettings {
							Button(String(localized: L10n.Linux.networkSettingsEllipsis), action: onNetworkSettings)
						}
					}
				}
			} else {
				VStack(spacing: 16) {
					ProgressView().controlSize(.large)
					Text(String(localized: L10n.App.starting))
						.font(.headline)
						.foregroundStyle(.secondary)
				}
			}
		}
		.transition(.opacity)
		.alert(
			String(localized: L10n.App.identityResetTitle),
			isPresented: $confirmsIdentityReset
		) {
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
			Button(String(localized: L10n.App.identityResetAction), role: .destructive) {
				onResetIdentity()
			}
		} message: {
			Text(String(localized: L10n.App.identityResetConfirmation))
		}
		.accessibilityElement(children: .combine)
		.accessibilityLabel(Text(accessibilityLabel))
	}

	/// Mirrors the four visual states, so VoiceOver never announces "Starting…"
	/// over a screen that has actually stopped and is asking for a decision.
	private var accessibilityLabel: String {
		if recovery == .identityUnrecoverable {
			return String(localized: L10n.App.identityResetTitle)
		}
		if recovery == .secureStorageUnavailable {
			return String(localized: L10n.App.secureStorageUnavailableTitle)
		}
		return error?.resolved() ?? String(localized: L10n.App.starting)
	}

	private var backgroundColor: Color {
		#if os(iOS)
		Color(uiColor: .systemBackground)
		#else
		Color(nsColor: .windowBackgroundColor)
		#endif
	}
}

/// The Network settings, reachable while startup is stopped by an unreachable strict relay.
/// Applying another configuration restarts the core with it; on success the startup page,
/// and this sheet with it, goes away.
private struct StartupNetworkSettingsSheet: View {
	@ObservedObject var model: SettingsModel
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		NavigationStack {
			Form { NetworkSettings(model: model) }
				.formStyle(.grouped)
				.navigationTitle(String(localized: L10n.Settings.networkTitle))
				.toolbar {
					ToolbarItem(placement: .cancellationAction) {
						Button(String(localized: L10n.Button.cancel)) { dismiss() }
					}
				}
		}
		#if os(macOS)
		.frame(minWidth: 460, minHeight: 420)
		#endif
	}
}

/// One stopped-startup state: a warning tile, a title, what to do, and the
/// action that state allows.
private struct StartupStateView<Actions: View>: View {
	let symbol: SFSymbol
	let title: String
	let message: String
	let detail: String?
	@ViewBuilder let actions: Actions

	var body: some View {
		VStack(spacing: 14) {
			StatusTile(symbol: symbol, tone: .warning, size: 64)
			Text(title)
				.font(.title2.bold())
				.multilineTextAlignment(.center)
			Text(message)
				.multilineTextAlignment(.center)
				.foregroundStyle(.secondary)
				.textSelection(.enabled)
				.fixedSize(horizontal: false, vertical: true)
			if let detail {
				ScrollView {
					Text(detail)
						.font(.caption.monospaced())
						.foregroundStyle(.secondary)
						.textSelection(.enabled)
						.multilineTextAlignment(.leading)
						.frame(maxWidth: .infinity, alignment: .leading)
						.padding(10)
				}
				.frame(maxHeight: 180)
				.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
			}
			actions
				.controlSize(.large)
				.padding(.top, 6)
		}
		.frame(maxWidth: 420)
		.padding(32)
	}
}

#if os(iOS)
import UIKit
#else
import AppKit
#endif
