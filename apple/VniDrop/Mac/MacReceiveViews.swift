#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI
import UniformTypeIdentifiers

/// Receive: drop or choose the invitation file.
struct MacReceiveOpenView: View {
	@ObservedObject var model: ReceiveModel
	@State private var actions: ReceiveInvitationActions = makeReceiveInvitationActions()
	@State private var isTargeted = false

	var body: some View {
		VStack(spacing: 0) {
			VStack(alignment: .leading, spacing: MacMetrics.groupSpacing) {
				if let failure = model.state.failure {
					MacInlineError(
						title: String(localized: L10n.Mac.invitationErrorTitle),
						message: failure.message.resolved()
					)
				}
				MacDropZone(isTargeted: isTargeted) {
					MacZoneHeading(
						symbol: .docText,
						title: String(localized: L10n.Mac.openInvitationTitle),
						message: String(localized: L10n.Mac.openInvitationBody)
					)
					Button(String(localized: L10n.Mac.chooseInvitationFile), action: pick)
						.prominentButtonStyle()
						.controlSize(.large)
						.keyboardShortcut(.defaultAction)
						.padding(.top, 12)
						.disabled(model.state.isInspecting)
				}
				.padding(.top, 16)
				.dropDestination(for: URL.self) { urls, _ in
					open(urls)
				} isTargeted: { isTargeted = $0 }
				Text(String(localized: L10n.Mac.receiveNote))
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
					.padding(.horizontal, 2)
				Spacer(minLength: 0)
			}
			.padding(.horizontal, MacMetrics.margin)
			.padding(.top, 14)
			MacFooter {
				Button(String(localized: L10n.Button.cancel), action: model.dismissAcquisition)
					.keyboardShortcut(.cancelAction)
			}
		}
	}

	private func pick() {
		actions.pickInvitation { result in
			if case .failure(let error) = result, error.isUserCancellation { return }
			model.onInvitationResult(.invitationFile, result)
		}
	}

	private func open(_ urls: [URL]) -> Bool {
		guard urls.count == 1, let url = urls.first, !url.hasDirectoryPath else { return false }
		Task {
			let result = await Task.detached { Result { try readInvitationFile(url) } }.value
			model.onInvitationResult(.invitationFile, result)
		}
		return true
	}
}

/// Who is sending, what is coming and where it goes. Receive is the default
/// button; a failed attempt shows its error inline with Try Again.
struct MacReceiveReviewView: View {
	@ObservedObject var model: ReceiveModel
	@ObservedObject var settingsModel: SettingsModel
	let savedDevices: [SavedDeviceModel]

