import SwiftUI
import SFSafeSymbols

/// An incoming transfer: live progress while it downloads, then the outcome and
/// where the files went.
struct ReceiveTransferDetail: View {
	@ObservedObject var model: ReceiveModel
	let savedDevices: [SavedDeviceModel]

	private var transfer: Transfer? {
		guard let id = model.state.selectedTransferId else { return nil }
		return model.coreState.transfers.first { $0.direction == .receive && $0.transferId == id }
	}

	var body: some View {
		if let transfer {
			ReceiveTransferPage(model: model, transfer: transfer, savedDevices: savedDevices)
		}
	}
}

private struct ReceiveTransferPage: View {
	@Environment(\.vniColors) private var colors
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@ObservedObject var model: ReceiveModel
	let transfer: Transfer
	let savedDevices: [SavedDeviceModel]

	private var isReceiving: Bool { transfer.status == .receiving }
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
		List {
			Section { outcome }
				.listRowBackground(Color.clear)
				.listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
			if isReceiving {
				Section { progressCard }
				Section {
					Button(String(localized: L10n.Button.cancel), role: .destructive, action: model.cancelActiveReceive)
						.frame(maxWidth: .infinity)
				}
			} else if transfer.status == .done {
				if model.canShowReceivedFiles {
					Section {
						Button(action: model.showReceivedFiles) {
							#if os(macOS)
							Text(String(localized: L10n.Apple.showInFinder))
							#else
							Text(String(localized: L10n.Button.showInFiles))
							#endif
						}
						.frame(maxWidth: .infinity)
					} footer: {
						if let folder = model.state.receiveFolder?.displayName {
							Text(L10n.Receive.savedToLocation(location: folder))
						}
					}
				}
			} else if transfer.status.isTerminalReceiveHistory {
				Section {
					HStack(spacing: 12) {
						Button(String(localized: L10n.Button.remove), role: .destructive) {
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
		#if os(iOS)
		.listStyle(.insetGrouped)
		.navigationBarTitleDisplayMode(.inline)
		// macOS shows details in the inspector, which must leave the window title alone.
		.navigationTitle(Text(name))
		#endif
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

	private var outcome: some View {
		VStack(spacing: 0) {
			switch transfer.status {
			case .done:
				Image(systemSymbol: .checkmarkCircleFill)
					.font(.system(size: 56))
					.foregroundStyle(colors.success)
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

	private var headline: String {
		switch transfer.status {
		case .done: return String(localized: L10n.Receive.completed)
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
