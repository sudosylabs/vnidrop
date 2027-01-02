#if os(iOS)
import SFSafeSymbols
import SwiftUI

/// The send sheet: the review while the composer is open, then the invitation
/// it creates, in one sheet so it doesn't close in between.
struct PhoneSendSheet: View {
	@ObservedObject var model: SendModel
	@ObservedObject var approvals: ApprovalCoordinator

	private var transfer: Transfer? {
		guard !model.state.isComposerOpen, let id = model.state.selectedTransferId else { return nil }
		return model.coreState.transfers.first { $0.direction == .send && $0.transferId == id }
	}

	var body: some View {
		NavigationStack {
			Group {
				if let transfer {
					PhoneInvitationView(model: model, approvals: approvals, transfer: transfer)
						.motionTransition()
				} else {
					PhoneSendReviewView(model: model)
						.motionTransition()
				}
			}
			.motionChange(value: transfer?.transferId)
		}
		.interactiveDismissDisabled(model.state.isSharing)
	}
}

/// Send: the picked files and who can receive them. Close leading, Create
/// trailing.
struct PhoneSendReviewView: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SendModel

	private var state: SendState { model.state }
	private var totalSize: UInt64 { state.selectedFiles.compactMap(\.sizeBytes).reduce(0, +) }

	var body: some View {
		List {
			Section {
				ForEach(state.selectedFiles) { file in
					HStack(spacing: 12) {
						PhoneTransferThumb(thumbnail: file.thumbnailData, name: file.displayName, isFolder: file.isDirectory)
						PhoneRowText(title: file.displayName, subtitle: subtitle(file))
					}
					.deleteDisabled(state.selectedFiles.count < 2 || state.isSharing)
				}
				.onDelete { offsets in
					for value in offsets.map({ state.selectedFiles[$0].value }) { model.removeSelectedFile(value) }
				}
			} header: {
				Text(header)
			}
			Section {
				policyRow(.requireApproval, title: String(localized: L10n.Ios.askMeFirst))
				policyRow(.anyoneWithTransfer, title: String(localized: L10n.Send.accessAnyone))
			} header: {
				Text(String(localized: L10n.Send.accessTitle))
			} footer: {
				if state.accessPolicy == .anyoneWithTransfer {
					Label {
						Text(String(localized: L10n.Mac.anyoneCaution))
					} icon: {
						Image(systemSymbol: .exclamationmarkTriangle).foregroundStyle(colors.warning)
					}
				} else {
					Text(String(localized: L10n.Send.accessApprovalDescription))
				}
			}
		}
		.listStyle(.insetGrouped)
		.headerProminence(.increased)
		.disabled(state.isSharing)
		.navigationTitle(Text(String(localized: L10n.Send.title)))
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .cancellationAction) {
				Button(role: .cancel, action: model.dismissComposer) {
					Label(String(localized: L10n.Button.close), systemSymbol: .xmark)
				}
				.disabled(state.isSharing)
			}
			ToolbarItem(placement: .confirmationAction) {
				Button(role: .confirm, action: model.createShare) {
					if state.isSharing {
						ProgressView()
					} else {
						Text(String(localized: L10n.Button.create))
					}
				}
				.disabled(!state.canCreateShare(coreInitialized: model.coreState.isInitialized))
			}
		}
		.sendPickers(model: model)
	}

	private var header: String {
		let count = L10n.Ios.itemsHeader(count: state.selectedFiles.count)
		return totalSize > 0 ? L10n.Format.separatedPair(first: count, second: formatBytes(totalSize)) : count
	}

	private func subtitle(_ file: PickedShareFile) -> String {
		if file.isDirectory { return String(localized: L10n.Send.folderLabel) }
		return file.sizeBytes.map { formatBytes($0) } ?? String(localized: L10n.Send.fileSizeUnknown)
	}

	private func policyRow(_ policy: ShareAccessPolicy, title: String) -> some View {
		Button {
			withAnimation(.snappy) { model.setAccessPolicy(policy) }
		} label: {
			HStack {
				Text(title).foregroundStyle(.primary)
				Spacer()
				if state.accessPolicy == policy {
					Image(systemSymbol: .checkmark).fontWeight(.semibold).foregroundStyle(colors.accent)
				}
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(state.accessPolicy == policy ? .isSelected : [])
	}
}

/// The invitation: the QR code on white, Share Invitation and Save to Files,
/// then the receivers.
struct PhoneInvitationView: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SendModel
	@ObservedObject var approvals: ApprovalCoordinator
	let transfer: Transfer

	@State private var actions: TransferShareActions = makePlatformShareActions()

	private var receivers: [ReceiverRequestModel] {
		(model.receiversByTransfer[transfer.transferId] ?? []).sorted { $0.requestedAt < $1.requestedAt }
	}

	var body: some View {
		List {
			Section { header }
				.listRowBackground(Color.clear)
				.listRowInsets(EdgeInsets())
			if isActive {
				// Who may receive, changeable while the share runs; approved receivers keep going.
				Section {
					accessRow(.requireApproval, title: String(localized: L10n.Ios.askMeFirst))
					accessRow(.anyoneWithTransfer, title: String(localized: L10n.Send.accessAnyone))
				} header: {
					Text(String(localized: L10n.Send.accessTitle))
				} footer: {
					if transfer.accessPolicy == .anyoneWithTransfer {
						Label {
							Text(String(localized: L10n.Mac.anyoneCaution))
						} icon: {
							Image(systemSymbol: .exclamationmarkTriangle).foregroundStyle(colors.warning)
						}
					}
				}
			}
			Section(String(localized: L10n.Transfer.receiversTitle)) {
				if receivers.isEmpty {
					Text(String(localized: L10n.Ios.noReceivers))
						.font(.subheadline)
						.foregroundStyle(.secondary)
				} else {
					ForEach(receivers) { receiver in
						PhoneReceiverRow(
							receiver: receiver,
							progress: progress(for: receiver),
							totalSize: transfer.totalSize,
							isResponding: approvals.state.respondingIds.contains(receiver.id),
							onDecline: { model.cancelReceiver(requestId: receiver.id) },
							onAllow: { model.acceptReceiver(requestId: receiver.id) }
						)
					}
				}
			}
		}
		.listStyle(.insetGrouped)
		.headerProminence(.increased)
		.navigationTitle(Text(String(localized: L10n.Linux.invitation)))
		.navigationBarTitleDisplayMode(.inline)
		.motionChange(value: receivers.map { "\($0.id)-\($0.status)" })
		.sensoryFeedback(.success, trigger: receivers.count { $0.status == .completed }) { old, new in new > old }
		.toolbar {
			ToolbarItem(placement: .confirmationAction) {
				Button(role: .confirm, action: model.closeTransferDetails) {
					Label(String(localized: L10n.Common.done), systemSymbol: .checkmark)
				}
			}
		}
	}

	private var header: some View {
		VStack(spacing: 6) {
			code
				.padding(.bottom, 14)
			Text(transfer.displayName)
				.font(.title3.weight(.semibold))
				.lineLimit(2)
				.multilineTextAlignment(.center)
			Text(subtitle)
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.center)
			if case .ready(let ticket) = transfer.invitationPresentation, isActive {
				PhoneInvitationActions(
					canShare: actions.canUseNativeShare,
					onShare: {
						actions.shareInvitation(ticket: ticket, transferName: transfer.transferName ?? "") {
							model.onInvitationResult(.share, $0)
						}
					},
					onSave: {
						actions.exportInvitation(ticket: ticket, transferName: transfer.transferName ?? "") {
							model.onInvitationResult(.export, $0)
						}
					}
				)
				.tint(colors.accent)
				.padding(.top, 12)
			}
		}
		.frame(maxWidth: .infinity)
		.padding(.vertical, 8)
	}

	private var isActive: Bool { transfer.status == .sharing || transfer.status == .importing }

	private func accessRow(_ policy: ShareAccessPolicy, title: String) -> some View {
		Button {
			guard transfer.accessPolicy != policy else { return }
			model.changeAccessPolicy(transferId: transfer.transferId, to: policy)
		} label: {
			HStack {
				Text(title).foregroundStyle(.primary)
				Spacer()
				if transfer.accessPolicy == policy {
					Image(systemSymbol: .checkmark).fontWeight(.semibold).foregroundStyle(colors.accent)
				}
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(transfer.accessPolicy == policy ? .isSelected : [])
	}

	private var subtitle: String {
		guard isActive else { return String(localized: statusLabelKey(transfer.status)) }
		if transfer.hasReadyInvitationOnPhone { return scanHint }
		return String(localized: L10n.Status.preparing)
	}

	/// “Scan with VniDrop on the other device”, without the Mac sheet's full stop.
	private var scanHint: String {
		let hint = String(localized: L10n.Mac.scanHint)
		return hint.hasSuffix(".") ? String(hint.dropLast()) : hint
	}

	private var code: some View {
		Group {
			switch transfer.invitationPresentation {
			case .ready(let ticket):
				if let image = QRCode.generate(from: ticket) {
					image.interpolation(.none).resizable().scaledToFit()
						.accessibilityLabel(Text(String(localized: L10n.Transfer.qrAccessibility)))
				} else {
					Image(systemSymbol: .qrcode).font(.system(size: 44)).foregroundStyle(.black.opacity(0.5))
				}
			case .preparing:
				ProgressView()
			case .unavailable:
				Image(systemSymbol: .qrcode).font(.system(size: 44)).foregroundStyle(.black.opacity(0.25))
			}
		}
		.frame(width: 190, height: 190)
		.padding(16)
		// Dark on white in dark mode too, so every scanner can read it.
		.background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
	}

	private func progress(for receiver: ReceiverRequestModel) -> TransferProgress? {
		guard receiver.status == .accepted else { return nil }
		return model.receiverProgress(for: receiver, of: transfer)
	}
}

private extension Transfer {
	var hasReadyInvitationOnPhone: Bool {
		if case .ready = invitationPresentation { return true }
		return false
	}
}

/// One receiver: Waiting for you (tap to answer), a bar while it receives, a
/// check once it has the files.
private struct PhoneReceiverRow: View {
	@Environment(\.vniColors) private var colors
	let receiver: ReceiverRequestModel
	let progress: TransferProgress?
	let totalSize: UInt64
	let isResponding: Bool
	let onDecline: () -> Void
	let onAllow: () -> Void
	@ScaledMetric(relativeTo: .body) private var checkSize: CGFloat = 20

	var body: some View {
		HStack(spacing: 12) {
			PhoneDeviceGlyph(symbol: receiver.receiverKind.symbol)
			PhoneRowText(title: receiver.displayName, subtitle: subtitle)
			trailing
		}
		.contextMenu {
			if receiver.status == .requested {
				Button(action: onAllow) { Label(String(localized: L10n.Button.approve), systemSymbol: .checkmark) }
				Button(role: .destructive, action: onDecline) { Label(String(localized: L10n.Button.refuse), systemSymbol: .xmark) }
			}
		}
	}

	@ViewBuilder
	private var trailing: some View {
		switch receiver.status {
		case .requested:
			Text(String(localized: L10n.Ios.waitingForYou))
				.font(.subheadline)
				.foregroundStyle(colors.accent)
		case .accepted where progress != nil:
			ProgressView()
		case .accepted:
			EmptyView()
		case .completed:
			Image(systemSymbol: .checkmarkCircle)
				.font(.system(size: PhoneRowArtwork.capped(checkSize, regular: 20)))
				.foregroundStyle(colors.success)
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
/// Share Invitation and Save to Files: tall capsules side by side, stacked when
/// their labels would not fit on one line each.
struct PhoneInvitationActions: View {
	let canShare: Bool
	let onShare: () -> Void
	let onSave: () -> Void

	var body: some View {
		ViewThatFits(in: .horizontal) {
			HStack(spacing: 10) { buttons }
			VStack(spacing: 10) { buttons }
		}
		.buttonStyle(.bordered)
		.buttonBorderShape(.capsule)
		.controlSize(.large)
		.labelStyle(.titleAndIcon)
		.font(.subheadline.weight(.semibold))
		.lineLimit(1)
	}

	@ViewBuilder private var buttons: some View {
		Button(action: onShare) {
			Label(String(localized: L10n.Button.nativeShare), systemSymbol: .squareAndArrowUp)
				.fixedSize()
				.frame(maxWidth: .infinity)
		}
		.disabled(!canShare)
		Button(action: onSave) {
			Label(String(localized: L10n.Apple.saveToFiles), systemSymbol: .squareAndArrowDown)
				.fixedSize()
				.frame(maxWidth: .infinity)
		}
	}
}
#endif
