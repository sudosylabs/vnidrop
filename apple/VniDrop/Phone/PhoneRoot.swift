#if os(iOS)
import SFSafeSymbols
import SwiftUI

/// The sheet the phone shows over Home. Derived from the feature models, so a
/// notification, a Live Activity or an opened invitation file brings up the
/// right one.
enum PhoneSheet: String, Identifiable {
	case send
	case receive
	case settings

	var id: String { rawValue }

	@MainActor
	static func current(send: SendModel, receive: ReceiveModel, showsSettings: Bool) -> PhoneSheet? {
		let receiveState = receive.state
		// Before an invitation is read, the camera or the file picker is up and
		// no sheet is.
		if receiveState.isAcquisitionOpen, !receiveState.ticket.isEmpty || receiveState.failure != nil { return .receive }
		if let id = receiveState.selectedTransferId,
			receive.coreState.transfers.contains(where: { $0.direction == .receive && $0.transferId == id }) {
			return .receive
		}
		if send.state.isComposerOpen { return .send }
		if let id = send.state.selectedTransferId,
			send.coreState.transfers.contains(where: { $0.direction == .send && $0.transferId == id }) {
			return .send
		}
		return showsSettings ? .settings : nil
	}
}

extension EnvironmentValues {
	/// Where a saved device row registers itself, so its page zooms out of it.
	@Entry var phoneZoomNamespace: Namespace.ID?
}

extension View {
	/// The row a pushed page zooms out of, when there is a namespace to join.
	@ViewBuilder
	func zoomSource(id: String, in namespace: Namespace.ID?) -> some View {
		if let namespace {
			matchedTransitionSource(id: id, in: namespace)
		} else {
			self
		}
	}
}

/// Pushed pages on Home's stack.
enum PhoneRoute: Hashable {
	case device(String)
	case allDevices
	case history

	/// The device page Home pushes when a device becomes selected, if any. Settings
	/// pushes its own device page, which selects the device too: pushing it on Home
	/// as well opened it a second time behind the sheet.
	static func deviceToPush(selected peer: String?, path: [PhoneRoute], showsSettings: Bool) -> PhoneRoute? {
		guard let peer, !showsSettings, !path.contains(.device(peer)) else { return nil }
		return .device(peer)
	}
}

/// The phone app: one navigation stack, no tab bar. Send, Receive and Settings
/// open as sheets; the camera opens full screen.
struct PhoneRoot: View {
	let session: AppSession
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	@ObservedObject var savedDevicesModel: SavedDevicesModel
	@ObservedObject var settingsModel: SettingsModel
	@ObservedObject var approvals: ApprovalCoordinator

	@Namespace private var zoom
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@State private var path: [PhoneRoute] = []
	@State private var showsSettings = false
	@State private var actions: ReceiveInvitationActions = makeReceiveInvitationActions()

	private var sheet: PhoneSheet? {
		PhoneSheet.current(send: sendModel, receive: receiveModel, showsSettings: showsSettings)
	}

	var body: some View {
		NavigationStack(path: $path) {
			PhoneHomeView(
				onSend: { session.startSending($0) }, sendModel: sendModel, receiveModel: receiveModel,
				savedDevicesModel: savedDevicesModel,
				onReceive: startReceiving,
				onSettings: { showsSettings = true }
			)
			.navigationDestination(for: PhoneRoute.self) { route in
				switch route {
				case .device(let peerId):
					// Zooms out of its row; Reduce Motion keeps the plain push.
					PhoneDeviceView(model: savedDevicesModel, peerId: peerId)
						.zoomTransition(from: reduceMotion ? nil : peerId, in: zoom)
				case .allDevices: PhoneAllDevicesView(model: savedDevicesModel)
				case .history:
					PhoneHistoryView(
						sendModel: sendModel, receiveModel: receiveModel,
						savedDevices: savedDevicesModel.state.savedDevices
					)
				}
			}
		}
		.environment(\.phoneZoomNamespace, zoom)
		.readableListWidth()
		.sheet(item: sheetBinding) { sheet in
			Group {
				switch sheet {
				case .send:
					PhoneSendSheet(model: sendModel, approvals: approvals)
				case .receive:
					PhoneReceiveSheet(
						model: receiveModel, settingsModel: settingsModel,
						savedDevices: savedDevicesModel.state.savedDevices,
						onScanAgain: startReceiving
					)
				case .settings:
					PhoneSettingsView(
						model: settingsModel, receiveModel: receiveModel, savedDevicesModel: savedDevicesModel,
						onDone: { showsSettings = false }
					)
				}
			}
			.phoneApprovalAlert(approvals: approvals, sendModel: sendModel)
			.messageHost()
		}
		.phoneApprovalAlert(approvals: approvals, sendModel: sendModel, isActive: sheet == nil)
		.onChange(of: savedDevicesModel.state.selectedPeerId) { _, peer in
			// A notification or a Live Activity opens a device through the model.
			if let route = PhoneRoute.deviceToPush(selected: peer, path: path, showsSettings: showsSettings) {
				path.append(route)
			}
		}
		.onChange(of: path) { _, newPath in
			if !newPath.contains(where: { if case .device = $0 { true } else { false } }) {
				savedDevicesModel.closeDevice()
			}
		}
	}

