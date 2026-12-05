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
						.tag(destination)
				}
			}
			.safeAreaInset(edge: .bottom, spacing: 0) {
				SettingsLink {
					HStack(spacing: 8) {
						Label(String(localized: L10n.Menu.settingsEllipsis), systemSymbol: .gearshape)
						Spacer(minLength: 0)
						Text(verbatim: "⌘,").font(.caption).foregroundStyle(.tertiary)
					}
					.foregroundStyle(.secondary)
					.padding(.horizontal, 8)
					.frame(height: 30)
					.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.padding(10)
			}
			.navigationSplitViewColumnWidth(min: 190, ideal: 212, max: 280)
		} content: {
			screen(for: appModel.destination, windowClass: windowClass, column: .list)
				.navigationSplitViewColumnWidth(min: 280, ideal: 330, max: 420)
		} detail: {
			screen(for: appModel.destination, windowClass: windowClass, column: .detail)
				.toolbar {
					// On every page, as Send and Receive are the window's two actions.
					ToolbarItem(placement: .primaryAction) {
						Button(action: session.startReceiving) {
							Label(String(localized: L10n.Button.receive), systemSymbol: .arrowDownToLine)
								.labelStyle(.titleAndIcon)
						}
					}
					ToolbarItem(placement: .primaryAction) {
						Button { session.startSending(.files) } label: {
							Label(String(localized: L10n.Nav.send), systemSymbol: .arrowUpToLine)
								.labelStyle(.titleAndIcon)
						}
						.glassProminentButtonStyle()
					}
				}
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
		.tabBarMinimizeBehavior(.onScrollDown)
		.modifier(LiveTransferAccessory(
			sendModel: sendModel,
			receiveModel: receiveModel,
			savedDevices: savedDevicesModel.state.savedDevices,
			onOpen: openLiveTransfer
		))
		#endif
	}

	#if os(iOS)
	private func openLiveTransfer(_ transfer: Transfer) {
		appModel.selectDestination(.transfers)
		switch transfer.direction {
		case .send:
			receiveModel.closeTransferDetails()
			sendModel.openTransfer(transfer.transferId)
		case .receive:
			sendModel.closeTransferDetails()
			receiveModel.openTransfer(transfer.transferId)
		}
	}
	#endif

	#if os(macOS)
	/// Transfers counts what is running; Devices counts decisions waiting here.
	private func badge(for destination: AppDestination) -> Int {
		switch destination {
		case .transfers: return sendModel.coreState.transfers.filter { $0.status.isActive }.count
		case .savedDevices: return savedDevicesModel.state.attentionCount
		case .settings: return 0
		}
	}

	private var sidebarBinding: Binding<AppDestination?> {
		Binding(
			get: { appModel.destination },
			set: { newValue in
				// Deferred like the iOS tab selection: the list writes it during a view update.
				Task { @MainActor in
					if let newValue { appModel.selectDestination(newValue) }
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
	private func screen(for destination: AppDestination, windowClass: WindowClass, column: SplitColumn = .whole) -> some View {
		switch destination {
		case .transfers:
			TransfersScreen(
				sendModel: sendModel,
				receiveModel: receiveModel,
				windowClass: windowClass,
				savedDevicesModel: savedDevicesModel,
				onSend: { session.startSending($0) },
				onSendToDevice: { session.startSending(toDevice: $0) },
				onReceive: session.startReceiving,
				column: column
			)
		case .savedDevices:
			SavedDevicesScreen(model: savedDevicesModel, windowClass: windowClass, column: column)
		case .settings:
			SettingsScreen(model: settingsModel, receiveModel: receiveModel, windowClass: windowClass)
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

#if os(iOS)
/// The transfer whose bytes are moving, above the tab bar on every tab. It is
/// there only while something downloads, and opens that transfer when tapped.
private struct LiveTransferAccessory: ViewModifier {
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	let savedDevices: [SavedDeviceModel]
	let onOpen: (Transfer) -> Void

	private var live: (Transfer, TransferPresentation)? {
		for transfer in sendModel.coreState.transfers where transfer.status.isActive {
			let presentation = TransferPresenter.present(
				transfer, sendModel: sendModel, receiveModel: receiveModel, savedDevices: savedDevices
			)
			if presentation.fraction != nil { return (transfer, presentation) }
		}
		return nil
	}

	func body(content: Content) -> some View {
		if #available(iOS 26.1, *) {
			let live = live
			content.tabViewBottomAccessory(isEnabled: live != nil) {
				if let (transfer, presentation) = live {
					LiveTransferBar(presentation: presentation) { onOpen(transfer) }
				}
			}
		} else {
			content
		}
	}
}

private struct LiveTransferBar: View {
	@Environment(\.vniColors) private var colors
	let presentation: TransferPresentation
	let onTap: () -> Void

	var body: some View {
		Button(action: onTap) {
			HStack(spacing: 12) {
				VStack(alignment: .leading, spacing: 1) {
					Text(presentation.title)
						.font(.subheadline.weight(.semibold))
						.lineLimit(1)
					Text(presentation.statusWithPercent)
						.font(.caption)
						.foregroundStyle(.secondary)
						.contentTransition(.numericText())
						.lineLimit(1)
				}
				Spacer(minLength: 8)
				ZStack {
					Circle().stroke(colors.accent.opacity(0.2), lineWidth: 3)
					Circle()
						.trim(from: 0, to: presentation.fraction ?? 0)
						.stroke(colors.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
						.rotationEffect(.degrees(-90))
				}
				.frame(width: 22, height: 22)
				.animation(.smooth, value: presentation.fraction)
			}
			.padding(.horizontal, 16)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityElement(children: .combine)
	}
}
#endif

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
			// An unreachable secret store looks like the generic error state but
			// must not offer its retry: the store is gone, not busy, so retrying
			// only re-runs the call that just failed. Reinstalling is the actual
			// remedy, so say that instead of implying the user can wait it out.
			} else if recovery == .secureStorageUnavailable {
				StartupStateView(
					symbol: .lockSlashFill,
					title: String(localized: L10n.App.secureStorageUnavailableTitle),
					message: String(localized: L10n.App.secureStorageUnavailableMessage),
					detail: detail
				) {
					EmptyView()
				}
			} else if let error {
				// Not "Starting…": startup has stopped, and saying otherwise
				// while showing an error contradicts itself.
				StartupStateView(
					symbol: .exclamationmarkTriangleFill,
					title: String(localized: L10n.Startup.failedTitle),
					message: error.resolved(),
					detail: detail
				) {
					Button(String(localized: L10n.Button.retry), action: onRetry)
						.prominentButtonStyle()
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
