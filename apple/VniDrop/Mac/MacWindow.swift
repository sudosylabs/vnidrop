#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI

/// Which step the one Mac window shows. Derived from the feature models, so a
/// menu command, the Dock menu or a notification that opens a transfer moves
/// the window too.
enum MacStep: Equatable {
	case home
	case send
	case invitation(transferId: UInt64)
	case receiveOpen
	case receiveReview
	case receiving(transferId: UInt64)
	case device(peerId: String)
	case deviceSend(peerId: String)

	@MainActor
	static func current(
		send: SendModel, receive: ReceiveModel, devices: SavedDevicesModel
	) -> MacStep {
		let receiveState = receive.state
		if receiveState.isAcquisitionOpen {
			let invitationFailed: Bool = if case .invitation = receiveState.failure?.kind { true } else { false }
			return receiveState.ticket.isEmpty || invitationFailed ? .receiveOpen : .receiveReview
		}
		if let id = receiveState.selectedTransferId,
			receive.coreState.transfers.contains(where: { $0.direction == .receive && $0.transferId == id }) {
			return .receiving(transferId: id)
		}
		if send.state.isComposerOpen { return .send }
		if let id = send.state.selectedTransferId,
			send.coreState.transfers.contains(where: { $0.direction == .send && $0.transferId == id }) {
			return .invitation(transferId: id)
		}
		if let peer = devices.state.sendTargetPeerId, !devices.state.sendFiles.isEmpty || devices.state.isCreatingSend {
			return .deviceSend(peerId: peer)
		}
		if let peer = devices.state.selectedPeerId, devices.state.device(peer) != nil { return .device(peerId: peer) }
		return .home
	}
}

/// The Mac app: one fixed 440 × 520 pt window whose steps replace each other.
/// A back chevron in the compact toolbar returns to Home.
struct MacWindow: View {
	@Environment(\.openWindow) private var openWindow
	let session: AppSession
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	@ObservedObject var savedDevicesModel: SavedDevicesModel
	@ObservedObject var settingsModel: SettingsModel
	@ObservedObject var approvals: ApprovalCoordinator

	private var step: MacStep {
		MacStep.current(send: sendModel, receive: receiveModel, devices: savedDevicesModel)
	}

	var body: some View {
		ZStack {
			stepView
				.id(stepIdentity)
				.transition(.opacity)
				// .never, not .hidden: .hidden still shows them whenever a mouse
				// is connected or the system setting says Always.
				.scrollIndicators(.never)
		}
		.frame(width: MacMetrics.contentWidth, height: MacMetrics.contentHeight, alignment: .top)
		.background(Color(nsColor: .windowBackgroundColor))
		// Regular buttons keep the label colour, as on the canvas; prominent
		// buttons and the controls that show a choice set the accent themselves.
		.tint(.primary)
		.animation(.easeInOut(duration: 0.18), value: stepIdentity)
		// Here, not on a step: the device page asks for files before its send
		// step exists, and the panel must outlive that switch.
		.savedDeviceSendPickers(model: savedDevicesModel)
		// One solid bar on every step; steps without a scroll view otherwise get
		// a different toolbar material from those with one.
		.toolbarBackground(Color(nsColor: .windowBackgroundColor), for: .windowToolbar)
		.toolbarBackgroundVisibility(.visible, for: .windowToolbar)
		.navigationTitle(Text(title))
		.toolbar(removing: step == .home ? .title : nil)
		.toolbar {
			// Home's clock also keeps a toolbar on Home, so the window is the same
			// height on every step.
			if step == .home {
				ToolbarItem(placement: .primaryAction) {
					Button { openWindow(id: macHistoryWindowId) } label: {
						Label(String(localized: L10n.Receive.historyTitle), systemSymbol: .clock)
					}
					.help(String(localized: L10n.Receive.historyTitle))
				}
			} else {
				ToolbarItem(placement: .navigation) {
					Button(action: goBack) {
						Label(String(localized: L10n.Button.back), systemSymbol: .chevronBackward)
					}
					.help(String(localized: L10n.Button.back))
					.disabled(!canGoBack)
				}
			}
		}
	}

	@ViewBuilder
	private var stepView: some View {
		switch step {
		case .home:
			MacHomeView(
				session: session, sendModel: sendModel, receiveModel: receiveModel,
				savedDevicesModel: savedDevicesModel
			)
		case .send:
			MacSendReviewView(model: sendModel)
		case .invitation(let id):
			MacInvitationView(model: sendModel, approvals: approvals, transferId: id)
		case .receiveOpen:
			MacReceiveOpenView(model: receiveModel)
		case .receiveReview:
			MacReceiveReviewView(model: receiveModel, settingsModel: settingsModel, savedDevices: savedDevicesModel.state.savedDevices)
		case .receiving(let id):
			MacReceivingView(model: receiveModel, savedDevices: savedDevicesModel.state.savedDevices, transferId: id)
		case .device(let peerId):
			MacDeviceView(model: savedDevicesModel, peerId: peerId)
		case .deviceSend(let peerId):
			MacDeviceSendView(model: savedDevicesModel, peerId: peerId)
		}
	}

	/// The receiving and done screens are one identity, so the bar does not
	/// flash when the transfer finishes.
	private var stepIdentity: String {
		switch step {
		case .home: "home"
		case .send: "send"
		case .invitation(let id): "invitation-\(id)"
		case .receiveOpen: "receive-open"
		case .receiveReview: "receive-review"
		case .receiving(let id): "receiving-\(id)"
		case .device(let peer): "device-\(peer)"
		case .deviceSend(let peer): "device-send-\(peer)"
		}
	}

	private var title: String {
		switch step {
		case .home: return "VniDrop"
		case .send, .deviceSend: return String(localized: L10n.Send.title)
		case .invitation: return String(localized: L10n.Linux.invitation)
		case .receiveOpen, .receiveReview: return String(localized: L10n.Receive.title)
		case .receiving(let id):
			let done = receiveModel.coreState.transfers.contains {
				$0.direction == .receive && $0.transferId == id && $0.status == .done
			}
			return String(localized: done ? L10n.Common.done : L10n.Status.receiving)
		case .device(let peer):
			return savedDevicesModel.state.device(peer)?.displayName ?? String(localized: L10n.Saved.devicesUnnamed)
		}
	}

	/// A running receive or an invitation being created can't be backed out of;
	/// Cancel on the step handles those.
	private var canGoBack: Bool {
		switch step {
		case .send: return !sendModel.state.isSharing
		case .receiving: return !receiveModel.state.isReceiving
		case .receiveReview, .receiveOpen: return !receiveModel.state.isReceiving
		case .deviceSend: return !savedDevicesModel.state.isCreatingSend
		default: return true
		}
	}

	private func goBack() {
		switch step {
		case .home: break
		case .send: sendModel.dismissComposer()
		case .invitation: sendModel.closeTransferDetails()
		case .receiveOpen, .receiveReview: receiveModel.dismissAcquisition()
		case .receiving: receiveModel.closeTransferDetails()
		case .device: savedDevicesModel.closeDevice()
		case .deviceSend: savedDevicesModel.closeSend()
		}
	}
}
#endif
