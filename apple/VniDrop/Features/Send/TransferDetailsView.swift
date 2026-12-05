import SwiftUI
import SFSafeSymbols
import CoreImage.CIFilterBuiltins

/// An outgoing transfer: what it is, who is receiving it, and what happened.
/// Invite opens the QR invitation: a sheet on iOS, a popover on macOS.
struct TransferDetailsView: View {
	@ObservedObject var model: SendModel
	let transfer: Transfer
	let events: [CoreEventModel]
	@State private var showStopConfirmation = false

	private var isActiveShare: Bool {
		transfer.status == .sharing || transfer.status == .importing
	}

	private var activity: [CoreEventModel] {
		events
			.filter { $0.transferId == transfer.transferId && $0.isMeaningfulActivity }
			.sorted { $0.timestamp > $1.timestamp }
	}

	var body: some View {
		Form {
			Section { header }
			Section {
				receivers
			} header: {
				Text(String(localized: L10n.Transfer.receiversTitle))
			}
			Section {
				if activity.isEmpty {
					Text(String(localized: L10n.Transfer.noActivity)).foregroundStyle(.secondary)
				} else {
					ForEach(Array(activity.enumerated()), id: \.offset) { _, event in
						Text(String(localized: event.activityTitleKey))
					}
				}
			} header: {
				Text(String(localized: L10n.Transfer.activityTitle))
			}
			Section {
				#if os(iOS)
				if isActiveShare { stopButton }
				#endif
				Button(role: .destructive, action: model.requestDeleteTransfer) {
					Label(String(localized: L10n.Button.deleteTransfer), systemSymbol: .trash)
				}
			} footer: {
				if isActiveShare { keepOpenFooter }
			}
		}
		.formStyle(.grouped)
		.navigationTitle(Text(transfer.displayName))
		#if os(iOS)
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			if isActiveShare {
				ToolbarItem(placement: .primaryAction) {
					Button(action: model.openInvite) {
						Label(String(localized: L10n.Button.invite), systemSymbol: .qrcode)
					}
				}
			}
		}
		.sheet(isPresented: inviteBinding, onDismiss: model.shareSheetDidDismiss) {
			TransferInvitationView(model: model, transfer: transfer, onDone: model.closeInvite)
				.presentationDetents([.large])
		}
		#endif
		.confirmationDialog(
			Text(String(localized: L10n.Send.stopSharingTitle)),
			isPresented: $showStopConfirmation,
			titleVisibility: .visible
		) {
			Button(String(localized: L10n.Send.stopSharing), role: .destructive) {
				model.stopSharing(transferId: transfer.transferId)
			}
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
		} message: {
			Text(String(localized: L10n.Send.stopSharingDescription))
		}
	}

	private var inviteBinding: Binding<Bool> {
		Binding(get: { model.state.isInviteOpen }, set: { if !$0 { model.closeInvite() } })
	}

	private var header: some View {
		HStack(alignment: .center, spacing: 12) {
			StatusTile(symbol: transfer.statusSymbol, tone: transfer.statusTone, size: 40)
			VStack(alignment: .leading, spacing: 2) {
				Text(transfer.displayName)
					.font(VniType.titleLarge)
					.lineLimit(2)
				Text(L10n.Format.separatedPair(first: statusLabel(transfer.status), second: transfer.detailsSummary))
					.font(VniType.rowDetail)
					.foregroundStyle(.secondary)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			#if os(macOS)
			if isActiveShare {
				Button(action: model.openInvite) {
					Label(String(localized: L10n.Button.invite), systemSymbol: .qrcode)
				}
				.prominentButtonStyle()
				.popover(isPresented: inviteBinding, arrowEdge: .bottom) {
					TransferInvitationView(model: model, transfer: transfer, onDone: nil)
						// The approval flow waits for this before presenting its sheet.
						.onDisappear(perform: model.shareSheetDidDismiss)
				}
				stopButton
			}
			#endif
		}
		.padding(.vertical, 4)
	}

	private var stopButton: some View {
		Button(role: .destructive) {
			showStopConfirmation = true
		} label: {
			Label(String(localized: L10n.Send.stopSharing), systemSymbol: .stopCircle)
		}
	}

	@ViewBuilder
	private var receivers: some View {
		if model.state.isLoadingReceivers && model.state.receiverHistory.isEmpty {
			ProgressView().frame(maxWidth: .infinity)
		} else if model.state.receiverHistory.isEmpty {
			Text(String(localized: L10n.Transfer.noReceivers)).foregroundStyle(.secondary)
		} else {
			ForEach(model.state.receiverHistory) { receiver in
				ReceiverRow(
					receiver: receiver,
					sendProgress: sendProgress(for: receiver),
					onCancel: model.cancelReceiver,
					onAccept: model.acceptReceiver
				)
			}
		}
	}

	private func sendProgress(for receiver: ReceiverRequestModel) -> TransferProgress? {
		switch receiver.status {
		case .accepted, .requested:
			return progressForReceiver(events: events, transferId: receiver.transferId,
									   remoteEndpointId: receiver.progressKey ?? receiver.remoteEndpointId,
									   totalSizeHint: transfer.totalSize)
		default: return nil
		}
	}

	private var keepOpenFooter: some View {
		#if os(iOS)
		Text(String(localized: L10n.Apple.keepOpenIos))
		#else
		VStack(alignment: .leading, spacing: 2) {
			Text(String(localized: L10n.Windows.keepOpen))
			Text(String(localized: L10n.Macos.quitStopsSharing))
		}
		#endif
	}
}

