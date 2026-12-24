#if os(iOS)
import SFSafeSymbols
import SwiftUI

/// The receive sheet: the review of an invitation, then the transfer it
/// starts, in one sheet.
struct PhoneReceiveSheet: View {
	@ObservedObject var model: ReceiveModel
	@ObservedObject var settingsModel: SettingsModel
	let savedDevices: [SavedDeviceModel]
	let onScanAgain: () -> Void

	private var reviewing: Bool {
		model.state.isAcquisitionOpen && (!model.state.ticket.isEmpty || model.state.failure != nil)
	}

	var body: some View {
		NavigationStack {
			Group {
				if reviewing {
					PhoneReceiveReviewView(model: model, settingsModel: settingsModel, onScanAgain: onScanAgain)
						.motionTransition()
				} else if let id = model.state.selectedTransferId {
					PhoneReceivingView(model: model, savedDevices: savedDevices, transferId: id)
						.motionTransition()
				}
			}
			.motionChange(value: reviewing)
		}
		.interactiveDismissDisabled(model.state.isInspecting)
	}
}

/// Review: who is sending, what, and where it goes. Receive trailing; a
/// failure stays inline.
struct PhoneReceiveReviewView: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: ReceiveModel
	@ObservedObject var settingsModel: SettingsModel
	let onScanAgain: () -> Void
	@ScaledMetric(relativeTo: .headline) private var senderIconSize: CGFloat = 22

	private var state: ReceiveState { model.state }
	private var metadata: TransferMetadataModel? { state.inspection?.metadata }
	private var senderName: String {
		if let name = metadata?.senderName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return name }
		return String(localized: L10n.Transfer.nearbyDevice)
	}

	var body: some View {
		List {
			if let failure = state.failure {
				Section { errorCard(failure) }
					.listRowBackground(Color.clear)
					.listRowInsets(EdgeInsets())
			}
			if let metadata {
				Section { sender(metadata) }
					.listRowBackground(Color.clear)
					.listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
				Section {
					HStack(spacing: 12) {
						PhoneTransferThumb(name: metadata.transferName, fileCount: metadata.fileCount)
						PhoneRowText(
							title: metadata.transferName.isEmpty ? String(localized: L10n.Receive.unknownTransfer) : metadata.transferName,
							subtitle: formatBytes(metadata.totalSize)
						)
					}
				}
				Section {
					// iOS saves into the app's own folder and offers no other, so this is a fact, not a control.
					LabeledContent(String(localized: L10n.Ios.saveTo), value: state.receiveFolder?.displayName ?? "")
				} footer: {
					if state.folderAccessStatus != .writable {
						Text(String(localized: L10n.Macos.folderAccessHint))
					}
				}
			} else if state.isInspecting {
				Section {
					HStack { Spacer(); ProgressView(); Spacer() }
				}
				.listRowBackground(Color.clear)
			}
		}
		.listStyle(.insetGrouped)
		.navigationTitle(Text(String(localized: L10n.Ios.review)))
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .cancellationAction) {
				Button(role: .cancel, action: model.dismissAcquisition) {
					Label(String(localized: L10n.Button.close), systemSymbol: .xmark)
				}
			}
			ToolbarItem(placement: .confirmationAction) {
				Button(role: .confirm, action: model.receive) {
					Text(String(localized: L10n.Button.receive))
				}
				.disabled(state.failure != nil || !state.canReceive(coreInitialized: model.coreState.isInitialized))
			}
		}
		.presentationDetents(metadata == nil && state.failure != nil ? [.medium] : [.medium, .large])
		.platformPickers(settingsModel: settingsModel)
	}

	@ViewBuilder
	private func errorCard(_ failure: ReceiveFailure) -> some View {
		switch failure.kind {
		case .download where failure.canRetry:
			PhoneErrorCard(
				title: L10n.Mac.cantReach(device: senderName),
				message: String(localized: L10n.Mac.cantReachBody),
				actionTitle: String(localized: L10n.Mac.tryAgain),
				action: model.retryFailedReceive
			)
		case .download:
			PhoneErrorCard(title: String(localized: L10n.Mac.receiveErrorTitle), message: failure.message.resolved())
		default:
			PhoneErrorCard(
				title: String(localized: L10n.Mac.invitationErrorTitle),
				message: failure.message.resolved(),
				actionTitle: String(localized: L10n.Mac.tryAgain),
				action: onScanAgain
			)
		}
	}

	private func sender(_ metadata: TransferMetadataModel) -> some View {
		let scale = PhoneRowArtwork.capped(senderIconSize, regular: 22) / 22
		return HStack(spacing: 14) {
			Image(systemSymbol: metadata.senderKind.symbol)
				.font(.system(size: 22 * scale))
				.frame(width: 50 * scale, height: 50 * scale)
				.background(Color(.secondarySystemGroupedBackground), in: Circle())
			VStack(alignment: .leading, spacing: 2) {
				Text(senderName).font(.headline).lineLimit(1)
				Text(L10n.Mac.isSharing(
					items: L10n.Mac.itemCount(count: Int(metadata.fileCount)), size: formatBytes(metadata.totalSize)
				))
				.font(.subheadline)
				.foregroundStyle(.secondary)
			}
		}
	}
}