	private var state: ReceiveState { model.state }
	private var metadata: TransferMetadataModel? { state.inspection?.metadata }
	private var senderName: String {
		if let name = metadata?.senderName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return name }
		return String(localized: L10n.Transfer.nearbyDevice)
	}
	private var failure: ReceiveFailure? {
		if case .download = state.failure?.kind { return state.failure }
		return nil
	}

	var body: some View {
		VStack(spacing: 0) {
			ScrollView {
				VStack(alignment: .leading, spacing: MacMetrics.groupSpacing) {
					if let failure {
						if failure.canRetry {
							MacInlineError(
								title: L10n.Mac.cantReach(device: senderName),
								message: String(localized: L10n.Mac.cantReachBody)
							)
						} else {
							MacInlineError(
								title: String(localized: L10n.Mac.receiveErrorTitle),
								message: failure.message.resolved()
							)
						}
					}
					if let metadata {
						sender(metadata)
						MacGroup {
							HStack(spacing: 10) {
								MacTransferIcon(fileName: metadata.transferName, isMultiple: metadata.fileCount > 1)
								Text(metadata.transferName.isEmpty ? String(localized: L10n.Receive.unknownTransfer) : metadata.transferName)
									.lineLimit(1)
									.truncationMode(.middle)
									.frame(maxWidth: .infinity, alignment: .leading)
								Text(formatBytes(metadata.totalSize)).font(.caption).foregroundStyle(.secondary)
							}
							.macRow()
						}
						MacFormRow(label: String(localized: L10n.Mac.saveTo)) {
							VStack(alignment: .leading, spacing: 4) {
								MacReceiveFolderMenu(settingsModel: settingsModel)
								if state.folderAccessStatus != .writable {
									Text(String(localized: L10n.Macos.folderAccessHint))
										.font(.caption)
										.foregroundStyle(.secondary)
										.fixedSize(horizontal: false, vertical: true)
								}
							}
						}
					} else {
						HStack {
							Spacer()
							ProgressView().controlSize(.small)
							Spacer()
						}
						.padding(.top, 80)
					}
				}
				.padding(.horizontal, MacMetrics.margin)
				.padding(.top, 14)
			}
			.scrollBounceBehavior(.basedOnSize)
			MacFooter {
				Button(String(localized: L10n.Button.cancel), action: model.dismissAcquisition)
					.keyboardShortcut(.cancelAction)
					.disabled(state.isReceiving)
				if let failure, failure.canRetry {
					Button(String(localized: L10n.Mac.tryAgain), action: model.retryFailedReceive)
						.prominentButtonStyle()
						.keyboardShortcut(.defaultAction)
				} else {
					Button(String(localized: L10n.Button.receive), action: model.receive)
						.prominentButtonStyle()
						.keyboardShortcut(.defaultAction)
						.disabled(!state.canReceive(coreInitialized: model.coreState.isInitialized))
				}
			}
		}
		.platformPickers(settingsModel: settingsModel)
	}

	private func sender(_ metadata: TransferMetadataModel) -> some View {
		HStack(spacing: 12) {
			Image(systemSymbol: metadata.senderPlatform.symbol)
				.font(.system(size: 20))
				.foregroundStyle(.secondary)
				.frame(width: 40, height: 40)
				.macCard()
			VStack(alignment: .leading, spacing: 1) {
				Text(senderName).fontWeight(.semibold).lineLimit(1)
				Text(L10n.Mac.isSharing(
					items: L10n.Mac.itemCount(count: Int(metadata.fileCount)), size: formatBytes(metadata.totalSize)
				))
				.font(.caption)
				.foregroundStyle(.secondary)
			}
		}
	}
}

/// “Save to:” as a pop-up: the folder in use, Downloads, and Other….
struct MacReceiveFolderMenu: View {
	@ObservedObject var settingsModel: SettingsModel

	var body: some View {
		Menu {
			if !settingsModel.isUsingDefaultReceiveFolder {
				Button(macDownloadsName, action: settingsModel.resetReceiveFolder)
			}
			Button(String(localized: L10n.Mac.chooseFolder), action: settingsModel.chooseReceiveFolder)
		} label: {
			Label(settingsModel.state.receiveFolder?.displayName ?? macDownloadsName,
				systemSymbol: .folder)
		}
		.fixedSize()
		.disabled(settingsModel.state.isValidatingFolder)
	}
}

/// The Downloads folder as Finder names it in the user’s language.
var macDownloadsName: String {
	guard let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return "Downloads" }
	return FileManager.default.displayName(atPath: url.path)
}

