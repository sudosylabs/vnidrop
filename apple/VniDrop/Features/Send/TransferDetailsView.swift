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
	@State private var showsAllReceivers = false

	private var isActiveShare: Bool {
		transfer.status == .sharing || transfer.status == .importing
	}

	private var receivers: [ReceiverRequestModel] { model.state.receiverHistory }
	private var downloading: [ReceiverRequestModel] {
		model.downloadingReceivers(of: transfer, among: receivers).map(\.receiver)
	}
	#if os(macOS)
	private static let collapsedReceiverCount = 5

	/// The first few receivers, pending requests first so none hides behind
	/// Show All; a long share can collect dozens.
	private var shownReceivers: [ReceiverRequestModel] {
		let ordered = receivers.filter { $0.status == .requested } + receivers.filter { $0.status != .requested }
		return showsAllReceivers ? ordered : Array(ordered.prefix(Self.collapsedReceiverCount))
	}
	#else
	private var shownReceivers: [ReceiverRequestModel] { receivers }
	#endif

	private var completed: [ReceiverRequestModel] { receivers.filter { $0.status == .completed } }

	private var sendProgress: SenderProgress {
		SenderProgress(live: model.listProgress(for: transfer)?.progress, deliveredCount: completed.count)
	}

	private var fraction: Double? {
		if case .live(let fraction) = sendProgress { return fraction }
		return nil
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
			#if os(iOS)
			// The Mac removes a transfer from the inspector's actions and the Transfer menu.
			.toolbar {
				// Delete is the only page action, so it is a button rather than a
				// one-item menu; it asks for confirmation before removing anything.
				ToolbarItem(placement: .primaryAction) {
					Button(role: .destructive, action: model.requestDeleteTransfer) {
						Label(String(localized: L10n.Button.deleteTransfer), systemSymbol: .trash)
					}
				}
			}
			#endif
			#if os(macOS)
			.modifier(stopConfirmation)
			#endif
	}

	/// On iOS this sits on the Stop Sharing button itself, so the dialog
	/// points at what was tapped instead of the middle of the page.
	private var stopConfirmation: StopSharingConfirmation {
		StopSharingConfirmation(isPresented: $showStopConfirmation) {
			model.stopSharing(transferId: transfer.transferId)
		}
	}

	// MARK: - iOS

	#if os(iOS)
	private var page: some View {
		List {
			if case .ready(let ticket) = transfer.invitationPresentation {
				// A header, not a row: the list clips each row to its rounded card,
				// which cut the buttons' glass shadow into a grey band.
				Section {
				} header: {
					invitation(ticket: ticket)
						.textCase(nil)
						// Headers are inset to the text column; the buttons line up with the cards.
						.padding(.horizontal, -16)
						.padding(.bottom, 4)
				}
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
				Text(String(localized: L10n.Send.accessTitle))
			} footer: {
				// As in the composer: each row explains itself, and only open access
				// gets the extra warning.
				if transfer.accessPolicy == .anyoneWithTransfer && isActiveShare {
					Label {
						Text(String(localized: L10n.Send.accessAnyoneWarning)).foregroundStyle(.primary)
					} icon: {
						Image(systemSymbol: .exclamationmarkTriangleFill).foregroundStyle(.orange)
					}
				}
			}
			if isActiveShare {
				Section {
					Button(String(localized: L10n.Send.stopSharing), role: .destructive) {
						showStopConfirmation = true
					}
					.frame(maxWidth: .infinity)
					.modifier(stopConfirmation)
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
			// One container so both buttons are drawn as the same glass and blend
			// as a pair, instead of a solid fill beside a separate glass circle.
			GlassEffectContainer(spacing: 12) {
				HStack(spacing: 12) {
					Button {
						share(ticket: ticket)
					} label: {
						Label(String(localized: L10n.Button.nativeShare), systemSymbol: .squareAndArrowUp)
							.font(.headline)
							.frame(maxWidth: .infinity)
					}
					.glassProminentButtonStyle()
					.disabled(!actions.canUseNativeShare)
					Button {
						save(ticket: ticket)
					} label: {
						Label(String(localized: L10n.Button.saveInvitationFile), systemSymbol: .arrowDownToLine)
							.labelStyle(.iconOnly)
							.font(.headline)
							// The section header would otherwise grey it.
							.foregroundStyle(.tint)
					}
					.buttonStyle(.glass)
					.buttonBorderShape(.circle)
				}
				.buttonBorderShape(.capsule)
				.controlSize(.extraLarge)
			}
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
			} else if sendProgress == .delivered {
				Label {
					Text(sizeSummary)
				} icon: {
					Image(systemSymbol: .checkmarkCircleFill).foregroundStyle(.green)
				}
				.font(.subheadline.monospacedDigit())
				.foregroundStyle(.secondary)
			} else {
				Text(bytesText)
					.font(.subheadline.monospacedDigit())
					.foregroundStyle(.secondary)
			}
			if let fraction {
				ProgressView(value: fraction).animation(.smooth, value: fraction)
			}
			if let waitingHint {
				Text(String(localized: waitingHint))
					.font(.subheadline)
					.foregroundStyle(.secondary)
			}
		}
		.padding(.vertical, 6)
	}

	/// What to do next while nobody has started, so the card never holds only
	/// the file count. The access rows below already say who may receive.
	private var waitingHint: String.LocalizationValue? {
		guard transfer.status == .sharing, downloading.isEmpty, completed.isEmpty else { return nil }
		return L10n.Progress.shareOrScanHint
	}

	@ViewBuilder
	private var accessRows: some View {
		ForEach([ShareAccessPolicy.requireApproval, .anyoneWithTransfer], id: \.self) { policy in
			Button {
				guard transfer.accessPolicy != policy else { return }
				model.changeAccessPolicy(transferId: transfer.transferId, to: policy)
			} label: {
				HStack(spacing: 12) {
					VStack(alignment: .leading, spacing: 2) {
						Text(accessPolicyLabel(policy))
							.foregroundStyle(isActiveShare ? Color.primary : Color.secondary)
						Text(String(localized: policy == .requireApproval
							? L10n.Send.accessApprovalDescription
							: L10n.Send.accessAnyoneDescription))
							.font(.subheadline)
							.foregroundStyle(.secondary)
					}
					Spacer(minLength: 8)
					if transfer.accessPolicy == policy {
						// Dimmed with the row once the share has ended.
						Image(systemSymbol: .checkmark)
							.font(.body.weight(.semibold))
							.foregroundStyle(isActiveShare ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
					}
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.disabled(!isActiveShare)
			.accessibilityAddTraits(transfer.accessPolicy == policy ? .isSelected : [])
		}
	}
	#endif

	// MARK: - macOS

	#if os(macOS)
	/// The inspector, as Finder's preview pane: artwork and name, the files,
	/// size and date, who can receive, then the quick actions, the status and
	/// the receivers.
	private var page: some View {
		MacInspectorPage(
			thumbnail: model.state.transferThumbnails[transfer.transferId],
			glyph: TransferGlyph(name: transfer.transferName, fileCount: transfer.fileCount),
			title: transfer.displayName,
			subtitle: L10n.Format.separatedPair(
				first: sizeSummary,
				second: MacTransferDate.label(Date(timeIntervalSince1970: TimeInterval(transfer.createdAt) / 1000))
			),
			actions: quickActions
		) {
			accessMenu
		} content: {
			MacInspectorStatus(
				title: { Text(macStatusTitle) },
				percent: macFraction.map { L10n.Format.percent(percent: Int(($0 * 100).rounded(.down))) },
				fraction: macFraction,
				detail: showsWaitingHint
					? String(localized: L10n.Progress.waitingReceiversHint)
					: (macFraction == nil ? nil : bytesText)
			)
			MacInspectorSection(
				title: String(localized: L10n.Transfer.receiversTitle),
				aside: pendingCount > 0 ? L10n.Saved.devicesWaitingApprovalCount(count: pendingCount) : nil
			) {
				receiverRows
			}
		}
	}

	/// Who can receive, changeable while the share is live: the core applies a
	/// new mode to the next request. A menu sized to the current choice, since a
	/// pop-up would take the width of its longest option.
	@ViewBuilder
	private var accessMenu: some View {
		let label = Label(
			accessPolicyLabel(transfer.accessPolicy),
			systemSymbol: transfer.accessPolicy == .requireApproval ? .checkmarkShield : .person2
		)
		.font(.caption)
		if isActiveShare {
			Menu {
				Picker(String(localized: L10n.Transfer.accessHeader), selection: Binding(
					get: { transfer.accessPolicy },
					set: { model.changeAccessPolicy(transferId: transfer.transferId, to: $0) }
				)) {
					ForEach([ShareAccessPolicy.requireApproval, .anyoneWithTransfer], id: \.self) {
						Text(accessPolicyLabel($0)).tag($0)
					}
				}
				.pickerStyle(.inline)
				.labelsHidden()
			} label: {
				label
			}
			.menuStyle(.button)
			.buttonStyle(.borderless)
			.fixedSize()
			.help(String(localized: L10n.Transfer.accessHeader))
			.accessibilityLabel(String(localized: L10n.Transfer.accessHeader))
		} else {
			label.foregroundStyle(.secondary)
		}
	}

	/// While the share is live the status says what the table row says: sending
	/// with a bar, or ready for the next receiver once a download has finished.
	private var macStatusTitle: String {
		guard transfer.status == .sharing else { return progressTitle }
		if !downloading.isEmpty { return L10n.Progress.sendingToCount(count: downloading.count) }
		return String(localized: completed.isEmpty ? L10n.Progress.waitingReceivers : L10n.Progress.shareReady)
	}

	private var macFraction: Double? {
		transfer.status == .sharing ? model.listProgress(for: transfer)?.progress : fraction
	}

	private var pendingCount: Int { receivers.filter { $0.status == .requested }.count }

	/// QR Code, Share and Stop while the invitation is live, and Delete always:
	/// deleting a live share stops it first, so it needs no Stop beforehand. The
	/// QR code opens in the invitation sheet, which also keeps Save for the file.
	private var quickActions: [MacQuickAction] {
		let delete = MacQuickAction(
			title: String(localized: L10n.Macos.actionDelete), symbol: .trash, isDestructive: true,
			run: model.requestDeleteTransfer)
		guard isActiveShare else { return [delete] }
		let ticket: String? = if case .ready(let ticket) = transfer.invitationPresentation { ticket } else { nil }
		return [
			MacQuickAction(
				title: String(localized: L10n.Macos.actionQrCode), symbol: .qrcode,
				isEnabled: ticket != nil,
				run: { model.openShareTarget(transfer.transferId) }),
			MacQuickAction(
				title: String(localized: L10n.Macos.actionShare), symbol: .squareAndArrowUp,
				isEnabled: ticket != nil && actions.canUseNativeShare,
				run: { if let ticket { share(ticket: ticket) } }),
			MacQuickAction(
				title: String(localized: L10n.Macos.actionStop), symbol: .xmarkCircle, isDestructive: true,
				run: { showStopConfirmation = true }),
			delete,
		]
	}
	#endif

	// MARK: - Shared

	@ViewBuilder
	private var receiverRows: some View {
		if model.state.isLoadingReceivers && receivers.isEmpty {
			ProgressView().frame(maxWidth: .infinity)
		} else if receivers.isEmpty {
			Text(String(localized: isActiveShare ? L10n.Transfer.noRequestsYet : L10n.Transfer.noReceiversEnded))
				.foregroundStyle(.secondary)
				#if os(macOS)
				.frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
				#endif
		} else {
			ForEach(shownReceivers) { receiver in
				ReceiverRow(
					receiver: receiver,
					sendProgress: sendProgress(for: receiver),
					onCancel: model.cancelReceiver,
					onAccept: model.acceptReceiver
				)
			}
			#if os(macOS)
			if receivers.count > Self.collapsedReceiverCount {
				Button(String(localized: showsAllReceivers ? L10n.Macos.showLess : L10n.Macos.showAll)) {
					showsAllReceivers.toggle()
				}
				.buttonStyle(.link)
				.frame(minHeight: 28)
			}
			#endif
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
/// Why a receiver's request ended, as the sender should read it, or nil when
/// the status already says it all (the sender declined it themselves) or the
/// core's reason means nothing to a person. Delivery failures come from the
/// receiver and use the shared error wording.
func senderSideReceiverReason(status: ReceiverDeliveryStatus, reason: String?) -> String? {
	guard let reason, !reason.isEmpty else { return nil }
	switch status {
	case .refused:
		return reason == "share-stopped" ? String(localized: L10n.Receiver.reasonShareStopped) : nil
	case .expired:
		switch reason {
		case "approval timed out": return String(localized: L10n.Receiver.reasonTimedOut)
		case "receiver withdrew the request": return String(localized: L10n.Receiver.reasonWithdrew)
		case "application restarted before approval": return String(localized: L10n.Receiver.reasonRestarted)
		default: return nil
		}
	case .failed:
		return receiverReasonUiText(reason).resolved()
	case .requested, .accepted, .completed, .unknown:
		return nil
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
		if let reason = senderSideReceiverReason(status: receiver.status, reason: receiver.reason) {
			return L10n.Format.separatedPair(first: status, second: reason)
		}
		return status
	}

	/// The state alone, for the Mac row's trailing column; the reason goes on
	/// its own line underneath so it is never cut off.
	private var shortStatus: String {
		if isInterrupted { return String(localized: L10n.Progress.interrupted) }
		if receiver.status == .accepted, let fraction = sendProgress?.progress {
			return L10n.Format.separatedPair(
				first: String(localized: L10n.Progress.downloading),
				second: L10n.Format.percent(percent: Int((fraction * 100).rounded(.down)))
			)
		}
		return String(localized: receiver.status.statusTextKey)
	}

	private var reasonText: String? {
		isInterrupted ? nil : senderSideReceiverReason(status: receiver.status, reason: receiver.reason)
	}

	private var subtitleColor: Color {
		if isInterrupted { return colors.danger }
		switch receiver.status {
		case .requested: return colors.accent
		case .refused, .expired, .failed: return colors.danger
		case .accepted, .completed, .unknown: return .secondary
		}
	}

	#if os(iOS)
	private let rowAlignment = VerticalAlignment.center
	private let iconSize: CGFloat = 17, iconWidth: CGFloat = 28, iconSpacing: CGFloat = 12, textSpacing: CGFloat = 2
	#endif

	#if os(macOS)
	/// A 28 pt line with the device, its name, then its state or the two
	/// answers; why a request ended goes on a wrapped line beneath, in full.
	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			MacInspectorRow(label: receiver.displayName) {
				Image(systemSymbol: receiver.receiverPlatform.symbol)
					.foregroundStyle(.secondary)
					.frame(width: 16)
			} trailing: {
				if isPending {
					HStack(spacing: 6) {
						Button(String(localized: L10n.Button.refuse)) { onCancel(receiver.id) }
						Button(String(localized: L10n.Button.approve)) { onAccept(receiver.id) }
							.keyboardShortcut(.defaultAction)
					}
					.controlSize(.small)
				} else {
					Text(shortStatus)
						.foregroundStyle(subtitleColor)
						.contentTransition(.numericText())
				}
			}
			if let reasonText {
				Text(reasonText)
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.leading, 24)
					.padding(.bottom, 6)
			}
		}
		.accessibilityElement(children: .combine)
	}
	#else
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
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.padding(.vertical, 4)
		.swipeActions(edge: .trailing) {
			if isPending {
				Button(String(localized: L10n.Button.approve)) { onAccept(receiver.id) }
					.tint(colors.accentFilled)
				Button(String(localized: L10n.Button.refuse), role: .destructive) { onCancel(receiver.id) }
			}
		}
	}
	#endif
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

private struct StopSharingConfirmation: ViewModifier {
	@Binding var isPresented: Bool
	let onStop: () -> Void

	func body(content: Content) -> some View {
		content.confirmationDialog(
			Text(String(localized: L10n.Send.stopSharingTitle)),
			isPresented: $isPresented,
			titleVisibility: .visible
		) {
			Button(String(localized: L10n.Send.stopSharing), role: .destructive, action: onStop)
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
		} message: {
			Text(String(localized: L10n.Send.stopSharingDescription))
		}
	}
}

/// What the sender's progress card shows. A percentage and bar only while
/// bytes are moving: a full bar left on a finished share read as a transfer
/// still under way, though the heading and receivers already said it was sent.
enum SenderProgress: Equatable {
	case live(Double)
	case delivered
	case idle

	init(live: Double?, deliveredCount: Int) {
		if let live {
			self = .live(live)
		} else {
			self = deliveredCount > 0 ? .delivered : .idle
		}
	}
}
