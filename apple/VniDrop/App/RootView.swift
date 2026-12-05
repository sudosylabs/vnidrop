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

	var body: some View {
		GeometryReader { proxy in
			let windowClass = windowClassFor(width: proxy.size.width)
			ZStack {
				navigation(windowClass: windowClass)
					// Not on the root: that view already carries the Settings
					// `.fileImporter`, and two on one view shadow each other.
					.newTransferPicker(model: sendModel)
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
				ApprovalLayer(
					approvals: graph.approvalCoordinator,
					sendModel: sendModel
				)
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
						recovery: appModel.startupRecovery,
						isResettingIdentity: appModel.isResettingIdentity,
						onResetIdentity: {
							Task { await appModel.resetUnrecoverableIdentity() }
						}
					)
				}
			}
			.animation(.easeInOut(duration: 0.25), value: sendModel.coreState.isInitialized)
			.appTheme(appModel.themeMode)
		}
		#if os(iOS)
		// macOS asks for the folder from the Settings window instead (see
		// `SettingsWindow`), so the picker presents where it was requested.
		.platformPickers(settingsModel: settingsModel)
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

	/// iOS: a tab bar that becomes a sidebar on iPad. macOS: a source-list sidebar,
	/// so each screen's toolbar lives in the detail column; Settings is its own scene.
	@ViewBuilder
	private func navigation(windowClass: WindowClass) -> some View {
		#if os(macOS)
		NavigationSplitView {
			List(selection: sidebarBinding) {
				ForEach(AppDestination.navigationCases) { destination in
					Label(String(localized: destination.labelKey), systemSymbol: destination.systemSymbol)
						.badge(badge(for: destination))
						.tag(SidebarItem.destination(destination))
				}
				if !savedDevicesModel.state.savedDevices.isEmpty {
					Section {
						ForEach(savedDevicesModel.state.savedDevices) { device in
							Label(device.displayName, systemSymbol: .macbookAndIphone)
								.tag(SidebarItem.device(device.endpointId))
						}
					} header: {
						Text(String(localized: L10n.Saved.devicesListTitle))
					}
				}
			}
			.navigationSplitViewColumnWidth(min: 200, ideal: 228, max: 300)
		} detail: {
			screen(for: appModel.destination, windowClass: windowClass)
		}
		#else
		TabView(selection: destinationBinding) {
			ForEach(AppDestination.navigationCases) { destination in
				Tab(value: destination) {
					screen(for: destination, windowClass: windowClass)
				} label: {
					Label(String(localized: destination.labelKey), systemSymbol: destination.systemSymbol)
				}
				.badge(destination == .savedDevices ? savedDevicesModel.state.attentionCount : 0)
			}
		}
		.tabViewStyle(.sidebarAdaptable)
		#endif
	}

	#if os(macOS)
	/// A sidebar row: one of the app's places, or a saved device listed under them.
	private enum SidebarItem: Hashable {
		case destination(AppDestination)
		case device(String)
	}

	/// Transfers counts what is running; Devices counts decisions waiting here.
	private func badge(for destination: AppDestination) -> Int {
		switch destination {
		case .transfers: return sendModel.coreState.transfers.filter { $0.status.isActive }.count
		case .savedDevices: return savedDevicesModel.state.attentionCount
		case .settings: return 0
		}
	}

	private var sidebarBinding: Binding<SidebarItem?> {
		Binding(
			get: {
				if appModel.destination == .savedDevices, let peerId = savedDevicesModel.state.selectedPeerId {
					return .device(peerId)
				}
				return .destination(appModel.destination)
			},
			set: { newValue in
				Task { @MainActor in
					switch newValue {
					case .destination(let destination):
						if destination == .savedDevices { savedDevicesModel.closeDevice() }
						appModel.selectDestination(destination)
					case .device(let peerId):
						savedDevicesModel.openDevice(peerId)
						appModel.selectDestination(.savedDevices)
					case nil:
						break
					}
				}
			}
		)
	}
	#else
	private var destinationBinding: Binding<AppDestination> {
		// Defer the write out of the current view-update cycle: TabView reconciles
		// its selection synchronously during body evaluation, and mutating the
		// published `destination` there triggers a "publishing within view
		// updates" warning.
		Binding(get: { appModel.destination }, set: { newValue in
			Task { @MainActor in appModel.selectDestination(newValue) }
		})
	}
	#endif

	@ViewBuilder
	private func screen(for destination: AppDestination, windowClass: WindowClass) -> some View {
		switch destination {
		case .transfers:
			TransfersScreen(
				sendModel: sendModel,
				receiveModel: receiveModel,
				windowClass: windowClass,
				savedDevicesModel: savedDevicesModel,
				onSend: { session.startSending($0) },
				onSendToDevice: { session.startSending(toDevice: $0) },
				onReceive: session.startReceiving
			)
		case .savedDevices:
			SavedDevicesScreen(model: savedDevicesModel, windowClass: windowClass)
		case .settings:
			SettingsScreen(model: settingsModel, windowClass: windowClass)
		}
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

	/// Drives the approval sheet; toggled from the pending-approval `onChange` so the
	/// presentation can be deferred until the Share/QR sheet has dismissed on macOS.
	@State private var showApproval = false

	/// macOS-only: an approval arrived while a share/QR sheet was still up. We close
	/// that sheet and present the approval once its dismissal completes (see
	/// `sendModel.shareSheetsDismissed`), since macOS drops a sheet shown mid-dismissal.
	@State private var approvalAwaitingSheetDismiss = false

	var body: some View {
		ApprovalModalHost(
			isPresented: $showApproval,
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
			let wasShowingSheet = sendModel.state.isInviteOpen
				|| sendModel.state.shareTargetId != nil
			sendModel.dismissShareSheets()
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
				VStack(spacing: 18) {
					Image(systemSymbol: .exclamationmarkTriangleFill)
						.font(.system(size: 44))
						.foregroundStyle(.orange)
					Text(String(localized: L10n.App.identityResetTitle))
						.font(.title2.bold())
					Text(String(localized: L10n.App.identityResetMessage))
						.multilineTextAlignment(.center)
						.foregroundStyle(.secondary)
						.frame(maxWidth: 420)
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
				.padding(32)
			// An unreachable secret store looks like the generic error state but
			// must not offer its retry: the store is gone, not busy, so retrying
			// only re-runs the call that just failed. Reinstalling is the actual
			// remedy, so say that instead of implying the user can wait it out.
			} else if recovery == .secureStorageUnavailable {
				VStack(spacing: 18) {
					Image(systemSymbol: .lockSlashFill)
						.font(.system(size: 44))
						.foregroundStyle(.orange)
					Text(String(localized: L10n.App.secureStorageUnavailableTitle))
						.font(.title2.bold())
					Text(String(localized: L10n.App.secureStorageUnavailableMessage))
						.multilineTextAlignment(.center)
						.foregroundStyle(.secondary)
						.frame(maxWidth: 420)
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
						.frame(maxWidth: 420, maxHeight: 180)
						.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
					}
				}
				.padding(32)
			} else if let error {
				VStack(spacing: 16) {
					Image(systemSymbol: .exclamationmarkTriangleFill)
						.font(.system(size: 34))
						.foregroundStyle(.orange)
					// Not "Starting…": startup has stopped, and saying otherwise
					// while showing an error contradicts itself.
					Text(String(localized: L10n.Error.initialization))
						.font(.headline)
						.multilineTextAlignment(.center)
					Text(error.resolved())
						.font(.subheadline)
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
						.textSelection(.enabled)
						.frame(maxWidth: 420)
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
						.frame(maxWidth: 420, maxHeight: 180)
						.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
					}
					Button(String(localized: L10n.Button.retry), action: onRetry)
						.buttonStyle(.borderedProminent)
						.controlSize(.large)
				}
				.padding(32)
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

#if os(iOS)
import UIKit
#else
import AppKit
#endif