	private var sheetBinding: Binding<PhoneSheet?> {
		Binding(get: { sheet }, set: { newValue in
			guard newValue == nil, let current = sheet else { return }
			switch current {
			case .send:
				if sendModel.state.isComposerOpen { sendModel.dismissComposer() } else { sendModel.closeTransferDetails() }
			case .receive:
				// Swiping down hides the sheet, not a running transfer.
				if receiveModel.state.isAcquisitionOpen { receiveModel.dismissAcquisition() }
				receiveModel.closeTransferDetails()
			case .settings:
				showsSettings = false
			}
		})
	}

	/// Receive opens the camera straight away, or the file picker when there is
	/// no camera; a receive already running opens its sheet instead.
	private func startReceiving() {
		receiveModel.dismissAcquisition()
		receiveModel.openAcquisition()
		guard receiveModel.state.isAcquisitionOpen else { return }
		// Without a camera (the Simulator, or one in use elsewhere) the file is
		// the only route, so go straight to it.
		guard actions.qrAvailability == .available else { return pickInvitation() }
		actions.scanQrCode(onOpenFile: pickInvitation) { result in
			handle(.qrCode, result)
		}
	}

	private func pickInvitation() {
		actions.pickInvitation { result in handle(.invitationFile, result) }
	}

	private func handle(_ method: ReceiveMethod, _ result: Result<String, Error>) {
		if case .failure(let error) = result, error.isUserCancellation {
			receiveModel.dismissAcquisition()
			return
		}
		receiveModel.onInvitationResult(method, result)
	}
}

// MARK: - Approval alert

private struct PhoneApprovalAlert: ViewModifier {
	@ObservedObject var approvals: ApprovalCoordinator
	@ObservedObject var sendModel: SendModel
	let isActive: Bool
	@Environment(\.vniColors) private var colors

	private var request: PendingApproval? { isActive ? approvals.state.current : nil }

	func body(content: Content) -> some View {
		content.tint(colors.accent).alert(
			Text(title),
			isPresented: Binding(get: { request != nil }, set: { _ in }),
			presenting: request
		) { request in
			let busy = approvals.state.respondingIds.contains(request.id)
			Button(String(localized: L10n.Button.refuse), role: .cancel) { approvals.refuse(request.id) }
				.disabled(busy)
			Button(String(localized: L10n.Button.approve)) { approvals.accept(request.id) }
				.keyboardShortcut(.defaultAction)
				.disabled(busy)
		} message: { _ in
			Text(String(localized: L10n.Ios.allowBody))
		}
		// Under our tint the system draws Approve's label black, or in the color of its own
		// fill; without one it is white. `VniDropApp` sets the fill it sits on.
		.tint(nil)
	}

	private var title: String {
		guard let request else { return "" }
		let device = request.receiverDeviceName ?? request.receiverName ?? String(localized: L10n.Approval.nearbyDevice)
		return L10n.Approval.requestBody(receiver: device, transferName: request.transferName)
	}
}

extension View {
	/// Asks to allow each waiting receiver. Attached at the root and inside each
	/// sheet, because an alert can't present from under a sheet.
	func phoneApprovalAlert(approvals: ApprovalCoordinator, sendModel: SendModel, isActive: Bool = true) -> some View {
		modifier(PhoneApprovalAlert(approvals: approvals, sendModel: sendModel, isActive: isActive))
	}
}
#endif
