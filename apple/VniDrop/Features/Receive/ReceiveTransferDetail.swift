import SwiftUI
import SFSafeSymbols

/// An incoming transfer: live progress while it downloads, then the outcome and
/// where the files went.
struct ReceiveTransferDetail: View {
	@ObservedObject var model: ReceiveModel
	let savedDevices: [SavedDeviceModel]
	/// The file's thumbnail, which the Mac inspector shows beside the name.
	var thumbnail: Data?

	private var transfer: Transfer? {
		guard let id = model.state.selectedTransferId else { return nil }
		return model.coreState.transfers.first { $0.direction == .receive && $0.transferId == id }
	}

	var body: some View {
		if let transfer {
			ReceiveTransferPage(model: model, transfer: transfer, savedDevices: savedDevices, thumbnail: thumbnail)
		}
	}
}

private struct ReceiveTransferPage: View {
	@Environment(\.vniColors) private var colors
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@ObservedObject var model: ReceiveModel
	let transfer: Transfer
	let savedDevices: [SavedDeviceModel]
	let thumbnail: Data?
	@State private var files: [TransferFileModel] = []

	private var isReceiving: Bool { transfer.status == .receiving }
	/// The core records the names once the receive has read them, before the
	/// payload arrives, so reload when the download starts and when it ends.
	private var filesKey: String {
		let found = model.coreState.events.contains {
			$0.transferId == transfer.transferId && $0.eventKind == .foundCollection
		}
		return "\(transfer.transferId)-\(transfer.status)-\(found)-\(progress != nil)"
	}
	private var progress: TransferProgress? {
		isReceiving ? progressForTransfer(events: model.coreState.events, transferId: transfer.transferId) : nil
	}
	private var senderName: String? {
		TransferPresenter.senderName(transfer, model: model, savedDevices: savedDevices)
	}
	private var name: String { transfer.transferName ?? String(localized: L10n.Receive.unknownTransfer) }
	private var sizeSummary: String {
		L10n.Format.separatedPair(
			first: L10n.Transfer.fileCount(count: Int(transfer.fileCount)),
			second: formatBytes(transfer.totalSize)
		)
	}
	private var canRetry: Bool {
		model.state.activeReceiveTransferId == transfer.transferId && model.state.failure?.canRetry == true
	}

	var body: some View {
		page
			.task(id: filesKey) { files = await model.transferFiles(transfer.transferId) }
			.toolbar {
				if transfer.status.isTerminalReceiveHistory {
					ToolbarItem(placement: .primaryAction) {
						Menu {
							Button(role: .destructive) {
								model.requestDeleteHistoryItem(transfer.transferId)
							} label: {
								Label(String(localized: L10n.Button.deleteTransfer), systemSymbol: .trash)
							}
						} label: {
							Label(String(localized: L10n.Button.moreActions), systemSymbol: .ellipsis)
						}
					}
				}
			}
	}

	#if os(iOS)
	private var page: some View {
		List {
			Section { outcome }
				.listRowBackground(Color.clear)
				.listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
			if isReceiving {
				Section { progressCard }
				fileSection(footer: nil)
				Section {
					Button(String(localized: L10n.Button.cancelDownload), role: .destructive, action: model.cancelActiveReceive)
						.frame(maxWidth: .infinity)
				}
			} else if transfer.status == .done {
				if model.canShowReceivedFiles {
					Section {
						Button(action: model.showReceivedFiles) {
							Text(String(localized: L10n.Button.showInFiles))
								.frame(maxWidth: .infinity)
						}
						.prominentButtonStyle()
						.buttonBorderShape(.capsule)
						.controlSize(.large)
						.listRowBackground(Color.clear)
						.listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
					} footer: {
						if files.isEmpty, let folder = model.state.receiveFolder?.displayName {
							Text(L10n.Receive.savedToLocation(location: folder))
						}
					}
				}
				fileSection(footer: (model.state.receiveFolder?.displayName).map { L10n.Receive.savedToLocation(location: $0) })
			} else if transfer.status.isTerminalReceiveHistory {
				Section {
					HStack(spacing: 12) {
						Button(String(localized: L10n.Receive.deleteHistoryItem), role: .destructive) {
							model.requestDeleteHistoryItem(transfer.transferId)
						}
						.buttonStyle(.bordered)
						if canRetry {
							Button(String(localized: L10n.Button.tryAgain), action: model.retryFailedReceive)
								.prominentButtonStyle()
						}
					}
					.buttonBorderShape(.capsule)
					.controlSize(.large)
					.frame(maxWidth: .infinity)
				}
				.listRowBackground(Color.clear)
			}
		}
		.listStyle(.insetGrouped)
		.navigationBarTitleDisplayMode(.inline)
		.navigationTitle(Text(name))
	}

