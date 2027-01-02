#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI

/// Send: the files, who can receive, then Create Invitation (option A: the
/// question is asked before the invitation exists).
struct MacSendReviewView: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SendModel

	private var files: [PickedShareFile] { model.state.selectedFiles }
	private var totalSize: UInt64 { files.compactMap(\.sizeBytes).reduce(0, +) }
	private var isAnyone: Bool { model.state.accessPolicy == .anyoneWithTransfer }

	var body: some View {
		VStack(spacing: 0) {
			ScrollView {
				VStack(alignment: .leading, spacing: MacMetrics.groupSpacing) {
					MacFileSummary(
						thumbnail: files.compactMap(\.thumbnailData).first,
						fileName: files.first?.displayName,
						isMultiple: files.count > 1,
						isFolder: files.count == 1 && files[0].isDirectory,
						title: model.state.transferName.isEmpty ? defaultTransferName(files) : model.state.transferName,
						subtitle: summary
					)
					MacPickedFiles(files: files, onRemove: model.removeSelectedFile)
					MacFormRow(label: String(localized: L10n.Mac.whoCanReceive)) {
						VStack(alignment: .leading, spacing: 4) {
							Picker(String(localized: L10n.Mac.whoCanReceive), selection: Binding(
								get: { model.state.accessPolicy },
								set: { model.setAccessPolicy($0) }
							)) {
								Text(String(localized: L10n.Send.accessApproval)).tag(ShareAccessPolicy.requireApproval)
								Text(String(localized: L10n.Send.accessAnyone)).tag(ShareAccessPolicy.anyoneWithTransfer)
							}
							.pickerStyle(.radioGroup)
							.tint(colors.accent)
							.labelsHidden()
							if isAnyone {
								MacCaution(text: String(localized: L10n.Mac.anyoneCaution))
									.padding(.leading, 20)
							}
						}
					}
					.disabled(model.state.isSharing)
				}
				.padding(.horizontal, MacMetrics.margin)
				.padding(.top, 14)
			}
			.scrollBounceBehavior(.basedOnSize)
			MacFooter {
				Button(String(localized: L10n.Mac.addFiles), action: model.selectFile)
					.disabled(model.state.isSharing || files.first?.isDirectory == true)
			} trailing: {
				Button(String(localized: L10n.Button.cancel), action: model.dismissComposer)
					.keyboardShortcut(.cancelAction)
					.disabled(model.state.isSharing)
				Button(String(localized: L10n.Mac.createInvitation), action: model.createShare)
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
					.disabled(!model.state.canCreateShare(coreInitialized: model.coreState.isInitialized))
			}
		}
		.sendPickers(model: model)
		.animation(.easeOut(duration: 0.15), value: isAnyone)
	}

	private var summary: String {
		let count = files.count == 1 && files[0].isDirectory
			? String(localized: L10n.Send.folderLabel)
			: L10n.Mac.itemCount(count: files.count)
		return totalSize > 0 ? "\(count), \(formatBytes(totalSize))" : count
	}
}

/// The large icon, name and size above a file list.
struct MacFileSummary: View {
	var thumbnail: Data?
	var fileName: String?
	var isMultiple = false
	var isFolder = false
	let title: String
	let subtitle: String

	var body: some View {
		HStack(spacing: 12) {
			MacTransferIcon(thumbnail: thumbnail, fileName: fileName, isMultiple: isMultiple, isFolder: isFolder, size: 34)
			VStack(alignment: .leading, spacing: 1) {
				Text(title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
				Text(subtitle).font(.caption).foregroundStyle(.secondary)
			}
		}
	}
}

/// The picked files, each removable while the transfer is being set up.
private struct MacPickedFiles: View {
	let files: [PickedShareFile]
	let onRemove: (String) -> Void

	var body: some View {
		MacGroup {
			ForEach(files) { file in
				HStack(spacing: 10) {
					MacTransferIcon(thumbnail: file.thumbnailData, fileName: file.displayName, isFolder: file.isDirectory)
					Text(file.displayName)
						.lineLimit(1)
						.truncationMode(.middle)
						.frame(maxWidth: .infinity, alignment: .leading)
					if let size = file.sizeBytes {
						Text(formatBytes(size)).font(.caption).foregroundStyle(.secondary)
					}
				}
				.macRow()
				.contextMenu {
					Button(String(localized: L10n.Macos.actionRemove)) { onRemove(file.value) }
				}
			}
		}
	}
}

/// A short warning under a choice, with the caution symbol.
struct MacCaution: View {
	@Environment(\.vniColors) private var colors
	let text: String

	var body: some View {
		HStack(alignment: .firstTextBaseline, spacing: 6) {
			Image(systemSymbol: .exclamationmarkTriangle)
				.foregroundStyle(colors.warning)
			Text(text)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)
		}
		.font(.caption)
		.frame(maxWidth: 230, alignment: .leading)
	}
}

/// The invitation: QR code, Save Invitation File… and Share…, then the
/// receivers with Decline and Allow inline.
struct MacInvitationView: View {
	@Environment(\.colorScheme) private var colorScheme
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SendModel
	@ObservedObject var approvals: ApprovalCoordinator
	let transferId: UInt64