/// Receiving with one bar, then the result. Swiping down hides the sheet; the
/// transfer keeps going.
struct PhoneReceivingView: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: ReceiveModel
	let savedDevices: [SavedDeviceModel]
	let transferId: UInt64

	@State private var files: [TransferFileModel] = []
	@State private var startedAt: Date?

	private var transfer: Transfer? {
		model.coreState.transfers.first { $0.direction == .receive && $0.transferId == transferId }
	}
	private var progress: TransferProgress? {
		progressForTransfer(events: model.coreState.events, transferId: transferId)
	}

	var body: some View {
		if let transfer {
			content(transfer)
				.id(stage(transfer))
				.motionTransition()
				.motionChange(value: stage(transfer))
				.sensoryFeedback(trigger: transfer.status) { _, new in
					switch new {
					case .done: .success
					case .failed: .error
					default: nil
					}
				}
				.navigationTitle(Text(title(transfer)))
				.navigationBarTitleDisplayMode(.inline)
				.toolbar {
					if transfer.status == .receiving {
						ToolbarItem(placement: .topBarTrailing) {
							Button(String(localized: L10n.Button.cancel), action: model.cancelActiveReceive)
						}
					} else {
						ToolbarItem(placement: .confirmationAction) {
							Button(role: .confirm, action: model.closeTransferDetails) {
								Label(String(localized: L10n.Common.done), systemSymbol: .checkmark)
							}
						}
					}
				}
				.presentationDetents(transfer.status == .done ? [.medium, .large] : [.medium, .large])
				.task(id: "\(transfer.status)") {
					if transfer.status == .receiving, startedAt == nil { startedAt = .now }
					files = await model.transferFiles(transferId)
				}
		}
	}

	/// Which of the sheet's layouts shows; a change between them animates.
	private func stage(_ transfer: Transfer) -> String {
		let waiting = transfer.status == .receiving
			&& isAwaitingSenderApproval(events: model.coreState.events, transferId: transferId)
		return waiting ? "waiting" : "\(transfer.status)"
	}

	private func title(_ transfer: Transfer) -> String {
		transfer.status == .receiving ? String(localized: L10n.Status.receiving) : ""
	}

	@ViewBuilder
	private func content(_ transfer: Transfer) -> some View {
		let sender = TransferPresenter.senderName(transfer, model: model, savedDevices: savedDevices)
			?? String(localized: L10n.Transfer.nearbyDevice)
		switch transfer.status {
		case .receiving where isAwaitingSenderApproval(events: model.coreState.events, transferId: transferId):
			centered {
				ProgressView().padding(.bottom, 8)
				Text(L10n.Mac.waitingToAllow(device: sender)).font(.title3.weight(.semibold))
				Text(String(localized: L10n.Mac.waitingToAllowBody)).font(.subheadline).foregroundStyle(.secondary)
			}
		case .receiving, .importing, .sharing:
			List {
				Section {
					VStack(alignment: .leading, spacing: 10) {
						Text(L10n.Live.activityReceivingFrom(device: sender)).font(.headline)
						PhoneBar(fraction: progress?.progress ?? 0, height: 6)
						let parts = receiveProgressParts(total: transfer.totalSize, progress: progress, startedAt: startedAt)
						HStack {
							Text(parts.bytes)
								.rollingDigits(value: parts.bytes)
							Spacer()
							if let timeLeft = parts.timeLeft { Text(timeLeft) }
						}
						.font(.subheadline)
						.foregroundStyle(.secondary)
						.monospacedDigit()
					}
				}
				// Keeps the standard insets: the list clips rows to its rounded corners even with
				// a clear background, so text near the edge loses part of its first letter.
				.listRowBackground(Color.clear)
				fileSection
			}
			.listStyle(.insetGrouped)
		case .done:
			centered {
				Image(systemSymbol: .checkmarkCircle)
					.font(.system(size: 64, weight: .light))
					.foregroundStyle(colors.success)
					.finishPulse()
					.padding(.bottom, 8)
				Text(L10n.Ios.itemsReceived(count: Int(transfer.fileCount))).font(.title2.bold())
				if let folder = model.state.receiveFolder?.displayName {
					Text(L10n.Ios.savedInFiles(folder: folder)).font(.subheadline).foregroundStyle(.secondary)
				}
				if model.canShowReceivedFiles {
					Button { model.showReceivedFiles(of: transfer) } label: {
						Text(String(localized: L10n.Ios.showInFiles)).frame(maxWidth: 260)
					}
					.prominentButtonStyle()
					.buttonBorderShape(.capsule)
					.controlSize(.extraLarge)
					.fontWeight(.semibold)
					.padding(.top, 18)
				}
			}
		case .failed, .cancelled, .stopped:
			centered {
				Image(systemSymbol: .exclamationmarkCircle)
					.font(.system(size: 56, weight: .light))
					.foregroundStyle(.secondary)
					.padding(.bottom, 8)
				Text(String(localized: statusLabelKey(transfer.status))).font(.title3.weight(.semibold))
				Text(transfer.displayName).font(.subheadline).foregroundStyle(.secondary)
			}
		}
	}

	@ViewBuilder
	private var fileSection: some View {
		if !files.isEmpty {
			Section {
				ForEach(Array(files.enumerated()), id: \.offset) { _, file in
					HStack(spacing: 12) {
						PhoneTransferThumb(name: file.name)
						PhoneRowText(title: file.name, subtitle: formatBytes(file.size))
					}
				}
			}
		}
	}

	private func centered<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
		VStack(spacing: 4) { content() }
			.multilineTextAlignment(.center)
			.frame(maxWidth: .infinity, maxHeight: .infinity)
			.padding(.horizontal, 24)
	}
}
#endif