/// Waiting for the sender to allow, receiving with one bar, then the result.
struct MacReceivingView: View {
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
			VStack(spacing: 0) {
				content(transfer)
				MacFooter {
					if transfer.status == .done {
						Button(String(localized: L10n.Mac.receiveMore)) {
							model.closeTransferDetails()
							model.openAcquisition()
						}
					}
				} trailing: {
					switch transfer.status {
					case .receiving:
						Button(String(localized: L10n.Button.cancel), action: model.cancelActiveReceive)
							.keyboardShortcut(.cancelAction)
					default:
						Button(String(localized: L10n.Common.done), action: model.closeTransferDetails)
							.prominentButtonStyle()
							.keyboardShortcut(.defaultAction)
					}
				}
			}
			.task(id: "\(transfer.status)") {
				if transfer.status == .receiving, startedAt == nil { startedAt = .now }
				files = await model.transferFiles(transferId)
			}
		}
	}

	@ViewBuilder
	private func content(_ transfer: Transfer) -> some View {
		let sender = TransferPresenter.senderName(transfer, model: model, savedDevices: savedDevices)
			?? String(localized: L10n.Transfer.nearbyDevice)
		switch transfer.status {
		case .receiving where isAwaitingSenderApproval(events: model.coreState.events, transferId: transferId):
			centered {
				ProgressView().controlSize(.regular).padding(.bottom, 8)
				Text(L10n.Mac.waitingToAllow(device: sender)).font(.system(size: 17, weight: .semibold))
				Text(String(localized: L10n.Mac.waitingToAllowBody)).font(.caption).foregroundStyle(.secondary)
			}
		case .receiving, .importing, .sharing:
			centered {
				MacTransferIcon(fileName: transfer.transferName, isMultiple: transfer.fileCount > 1, size: 56)
					.padding(.bottom, 4)
				Text(L10n.Live.activityReceivingFrom(device: sender)).font(.system(size: 17, weight: .semibold))
				MacProgressBar(fraction: progress?.progress ?? 0)
					.frame(width: 300)
					.padding(.top, 10)
					.padding(.bottom, 2)
				Text(progressLine(transfer)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
			}
		case .done:
			ScrollView {
				VStack(alignment: .leading, spacing: MacMetrics.groupSpacing) {
					VStack(spacing: 6) {
						Image(systemSymbol: .checkmarkCircle)
							.font(.system(size: 44, weight: .light))
							.foregroundStyle(colors.success)
						Text(L10n.Mac.itemsReceived(count: Int(transfer.fileCount)))
							.font(.system(size: 17, weight: .semibold))
						if let folder = model.state.receiveFolder?.displayName {
							Text(L10n.Receive.savedToLocation(location: folder)).font(.caption).foregroundStyle(.secondary)
						}
					}
					.frame(maxWidth: .infinity)
					.padding(.top, 12)
					if !files.isEmpty {
						MacGroup {
							ForEach(Array(files.enumerated()), id: \.offset) { _, file in
								HStack(spacing: 10) {
									MacTransferIcon(fileName: file.name)
									Text(file.name).lineLimit(1).truncationMode(.middle)
										.frame(maxWidth: .infinity, alignment: .leading)
									Text(formatBytes(file.size)).font(.caption).foregroundStyle(.secondary)
								}
								.macRow()
							}
						}
					}
					if model.canShowReceivedFiles {
						Button(String(localized: L10n.Apple.showInFinder)) { model.showReceivedFiles(of: transfer) }
					}
				}
				.padding(.horizontal, MacMetrics.margin)
				.padding(.top, 14)
			}
			.scrollBounceBehavior(.basedOnSize)
		case .failed, .cancelled, .stopped:
			centered {
				Image(systemSymbol: .exclamationmarkCircle)
					.font(.system(size: 44, weight: .light))
					.foregroundStyle(.secondary)
				Text(String(localized: statusLabelKey(transfer.status))).font(.system(size: 17, weight: .semibold))
				Text(transfer.displayName).font(.caption).foregroundStyle(.secondary)
			}
		}
	}

	private func centered<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
		VStack(spacing: 6) { content() }
			.multilineTextAlignment(.center)
			.frame(maxWidth: .infinity, maxHeight: .infinity)
			.padding(.horizontal, MacMetrics.margin)
	}

	/// “58.8 of 96.4 MB · About 20 seconds left”, the estimate from the average
	/// rate since the bar started.
	private func progressLine(_ transfer: Transfer) -> String {
		let total = transfer.totalSize
		guard let fraction = progress?.progress, total > 0 else {
			return String(localized: progress?.labelKey ?? L10n.Progress.connecting)
		}
		let done = UInt64(Double(total) * fraction)
		let bytes = L10n.Saved.devicesTransferProgress(verified: formatBytes(done), total: formatBytes(total))
		guard let startedAt, fraction > 0.02, fraction < 1 else { return bytes }
		let elapsed = Date.now.timeIntervalSince(startedAt)
		let remaining = elapsed / fraction * (1 - fraction)
		let formatter = DateComponentsFormatter()
		formatter.unitsStyle = .full
		formatter.allowedUnits = remaining >= 60 ? [.hour, .minute] : [.second]
		formatter.maximumUnitCount = 1
		guard let time = formatter.string(from: max(1, remaining.rounded())) else { return bytes }
		return L10n.Format.separatedPair(first: bytes, second: L10n.Mac.timeLeft(time: time))
	}
}
#endif