	@State private var actions = makePlatformShareActions()
	@State private var confirmsStop = false
	@State private var showsLargeCode = false

	private var transfer: Transfer? {
		model.coreState.transfers.first { $0.direction == .send && $0.transferId == transferId }
	}
	private var receivers: [ReceiverRequestModel] {
		(model.receiversByTransfer[transferId] ?? []).sorted { $0.requestedAt < $1.requestedAt }
	}
	private var isActive: Bool { transfer?.status == .sharing || transfer?.status == .importing }

	var body: some View {
		if let transfer {
			VStack(spacing: 0) {
				ScrollView {
					VStack(alignment: .leading, spacing: MacMetrics.groupSpacing) {
						header(transfer)
						if isActive { accessRow(transfer) }
						receiversGroup(transfer)
					}
					.motionChange(value: receivers.map { "\($0.id)-\($0.status)" })
					.padding(.horizontal, MacMetrics.margin)
					.padding(.top, 14)
				}
				.scrollBounceBehavior(.basedOnSize)
				MacFooter {
					if isActive {
						Button(String(localized: L10n.Mac.stopSharingEllipsis)) { confirmsStop = true }
					}
				} trailing: {
					Button(String(localized: L10n.Common.done), action: model.closeTransferDetails)
						.prominentButtonStyle()
						.keyboardShortcut(.defaultAction)
				}
			}
			.alert(Text(L10n.Mac.stopSharingTitle(name: transfer.displayName)), isPresented: $confirmsStop) {
				Button(String(localized: L10n.Button.cancel), role: .cancel) {}
					.keyboardShortcut(.defaultAction)
				Button(String(localized: L10n.Mac.stopSharing), role: .destructive) {
					model.stopSharing(transferId: transferId)
				}
			} message: {
				Text(stopMessage)
			}
			.dialogIcon(BrandMark.image(size: 64, colorScheme: colorScheme))
			.sheet(isPresented: $showsLargeCode) {
				MacLargeCodeSheet(transfer: transfer)
			}
		}
	}

	@ViewBuilder
	private func header(_ transfer: Transfer) -> some View {
		HStack(alignment: .top, spacing: 16) {
			Button { showsLargeCode = true } label: {
				MacQRCard(transfer: transfer, size: 168)
			}
			.buttonStyle(.plain)
			.disabled(!transfer.hasReadyInvitation)
			.help(String(localized: L10n.Transfer.qrAccessibility))
			VStack(alignment: .leading, spacing: 2) {
				Text(transfer.displayName)
					.font(.system(size: 15, weight: .semibold))
					.lineLimit(2)
				Text(verbatim: "\(L10n.Mac.itemCount(count: Int(transfer.fileCount))), \(formatBytes(transfer.totalSize))").font(.caption).foregroundStyle(.secondary)
				Text(isActive ? invitationStatusLine(receivers: receivers, transfer: transfer) : String(localized: statusLabelKey(transfer.status)))
					.font(.caption.weight(.medium))
					.foregroundStyle(isActive ? colors.accent : .secondary)
					.padding(.top, 6)
				if case .ready(let ticket) = transfer.invitationPresentation, isActive {
					VStack(alignment: .leading, spacing: 8) {
						Button {
							actions.exportInvitation(ticket: ticket, transferName: transfer.transferName ?? "") {
								model.onInvitationResult(.export, $0)
							}
						} label: {
							Text(String(localized: L10n.Mac.saveInvitationFile)).frame(maxWidth: .infinity)
						}
						Button {
							actions.shareInvitation(ticket: ticket, transferName: transfer.transferName ?? "") {
								model.onInvitationResult(.share, $0)
							}
						} label: {
							Text(String(localized: L10n.Button.shareEllipsis)).frame(maxWidth: .infinity)
						}
					}
					.frame(width: 172)
					.padding(.top, 16)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.top, 2)
		}
	}

	@ViewBuilder
	/// Who may receive, changeable while the share runs; receivers already approved keep going.
	private func accessRow(_ transfer: Transfer) -> some View {
		MacFormRow(label: String(localized: L10n.Mac.whoCanReceive)) {
			VStack(alignment: .leading, spacing: 4) {
				Picker(String(localized: L10n.Mac.whoCanReceive), selection: Binding(
					get: { transfer.accessPolicy },
					set: { policy in
						guard policy != transfer.accessPolicy else { return }
						model.changeAccessPolicy(transferId: transfer.transferId, to: policy)
					}
				)) {
					Text(String(localized: L10n.Send.accessApproval)).tag(ShareAccessPolicy.requireApproval)
					Text(String(localized: L10n.Send.accessAnyone)).tag(ShareAccessPolicy.anyoneWithTransfer)
				}
				.pickerStyle(.radioGroup)
				.tint(colors.accent)
				.labelsHidden()
				if transfer.accessPolicy == .anyoneWithTransfer {
					MacCaution(text: String(localized: L10n.Mac.anyoneCaution))
						.padding(.leading, 20)
				}
			}
		}
	}

	private func receiversGroup(_ transfer: Transfer) -> some View {
		MacGroup(header: String(localized: L10n.Transfer.receiversTitle)) {
			if receivers.isEmpty {
				Text(String(localized: L10n.Mac.nobodyOpened))
					.font(.caption)
					.foregroundStyle(.secondary)
					.macRow()
			} else {
				ForEach(receivers) { receiver in
					MacReceiverRow(
						receiver: receiver,
						progress: progress(for: receiver, transfer: transfer),
						totalSize: transfer.totalSize,
						isResponding: approvals.state.respondingIds.contains(receiver.id),
						onDecline: { model.cancelReceiver(requestId: receiver.id) },
						onAllow: { model.acceptReceiver(requestId: receiver.id) }
					)
				}
			}
		}
	}

	private func progress(for receiver: ReceiverRequestModel, transfer: Transfer) -> TransferProgress? {
		model.receiverProgress(for: receiver, of: transfer)
	}

	private var stopMessage: String {
		if let receiving = receivers.first(where: { $0.status == .accepted }) {
			return L10n.Mac.stopSharingReceiving(device: receiving.displayName)
		}
		return String(localized: L10n.Mac.stopSharingBody)
	}
}

extension Transfer {
	var hasReadyInvitation: Bool {
		if case .ready = invitationPresentation { return true }
		return false
	}
}

/// One receiver: Decline and Allow while it waits, a bar while it receives,
/// a check once it has the files.
private struct MacReceiverRow: View {
	@Environment(\.vniColors) private var colors
	let receiver: ReceiverRequestModel
	let progress: TransferProgress?
	let totalSize: UInt64
	let isResponding: Bool
	let onDecline: () -> Void
	let onAllow: () -> Void