	@ViewBuilder
	private func fileSection(footer: String?) -> some View {
		if !files.isEmpty {
			Section {
				TransferFileRows(files: files)
			} header: {
				Text(String(localized: L10n.Metadata.files))
			} footer: {
				if let footer { Text(footer) }
			}
		}
	}

	private var outcome: some View {
		VStack(spacing: 0) {
			switch transfer.status {
			case .done:
				Image(systemSymbol: .checkmarkCircleFill)
					.font(.system(size: 64))
					.foregroundStyle(.white, colors.success)
					.symbolEffect(.bounce, options: .nonRepeating, isActive: !reduceMotion)
					.transition(.symbolEffect(.automatic))
			case .failed:
				Image(systemSymbol: .exclamationmarkTriangleFill)
					.font(.system(size: 52))
					.foregroundStyle(colors.danger)
			default:
				EmptyView()
			}
			Text(headline)
				.font(.title2.bold())
				.multilineTextAlignment(.center)
				.padding(.top, 14)
			Text(subline)
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.center)
				.padding(.top, 4)
		}
		.frame(maxWidth: .infinity)
		.accessibilityElement(children: .combine)
	}
	#endif

	private var headline: String {
		switch transfer.status {
		case .done: return String(localized: L10n.Status.received)
		case .failed: return String(localized: L10n.Progress.interrupted)
		case .receiving: return String(localized: progress?.labelKey ?? L10n.Progress.downloading)
		case .importing, .sharing, .cancelled, .stopped: return statusLabel(transfer.status)
		}
	}

	private var subline: String {
		guard let senderName else { return sizeSummary }
		let from = L10n.Saved.devicesTransferDirectionIncoming(device: senderName)
		return L10n.Format.separatedPair(first: from, second: sizeSummary)
	}

	#if os(macOS)
	/// The inspector: what it is and who sent it, how it stands, then where it is
	/// saved. It leaves the window title alone.
	private var page: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 0) {
				HStack(spacing: 12) {
					TransferArtwork(
						thumbnail: thumbnail,
						glyph: TransferGlyph(name: transfer.transferName, fileCount: transfer.fileCount),
						size: 44,
						cornerRadius: 8
					)
					VStack(alignment: .leading, spacing: 0) {
						Text(name)
							.font(.system(size: 17, weight: .bold))
							.lineLimit(2)
						Text(subline)
							.font(.subheadline)
							.foregroundStyle(.secondary)
					}
				}
				macStatus.padding(.top, 18)
				if !files.isEmpty {
					Text(String(localized: L10n.Metadata.files))
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(.secondary)
						.padding(EdgeInsets(top: 20, leading: 4, bottom: 6, trailing: 0))
					GroupBox {
						VStack(spacing: 0) {
							TransferFileRows(files: files)
						}
					}
				}
				if let folder = model.state.receiveFolder?.displayName {
					Text(String(localized: L10n.Receive.savingTo))
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(.secondary)
						.padding(EdgeInsets(top: 20, leading: 4, bottom: 6, trailing: 0))
					GroupBox {
						Label {
							Text(folder).lineLimit(1).truncationMode(.middle)
						} icon: {
							Image(systemSymbol: .folderFill).foregroundStyle(Color(red: 0.24, green: 0.62, blue: 0.9))
						}
						.frame(maxWidth: .infinity, alignment: .leading)
						.padding(.vertical, 4)
					}
					Text(String(localized: L10n.Receive.noOverwriteHint))
						.font(.subheadline)
						.foregroundStyle(.secondary)
						.padding(EdgeInsets(top: 6, leading: 4, bottom: 0, trailing: 0))
				}
				if isReceiving {
					Button(String(localized: L10n.Button.cancelDownload), action: model.cancelActiveReceive)
						.padding(.top, 16)
				}
			}
			.padding(.horizontal, 20)
			.padding(.top, 4)
			.padding(.bottom, 24)
			.frame(maxWidth: .infinity, alignment: .leading)
		}
	}

	@ViewBuilder
	private var macStatus: some View {
		switch transfer.status {
		case .receiving:
			progressCard
		case .done:
			VStack(alignment: .leading, spacing: 12) {
				HStack(spacing: 10) {
					Image(systemSymbol: .checkmarkCircleFill)
						.font(.system(size: 22))
						.foregroundStyle(.white, colors.success)
						.symbolEffect(.bounce, options: .nonRepeating, isActive: !reduceMotion)
					VStack(alignment: .leading, spacing: 0) {
						Text(headline).fontWeight(.semibold)
						if let folder = model.state.receiveFolder?.displayName {
							Text(L10n.Receive.savedToLocation(location: folder))
								.font(.subheadline)
								.foregroundStyle(.secondary)
						}
					}
				}
				if model.canShowReceivedFiles {
					Button(String(localized: L10n.Apple.showInFinder), action: model.showReceivedFiles)
						.prominentButtonStyle()
				}
			}
		case .failed, .cancelled, .stopped, .importing, .sharing:
			HStack(alignment: .firstTextBaseline, spacing: 10) {
				Image(systemSymbol: .exclamationmarkTriangleFill)
					.foregroundStyle(.orange)
				VStack(alignment: .leading, spacing: 2) {
					Text(headline).fontWeight(.semibold)
					if transfer.status == .failed {
						Text(String(localized: L10n.Receive.hintUnreachable))
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
					if canRetry {
						Button(String(localized: L10n.Button.tryAgain), action: model.retryFailedReceive)
							.prominentButtonStyle()
							.padding(.top, 8)
					}
				}
			}
		}
	}
	#endif

	@ViewBuilder
	private var progressCard: some View {
		let fraction = progress?.progress
		VStack(alignment: .leading, spacing: 10) {
			// Until bytes arrive the title above already says what is happening.
			if let fraction {
				HStack(alignment: .firstTextBaseline) {
					Text(L10n.Format.percent(percent: Int((fraction * 100).rounded(.down))))
						.font(.system(size: 34, weight: .bold).monospacedDigit())
						.contentTransition(.numericText())
						.animation(.smooth, value: fraction)
					Spacer()
					Text(L10n.Saved.devicesTransferProgress(
						verified: formatBytes(UInt64(Double(transfer.totalSize) * fraction)),
						total: formatBytes(transfer.totalSize)))
						.font(.subheadline.monospacedDigit())
						.foregroundStyle(.secondary)
				}
			}
			if let fraction {
				ProgressView(value: fraction).animation(.smooth, value: fraction)
			} else {
				ProgressView().progressViewStyle(.linear)
			}
			if let detail = progress?.detail {
				Text(detail)
					.font(.subheadline)
					.foregroundStyle(.secondary)
					.lineLimit(1)
					.truncationMode(.middle)
			}
		}
		.padding(.vertical, 6)
	}
}

