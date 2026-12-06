import SwiftUI
import SFSafeSymbols
import CoreImage.CIFilterBuiltins

/// An outgoing transfer on one page: its invitation, progress, receivers, who can
/// receive it, and Stop sharing. Nothing a sender needs sits behind another sheet.
struct TransferDetailsView: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SendModel
	let transfer: Transfer
	let events: [CoreEventModel]
	@State private var showStopConfirmation = false
	@State private var actions: TransferShareActions = makePlatformShareActions()

	private var isActiveShare: Bool {
		transfer.status == .sharing || transfer.status == .importing
	}

	private var receivers: [ReceiverRequestModel] { model.state.receiverHistory }
	private var downloading: [ReceiverRequestModel] {
		model.downloadingReceivers(of: transfer, among: receivers).map(\.receiver)
	}
	private var completed: [ReceiverRequestModel] { receivers.filter { $0.status == .completed } }

	/// Bytes move only while someone downloads; a finished share reads as whole.
	private var fraction: Double? {
		if let live = model.listProgress(for: transfer)?.progress { return live }
		return completed.isEmpty ? nil : 1
	}

	private var progressTitle: String {
		switch transfer.status {
		case .importing:
			return statusLabel(.importing)
		case .sharing where !downloading.isEmpty:
			return L10n.Progress.sendingToCount(count: downloading.count)
		case .sharing where completed.isEmpty:
			return String(localized: L10n.Progress.waitingReceivers)
		case .sharing, .done, .stopped, .cancelled:
			switch completed.count {
			case 0: return statusLabel(transfer.status)
			case 1: return L10n.Transfer.sentTo(device: completed[0].displayName)
			default: return L10n.Transfer.sentToCount(count: completed.count)
			}
		case .failed:
			return String(localized: L10n.Progress.interrupted)
		case .receiving:
			return statusLabel(transfer.status)
		}
	}

	/// "Each receiver asks you first" holds only while approval is required.
	private var showsWaitingHint: Bool {
		transfer.status == .sharing && downloading.isEmpty && completed.isEmpty
			&& transfer.accessPolicy == .requireApproval
	}

	private var sizeSummary: String {
		L10n.Format.separatedPair(
			first: L10n.Transfer.fileCount(count: Int(transfer.fileCount)),
			second: formatBytes(transfer.totalSize)
		)
	}

	private var bytesText: String {
		guard let fraction else { return sizeSummary }
		return L10n.Saved.devicesTransferProgress(
			verified: formatBytes(UInt64(Double(transfer.totalSize) * fraction)),
			total: formatBytes(transfer.totalSize)
		)
	}

	private var percentText: String? {
		fraction.map { L10n.Format.percent(percent: Int(($0 * 100).rounded(.down))) }
	}

	var body: some View {
		page
			#if os(iOS)
			// macOS shows details in the inspector, which must leave the window title alone.
			.navigationTitle(Text(transfer.displayName))
			.navigationBarTitleDisplayMode(.inline)
			#endif
			.toolbar {
				ToolbarItem(placement: .primaryAction) {
					Menu {
						Button(role: .destructive, action: model.requestDeleteTransfer) {
							Label(String(localized: L10n.Button.deleteTransfer), systemSymbol: .trash)
						}
					} label: {
						Label(String(localized: L10n.Button.moreActions), systemSymbol: .ellipsis)
					}
				}
			}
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

	// MARK: - iOS

	#if os(iOS)
	private var page: some View {
		List {
			if case .ready(let ticket) = transfer.invitationPresentation {
				Section { invitation(ticket: ticket) }
					.listRowBackground(Color.clear)
					.listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
			}
			Section {
				progressCard
			} header: {
				Text(progressTitle)
			}
			Section {
				receiverRows
			} header: {
				Text(String(localized: L10n.Transfer.receiversTitle))
			}
			Section {
				accessRows
			} header: {
				Text(String(localized: L10n.Access.sectionTitle))
			} footer: {
				Text(String(localized: transfer.accessPolicy == .requireApproval
					? L10n.Send.accessApprovalDescription
					: L10n.Send.accessAnyoneWarning))
			}
			if isActiveShare {
				Section {
					Button(String(localized: L10n.Send.stopSharing), role: .destructive) {
						showStopConfirmation = true
					}
					.frame(maxWidth: .infinity)
				} footer: {
					Text(String(localized: L10n.Apple.keepOpenIos))
				}
			}
		}
		.listStyle(.insetGrouped)
		.headerProminence(.increased)
	}

	private func invitation(ticket: String) -> some View {
		VStack(spacing: 14) {
			qrCode(ticket: ticket, side: 230, corner: 28)
			Text(String(localized: L10n.Invitation.scanHint))
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.center)
			HStack(spacing: 12) {
				Button {
					share(ticket: ticket)
				} label: {
					Label(String(localized: L10n.Button.nativeShare), systemSymbol: .squareAndArrowUp)
						.font(.headline)
						.frame(maxWidth: .infinity)
				}
				.prominentButtonStyle()
				.disabled(!actions.canUseNativeShare)
				Button {
					save(ticket: ticket)
				} label: {
					Label(String(localized: L10n.Button.saveInvitationFile), systemSymbol: .arrowDownToLine)
						.labelStyle(.iconOnly)
						.font(.headline)
				}
				.buttonStyle(.glass)
				.buttonBorderShape(.circle)
			}
			.buttonBorderShape(.capsule)
			.controlSize(.extraLarge)
		}
		.frame(maxWidth: .infinity)
	}

	private var progressCard: some View {
		VStack(alignment: .leading, spacing: 10) {
			if let percentText {
				HStack(alignment: .firstTextBaseline) {
					Text(percentText)
						.font(.system(size: 34, weight: .bold).monospacedDigit())
						.contentTransition(.numericText())
						.animation(.smooth, value: fraction)
					Spacer(minLength: 8)
					Text(bytesText)
						.font(.subheadline.monospacedDigit())
						.foregroundStyle(.secondary)
				}
			} else {
				Text(bytesText)
					.font(.subheadline.monospacedDigit())
					.foregroundStyle(.secondary)
			}
			if let fraction {
				ProgressView(value: fraction).animation(.smooth, value: fraction)
			}
			if showsWaitingHint {
				Text(String(localized: L10n.Progress.waitingReceiversHint))
					.font(.subheadline)
					.foregroundStyle(.secondary)
			}
		}
		.padding(.vertical, 6)
	}

	@ViewBuilder
	private var accessRows: some View {
		ForEach([ShareAccessPolicy.requireApproval, .anyoneWithTransfer], id: \.self) { policy in
			Button {
				guard transfer.accessPolicy != policy else { return }
				model.changeAccessPolicy(transferId: transfer.transferId, to: policy)
			} label: {
				HStack {
					Text(accessPolicyLabel(policy))
						.foregroundStyle(isActiveShare ? Color.primary : Color.secondary)
					Spacer()
					if transfer.accessPolicy == policy {
						Image(systemSymbol: .checkmark)
							.font(.body.weight(.semibold))
							.foregroundStyle(.tint)
					}
				}
				.contentShape(Rectangle())
			}
			.disabled(!isActiveShare)
			.accessibilityAddTraits(transfer.accessPolicy == policy ? .isSelected : [])
		}
	}
	#endif

	// MARK: - macOS

	#if os(macOS)
	/// The inspector: header, progress, the invitation, receivers, who can receive,
	/// then Stop Sharing, in one 300 pt column.
	private var page: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 0) {
				header
				progressBlock
				if case .ready(let ticket) = transfer.invitationPresentation {
					groupLabel(L10n.Linux.invitation)
					GroupBox { invitation(ticket: ticket) }
				}
				groupLabel(L10n.Transfer.receiversTitle)
				GroupBox { VStack(spacing: 0) { receiverRows } }
				groupLabel(L10n.Transfer.accessHeader)
				GroupBox {
					Picker(String(localized: L10n.Access.sectionTitle), selection: Binding(
						get: { transfer.accessPolicy },
						set: { model.changeAccessPolicy(transferId: transfer.transferId, to: $0) }
					)) {
						ForEach([ShareAccessPolicy.requireApproval, .anyoneWithTransfer], id: \.self) {
							Text(accessPolicyLabel($0)).tag($0)
						}
					}
					.labelsHidden()
					.buttonSizing(.flexible)
					.frame(maxWidth: .infinity)
					.disabled(!isActiveShare)
					.padding(.vertical, 2)
				}
				if isActiveShare {
					Button(role: .destructive) {
						showStopConfirmation = true
					} label: {
						// On the label: the bordered style tints a button's own foreground.
						Text(String(localized: L10n.Send.stopSharing)).foregroundStyle(colors.danger)
					}
					.padding(.top, 16)
				}
			}
			.padding(.horizontal, 20)
			.padding(.top, 4)
			.padding(.bottom, 24)
			.frame(maxWidth: .infinity, alignment: .leading)
		}
	}

	private var header: some View {
		HStack(spacing: 12) {
			TransferArtwork(
				thumbnail: model.state.transferThumbnails[transfer.transferId],
				glyph: TransferGlyph(name: transfer.transferName, fileCount: transfer.fileCount),
				size: 44,
				cornerRadius: 8
			)
			VStack(alignment: .leading, spacing: 0) {
				Text(transfer.displayName)
					.font(.system(size: 17, weight: .bold))
					.lineLimit(2)
				Text(sizeSummary)
					.font(.subheadline)
					.foregroundStyle(.secondary)
			}
		}
	}

	private var progressBlock: some View {
		VStack(alignment: .leading, spacing: 0) {
			// Before any progress the header above already gives the size.
			if let percentText {
				HStack(alignment: .firstTextBaseline) {
					Text(percentText)
						.font(.system(size: 28, weight: .bold).monospacedDigit())
						.contentTransition(.numericText())
						.animation(.smooth, value: fraction)
					Spacer()
					Text(bytesText)
						.monospacedDigit()
						.foregroundStyle(.secondary)
				}
				.padding(.top, 18)
			}
			if let fraction {
				ProgressView(value: fraction)
					.animation(.smooth, value: fraction)
					.padding(.top, 8)
			}
			Text(showsWaitingHint
				? String(localized: L10n.Progress.waitingReceiversHint)
				: progressTitle)
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)
				.padding(.top, 6)
		}
	}

	private func groupLabel(_ key: String.LocalizationValue) -> some View {
		Text(String(localized: key))
			.font(.subheadline.weight(.semibold))
			.foregroundStyle(.secondary)
			.padding(.top, 20)
			.padding(.bottom, 6)
			.padding(.leading, 4)
	}

	/// The code first, large enough to scan from across a desk, then the two ways to send it.
	private func invitation(ticket: String) -> some View {
		VStack(spacing: 10) {
			qrCode(ticket: ticket, side: 132, corner: 8)
			Text(String(localized: L10n.Invitation.scanOrSend))
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.center)
				.frame(maxWidth: 240)
				.fixedSize(horizontal: false, vertical: true)
			HStack(spacing: 8) {
				Button {
					share(ticket: ticket)
				} label: {
					Label(String(localized: L10n.Button.shareEllipsis), systemSymbol: .squareAndArrowUp)
				}
				.disabled(!actions.canUseNativeShare)
				Button(String(localized: L10n.Button.saveInvitationEllipsis)) { save(ticket: ticket) }
			}
			.fixedSize()
		}
		.frame(maxWidth: .infinity)
		.padding(.vertical, 8)
	}
	#endif

	// MARK: - Shared

	@ViewBuilder
	private var receiverRows: some View {
		if model.state.isLoadingReceivers && receivers.isEmpty {
			ProgressView().frame(maxWidth: .infinity)
		} else if receivers.isEmpty {
			Text(String(localized: L10n.Transfer.noRequestsYet))
				.foregroundStyle(.secondary)
				#if os(macOS)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.vertical, 6)
				#endif
		} else {
			ForEach(Array(receivers.enumerated()), id: \.element.id) { index, receiver in
				#if os(macOS)
				if index > 0 { Divider() }
				#endif
				ReceiverRow(
					receiver: receiver,
					sendProgress: sendProgress(for: receiver),
					onCancel: model.cancelReceiver,
					onAccept: model.acceptReceiver
				)
			}
		}
	}

	private func qrCode(ticket: String, side: CGFloat, corner: CGFloat) -> some View {
		let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
		return Group {
			if let image = QRCode.generate(from: ticket) {
				image.interpolation(.none).resizable().scaledToFit()
					.padding(side * 0.08)
					.accessibilityLabel(Text(String(localized: L10n.Transfer.qrAccessibility)))
			} else {
				Text(String(localized: L10n.Transfer.qrUnavailable))
					.font(.footnote)
					.multilineTextAlignment(.center)
					.foregroundStyle(.black.opacity(0.72))
					.padding(12)
			}
		}
		.frame(width: side, height: side)
		// Dark-on-white in dark mode too, so every scanner can read it.
		.background(Color.white, in: shape)
		.overlay(shape.strokeBorder(.separator, lineWidth: 0.5))
	}

	private func share(ticket: String) {
		actions.shareInvitation(ticket: ticket, transferName: transfer.transferName ?? "") {
			model.onInvitationResult(.share, $0)
		}
	}

	private func save(ticket: String) {
		actions.exportInvitation(ticket: ticket, transferName: transfer.transferName ?? "") {
			model.onInvitationResult(.export, $0)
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
}

/// One receiver: who it is and how its download stands. A pending request can be
/// answered here too (inline on the Mac, by swiping on iOS) when the request sheet
/// was dismissed.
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

	/// Accepted in the core but its download dropped; it resumes if the receiver retries.
	private var isInterrupted: Bool { receiver.status == .accepted && sendProgress?.kind == .aborted }

	private var subtitle: String {
		let status = String(localized: receiver.status.statusTextKey)
		if isInterrupted { return String(localized: L10n.Progress.interrupted) }
		if receiver.status == .accepted, let fraction = sendProgress?.progress {
			return L10n.Format.separatedPair(
				first: String(localized: L10n.Progress.downloading),
				second: L10n.Format.percent(percent: Int((fraction * 100).rounded(.down)))
			)
		}
		if let reason = receiver.reason, !reason.isEmpty {
			return L10n.Format.separatedPair(first: status, second: receiverReasonUiText(reason).resolved())
		}
		return status
	}

	private var subtitleColor: Color {
		if isInterrupted { return colors.danger }
		switch receiver.status {
		case .requested: return colors.accent
		case .refused, .expired, .failed: return colors.danger
		case .accepted, .completed, .unknown: return .secondary
		}
	}

	#if os(macOS)
	private let rowAlignment = VerticalAlignment.firstTextBaseline
	private let iconSize: CGFloat = 13, iconWidth: CGFloat = 16, iconSpacing: CGFloat = 10, textSpacing: CGFloat = 0
	#else
	private let rowAlignment = VerticalAlignment.center
	private let iconSize: CGFloat = 17, iconWidth: CGFloat = 28, iconSpacing: CGFloat = 12, textSpacing: CGFloat = 2
	#endif

	var body: some View {
		HStack(alignment: rowAlignment, spacing: iconSpacing) {
			Image(systemSymbol: .macbookAndIphone)
				.font(.system(size: iconSize))
				.foregroundStyle(.secondary)
				.frame(width: iconWidth)
			VStack(alignment: .leading, spacing: textSpacing) {
				Text(receiver.displayName).lineLimit(1)
				Text(subtitle)
					.font(.subheadline)
					.foregroundStyle(subtitleColor)
					.contentTransition(.numericText())
					.lineLimit(2)
				#if os(macOS)
				// The inspector is narrow: the decision goes under the name, not beside it.
				if isPending {
					HStack(spacing: 6) {
						Button(String(localized: L10n.Button.refuse)) { onCancel(receiver.id) }
						Button(String(localized: L10n.Button.approve)) { onAccept(receiver.id) }
							.prominentButtonStyle()
					}
					.padding(.top, 6)
				}
				#endif
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.padding(.vertical, 4)
		#if os(iOS)
		.swipeActions(edge: .trailing) {
			if isPending {
				Button(String(localized: L10n.Button.approve)) { onAccept(receiver.id) }
					.tint(colors.accentFilled)
				Button(String(localized: L10n.Button.refuse), role: .destructive) { onCancel(receiver.id) }
			}
		}
		#endif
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
}

#if os(iOS)
import UIKit
#else
import AppKit
#endif
