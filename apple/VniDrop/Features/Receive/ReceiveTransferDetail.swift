import SwiftUI
import SFSafeSymbols
#if os(macOS)
import AppKit
#endif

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
			#if os(iOS)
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
			#endif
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
						Button(action: { model.showReceivedFiles(of: transfer) }) {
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
	/// The inspector, as Finder's preview pane and like the send side: artwork
	/// and name, files, size and date, who sent it, the quick actions, then the
	/// status (with where the files went) and the files.
	private var page: some View {
		MacInspectorPage(
			thumbnail: thumbnail,
			glyph: TransferGlyph(name: transfer.transferName, fileCount: transfer.fileCount),
			title: name,
			subtitle: L10n.Format.separatedPair(
				first: sizeSummary,
				second: MacTransferDate.label(Date(timeIntervalSince1970: TimeInterval(transfer.createdAt) / 1000))
			),
			actions: quickActions
		) {
			if let senderName {
				Label(
					L10n.Saved.devicesTransferDirectionIncoming(device: senderName),
					systemSymbol: TransferPresenter.senderPlatform(transfer, model: model, savedDevices: savedDevices).symbol
				)
				.font(.caption)
				.foregroundStyle(.secondary)
			}
		} content: {
			macStatus
			if !files.isEmpty {
				MacInspectorSection(title: String(localized: L10n.Metadata.files), aside: "\(files.count)") {
					TransferFileRows(files: files)
				}
			}
		}
	}

	/// Open only for a single file, as Finder offers it for one item; a set of
	/// files or a folder is better handled in Finder.
	private var quickActions: [MacQuickAction] {
		var actions: [MacQuickAction] = []
		if transfer.fileCount == 1 {
			actions.append(MacQuickAction(
				title: String(localized: L10n.Macos.actionOpen), symbol: .arrowUpForwardApp,
				isEnabled: transfer.status == .done,
				run: { model.openReceivedFile(of: transfer) }))
		}
		actions.append(MacQuickAction(
			title: String(localized: L10n.Apple.showInFinder), symbol: .magnifyingglass,
			isEnabled: transfer.status == .done && model.canShowReceivedFiles,
			run: { model.showReceivedFiles(of: transfer) }))
		if isReceiving {
			actions.append(MacQuickAction(
				title: String(localized: L10n.Macos.actionStop), symbol: .xmarkCircle, isDestructive: true,
				run: model.cancelActiveReceive))
		} else if transfer.status.isTerminalReceiveHistory {
			if canRetry {
				actions.append(MacQuickAction(
					title: String(localized: L10n.Button.tryAgain), symbol: .arrowClockwise,
					run: model.retryFailedReceive))
			}
			actions.append(MacQuickAction(
				title: String(localized: L10n.Macos.actionRemove), symbol: .trash,
				run: { model.requestDeleteHistoryItem(transfer.transferId) }))
		}
		return actions
	}

	@ViewBuilder
	private var macStatus: some View {
		switch transfer.status {
		case .receiving:
			let fraction = progress?.progress
			MacInspectorStatus(
				title: { Text(headline) },
				percent: fraction.map { L10n.Format.percent(percent: Int(($0 * 100).rounded(.down))) },
				fraction: fraction ?? 0,
				detail: fraction.map {
					L10n.Saved.devicesTransferProgress(
						verified: formatBytes(UInt64(Double(transfer.totalSize) * $0)),
						total: formatBytes(transfer.totalSize))
				} ?? progress?.detail
			)
		case .done:
			MacInspectorStatus(
				title: {
					Label {
						Text(headline)
					} icon: {
						Image(systemSymbol: .checkmarkCircleFill)
							.foregroundStyle(.white, colors.success)
							.symbolEffect(.bounce, options: .nonRepeating, isActive: !reduceMotion)
					}
				},
				detail: model.state.receiveFolder.map { L10n.Receive.savedTo(location: $0.displayName) }
			)
		case .failed, .cancelled, .stopped, .importing, .sharing:
			MacInspectorStatus(
				title: {
					Label {
						Text(headline)
					} icon: {
						Image(systemSymbol: .exclamationmarkTriangleFill).foregroundStyle(.orange)
					}
				},
				detail: transfer.status == .failed ? String(localized: L10n.Receive.hintUnreachable) : nil
			)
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

	#if os(macOS)
	private static let collapsedCount = 5
	#else
	private static let collapsedCount = 3
	#endif
	private var hiddenCount: Int { showsAll ? 0 : max(files.count - Self.collapsedCount, 0) }
	private var shown: ArraySlice<TransferFileModel> { files.prefix(files.count - hiddenCount) }

	var body: some View {
		#if os(macOS)
		ForEach(Array(shown.enumerated()), id: \.offset) { _, file in
			MacInspectorRow(label: (file.name as NSString).lastPathComponent) {
				Image(nsImage: NSWorkspace.shared.icon(for: MacFileIcon.contentType(name: file.name, fileCount: 1)))
					.resizable()
					.frame(width: 16, height: 16)
			} trailing: {
				Text(formatBytes(file.size)).monospacedDigit()
			}
			.help(file.name)
			.accessibilityElement(children: .combine)
		}
		if files.count > Self.collapsedCount {
			Button(String(localized: showsAll ? L10n.Macos.showLess : L10n.Macos.showAll)) { showsAll.toggle() }
				.buttonStyle(.link)
				.frame(minHeight: 28)
		}
		#else
		ForEach(Array(shown.enumerated()), id: \.offset) { _, file in
			HStack(spacing: 10) {
				Text(file.name)
					.lineLimit(1)
					.truncationMode(.middle)
					.frame(maxWidth: .infinity, alignment: .leading)
				Text(formatBytes(file.size))
					.foregroundStyle(.secondary)
					.monospacedDigit()
			}
			.accessibilityElement(children: .combine)
		}
		if hiddenCount > 0 {
			Button(L10n.Send.moreCount(count: hiddenCount)) { showsAll = true }
				.buttonStyle(.plain)
				.foregroundStyle(.secondary)
				.frame(maxWidth: .infinity, alignment: .leading)
		}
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