/// The first few files of a transfer, then a row that reveals the rest.
private struct TransferFileRows: View {
	let files: [TransferFileModel]
	@State private var showsAll = false

	init(files: [TransferFileModel]) {
		self.files = files.withoutSharedFolder
	}

	private static let collapsedCount = 3
	private var hiddenCount: Int { showsAll ? 0 : max(files.count - Self.collapsedCount, 0) }
	private var shown: ArraySlice<TransferFileModel> { files.prefix(files.count - hiddenCount) }

	var body: some View {
		ForEach(Array(shown.enumerated()), id: \.offset) { index, file in
			#if os(macOS)
			if index > 0 { Divider() }
			#endif
			HStack(spacing: 10) {
				Text(file.name)
					.lineLimit(1)
					.truncationMode(.middle)
					.frame(maxWidth: .infinity, alignment: .leading)
				Text(formatBytes(file.size))
					.foregroundStyle(.secondary)
					.monospacedDigit()
			}
			.rowPadding()
			.accessibilityElement(children: .combine)
		}
		if hiddenCount > 0 {
			#if os(macOS)
			Divider()
			#endif
			Button(L10n.Send.moreCount(count: hiddenCount)) { showsAll = true }
				.buttonStyle(.plain)
				.foregroundStyle(.secondary)
				.frame(maxWidth: .infinity, alignment: .leading)
				.rowPadding()
		}
	}
}

private extension View {
	@ViewBuilder
	func rowPadding() -> some View {
		#if os(macOS)
		frame(minHeight: 34).padding(.horizontal, 4)
		#else
		self
		#endif
	}
}

extension Array where Element == TransferFileModel {
	/// A shared folder already names the transfer, so the rows drop it.
	var withoutSharedFolder: [TransferFileModel] {
		guard let folder = first?.name.split(separator: "/", maxSplits: 1).first,
			  allSatisfy({ $0.name.hasPrefix(folder + "/") })
		else { return self }
		return map { TransferFileModel(name: String($0.name.dropFirst(folder.count + 1)), size: $0.size) }
	}
}