	var body: some View {
		HStack(spacing: 10) {
			MacDeviceSymbol(symbol: receiver.receiverKind.symbol)
			MacTitleSubtitle(title: receiver.displayName, subtitle: subtitle)
			trailing
		}
		.macRow()
	}

	@ViewBuilder
	private var trailing: some View {
		switch receiver.status {
		case .requested:
			HStack(spacing: 8) {
				Button(String(localized: L10n.Button.refuse), action: onDecline)
				Button(String(localized: L10n.Button.approve), action: onAllow)
			}
			.controlSize(.small)
			.disabled(isResponding)
		case .accepted where progress != nil:
			ProgressView().controlSize(.small)
		case .accepted:
			EmptyView()
		case .completed:
			Image(systemSymbol: .checkmarkCircle)
				.foregroundStyle(colors.success)
				.font(.system(size: 16))
				.finishPulse()
				.accessibilityLabel(String(localized: L10n.Transfer.receiverCompleted))
		case .refused, .expired, .failed, .unknown:
			EmptyView()
		}
	}

	private var subtitle: String {
		switch receiver.status {
		case .requested: return String(localized: L10n.Mac.wantsToReceive)
		case .accepted:
			guard let progress, let detail = progress.detail else { return String(localized: L10n.Transfer.receiverAccepted) }
			return L10n.Format.separatedPair(first: String(localized: progress.labelKey), second: detail)
		case .completed: return String(localized: L10n.Transfer.receiverCompleted)
		case .refused, .expired, .failed, .unknown:
			return receiver.status.outcomeTextKey.map { String(localized: $0) } ?? ""
		}
	}
}

/// The QR code on white, so every scanner reads it in dark mode too.
struct MacQRCard: View {
	let transfer: Transfer
	let size: CGFloat

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
		Group {
			switch transfer.invitationPresentation {
			case .ready(let ticket):
				if let image = QRCode.generate(from: ticket) {
					image.interpolation(.none).resizable().scaledToFit()
						.accessibilityLabel(Text(String(localized: L10n.Transfer.qrAccessibility)))
				} else {
					Image(systemSymbol: .qrcode).font(.system(size: 36)).foregroundStyle(.black.opacity(0.5))
				}
			case .preparing:
				ProgressView().controlSize(.small)
			case .unavailable:
				Image(systemSymbol: .qrcode).font(.system(size: 36)).foregroundStyle(.black.opacity(0.25))
			}
		}
		.frame(width: size, height: size)
		.padding(10)
		.background(Color.white, in: shape)
		.overlay(shape.strokeBorder(Color.black.opacity(0.1), lineWidth: 0.5))
	}
}

/// A 280 pt code that scans from further away. Done or Esc closes it.
private struct MacLargeCodeSheet: View {
	@Environment(\.dismiss) private var dismiss
	let transfer: Transfer

	var body: some View {
		VStack(spacing: 12) {
			MacQRCard(transfer: transfer, size: 280)
			Text(transfer.displayName).fontWeight(.semibold)
			Text(String(localized: L10n.Mac.scanHint)).font(.caption).foregroundStyle(.secondary)
			HStack {
				Spacer()
				Button(String(localized: L10n.Common.done)) { dismiss() }
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
			}
			.padding(.top, 8)
		}
		.padding(MacMetrics.margin)
		.frame(width: 360)
	}
}
#endif