private struct ReceiverRow: View {
	@Environment(\.vniColors) private var colors
	let receiver: ReceiverRequestModel
	let sendProgress: TransferProgress?
	let onCancel: (String) -> Void
	let onAccept: (String) -> Void

	/// Only pending requests can be refused per receiver: the core rejects a
	/// negative response to an already-accepted request. Interrupting an
	/// in-flight receiver needs Stop sharing.
	private var isPending: Bool { receiver.status == .requested }

	private var showsProgress: Bool {
		sendProgress != nil && (receiver.status == .accepted || receiver.status == .requested)
	}

	var body: some View {
		let name = receiver.receiverName ?? receiver.receiverDeviceName ?? String(localized: L10n.Transfer.nearbyDevice)
		HStack(spacing: 12) {
			StatusTile(symbol: receiver.status.symbol, tone: receiver.status.tone)
			VStack(alignment: .leading, spacing: 4) {
				Text(name).font(VniType.rowTitle).lineLimit(1)
				if let deviceName = receiver.receiverDeviceName, deviceName != name {
					Text(deviceName).font(VniType.rowDetail).foregroundStyle(.secondary)
				}
				if showsProgress, let sendProgress {
					ProgressRow(labelKey: sendProgress.labelKey, progress: sendProgress.progress,
								detail: sendProgress.detail, labelText: sendProgress.label)
				} else {
					Text(String(localized: receiver.status.statusTextKey))
						.font(VniType.rowDetail)
						.foregroundStyle(receiver.status.statusColor(colors))
				}
				if let reason = receiver.reason, !reason.isEmpty {
					Text(receiverReasonUiText(reason).resolved())
						.font(VniType.rowDetail).foregroundStyle(.secondary)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			if isPending {
				Button(String(localized: L10n.Button.refuse), role: .destructive) { onCancel(receiver.id) }
					.buttonStyle(.bordered)
				// Fallback for when the approval modal did not surface.
				Button(String(localized: L10n.Button.approve)) { onAccept(receiver.id) }
					.prominentButtonStyle()
			}
		}
		.controlSize(.small)
		.padding(.vertical, 2)
	}
}

enum TransferInvitationPresentation: Equatable {
	case preparing
	case ready(String)
	case unavailable
}

extension Transfer {
	var invitationPresentation: TransferInvitationPresentation {
		switch status {
		case .importing:
			return .preparing
		case .sharing:
			guard let ticket, !ticket.isEmpty else { return .preparing }
			return .ready(ticket)
		case .receiving, .done, .failed, .cancelled, .stopped:
			return .unavailable
		}
	}
}

// MARK: - QR generation (CoreImage)

enum QRCode {
	static func generate(from string: String) -> Image? {
		let context = CIContext()
		let filter = CIFilter.qrCodeGenerator()
		filter.message = Data(string.utf8)
		filter.correctionLevel = "M"
		guard let output = filter.outputImage else { return nil }
		let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
		guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
		#if os(iOS)
		return Image(uiImage: UIImage(cgImage: cgImage))
		#else
		return Image(nsImage: NSImage(cgImage: cgImage, size: .zero))
		#endif
	}
}

// MARK: - Event helpers (ported from TransferDetails.kt)

extension CoreEventModel {
	var isMeaningfulActivity: Bool {
		(phase == "import" && kind == "started")
			|| (phase == "ticket" && kind == "created")
			|| (phase == "network" && (kind == "connecting" || kind == "connected"))
			|| (phase == "download" && kind == "found-collection")
			|| (phase == "lifecycle" && ["done", "cancelled", "share-stopped"].contains(kind))
			|| ["receiver-requested", "receiver-accepted", "receiver-auto-approved",
				"receiver-refused", "receiver-completed", "share-stopped", "failed"].contains(kind)
	}

	var activityTitleKey: String.LocalizationValue {
		if phase == "import" && kind == "started" { return L10n.Transfer.eventPreparing }
		if phase == "ticket" && kind == "created" { return L10n.Transfer.eventReady }
		if phase == "network" { return L10n.Transfer.eventConnecting }
		if phase == "download" { return L10n.Transfer.eventDownloading }
		if phase == "export" { return L10n.Transfer.eventSaving }
		if kind == "receiver-requested" { return L10n.Transfer.eventRequested }
		if kind == "receiver-accepted" || kind == "receiver-auto-approved" { return L10n.Transfer.eventApproved }
		if kind == "receiver-refused" { return L10n.Transfer.eventRefused }
		if kind == "receiver-completed" { return L10n.Transfer.eventCompleted }
		if kind == "share-stopped" || (phase == "lifecycle" && kind == "cancelled") { return L10n.Transfer.eventStopped }
		if kind == "failed" { return L10n.Transfer.eventFailed }
		return L10n.Transfer.eventUpdated
	}
}

extension ReceiverDeliveryStatus {
	var statusTextKey: String.LocalizationValue {
		switch self {
		case .requested: return L10n.Transfer.receiverRequested
		case .accepted: return L10n.Transfer.receiverAccepted
		case .refused: return L10n.Transfer.receiverRefused
		case .expired: return L10n.Transfer.receiverExpired
		case .completed: return L10n.Transfer.receiverCompleted
		case .failed: return L10n.Transfer.receiverFailed
		case .unknown: return L10n.Transfer.receiverUnknown
		}
	}

	var symbol: SFSymbol {
		switch self {
		case .requested: return .personCropCircleBadgeQuestionmark
		case .accepted: return .arrowUp
		case .completed: return .checkmark
		case .refused, .expired: return .nosign
		case .failed: return .xmark
		case .unknown: return .person
		}
	}

	var tone: PillTone {
		switch self {
		case .requested: return .warning
		case .accepted: return .brand
		case .completed: return .success
		case .refused, .expired, .failed: return .destructive
		case .unknown: return .neutral
		}
	}

	func statusColor(_ colors: VniDropColors) -> Color {
		switch self {
		case .completed: return colors.success
		case .refused, .expired, .failed: return colors.danger
		default: return Color.secondary
		}
	}
}

#if os(iOS)
import UIKit
#else
import AppKit
#endif
