import SwiftUI
import SFSafeSymbols

/// An incoming transfer: live progress and its steps while it downloads, then
/// the outcome and where the files went.
struct ReceiveTransferDetail: View {
	@ObservedObject var model: ReceiveModel

	private var transfer: Transfer? {
		guard let id = model.state.selectedTransferId else { return nil }
		return model.coreState.transfers.first { $0.direction == .receive && $0.transferId == id }
	}

	var body: some View {
		if let transfer {
			ReceiveTransferPage(model: model, transfer: transfer)
		}
	}
}

private struct ReceiveTransferPage: View {
	@ObservedObject var model: ReceiveModel
	let transfer: Transfer

	private var isReceiving: Bool { transfer.status == .receiving }
	private var progress: TransferProgress? {
		isReceiving ? progressForTransfer(events: model.coreState.events, transferId: transfer.transferId) : nil
	}
	/// Only the running receive still knows its invitation's sender.
	private var senderName: String? {
		guard model.state.activeReceiveTransferId == transfer.transferId else { return nil }
		return model.state.inspection?.metadata.senderName.flatMap { $0.isEmpty ? nil : $0 }
	}

	var body: some View {
		Form {
			Section { header }
			if isReceiving {
				Section {
					ForEach(ReceiveStep.allCases, id: \.self) { step in
						StepRow(step: step, state: step.state(current: ReceiveStep.current(progress?.phase)))
					}
				}
			}
			if isReceiving || transfer.status == .done {
				Section {
					LabeledContent(String(localized: L10n.Receive.savingTo),
								   value: model.state.receiveFolder?.displayName ?? String(localized: L10n.Value.unavailable))
					LabeledContent(String(localized: L10n.Receive.existingFilesLabel),
								   value: String(localized: L10n.Receive.existingFilesValue))
				}
			}
			Section { actions }
		}
		.formStyle(.grouped)
		.navigationTitle(Text(transfer.transferName ?? String(localized: L10n.Receive.unknownTransfer)))
		#if os(iOS)
		.navigationBarTitleDisplayMode(.inline)
		#endif
	}

	private var header: some View {
		VStack(alignment: .leading, spacing: 6) {
			if let senderName {
				Text(L10n.Saved.devicesTransferDirectionIncoming(device: senderName))
					.font(VniType.rowDetail).foregroundStyle(.secondary)
			}
			Text(transfer.transferName ?? String(localized: L10n.Receive.unknownTransfer))
				.font(VniType.titleLarge)
				.lineLimit(2)
			if isReceiving {
				receivingStatus
			} else {
				HStack(spacing: 10) {
					StatusTile(symbol: transfer.statusSymbol, tone: transfer.statusTone)
					VStack(alignment: .leading, spacing: 2) {
						Text(String(localized: transfer.status == .done ? L10n.Receive.completed : statusLabelKey(transfer.status)))
							.font(VniType.rowTitle)
						Text(L10n.Format.separatedPair(
							first: L10n.Transfer.fileCount(count: Int(transfer.fileCount)),
							second: formatBytes(transfer.totalSize)))
							.font(VniType.rowDetail).foregroundStyle(.secondary)
					}
				}
				.padding(.top, 4)
			}
		}
		.padding(.vertical, 4)
	}

	@ViewBuilder
	private var receivingStatus: some View {
		let fraction = progress?.progress
		if let fraction {
			Text(L10n.Format.percent(percent: Int((fraction * 100).rounded(.down))))
				.font(.system(size: 34, weight: .bold).monospacedDigit())
				.contentTransition(.numericText())
				.animation(.default, value: fraction)
			Text(L10n.Saved.devicesTransferProgress(
				verified: formatBytes(UInt64(Double(transfer.totalSize) * fraction)),
				total: formatBytes(transfer.totalSize)))
				.font(VniType.rowDetail).foregroundStyle(.secondary)
			ProgressView(value: fraction)
		} else {
			Text(String(localized: progress?.labelKey ?? L10n.Progress.receiving))
				.font(VniType.rowDetail).foregroundStyle(.secondary)
			ProgressView().progressViewStyle(.linear)
		}
		if let detail = progress?.detail {
			Text(detail)
				.font(VniType.rowDetail).foregroundStyle(.secondary)
				.lineLimit(1).truncationMode(.middle)
		}
	}

	@ViewBuilder
	private var actions: some View {
		if isReceiving {
			Button(role: .destructive, action: model.cancelActiveReceive) {
				Label(String(localized: L10n.Button.cancelDownload), systemSymbol: .xmarkCircle)
			}
		} else {
			if transfer.status == .done && model.canShowReceivedFiles {
				Button(action: model.showReceivedFiles) {
					#if os(macOS)
					Label(String(localized: L10n.Apple.showInFinder), systemSymbol: .folder)
					#else
					Label(String(localized: L10n.Button.showInFiles), systemSymbol: .folder)
					#endif
				}
			}
			if transfer.status.isTerminalReceiveHistory {
				Button(role: .destructive) {
					model.requestDeleteHistoryItem(transfer.transferId)
				} label: {
					Label(String(localized: L10n.Button.deleteTransfer), systemSymbol: .trash)
				}
			}
		}
	}
}

/// The stages a receive goes through, in order, as named in its progress events.
enum ReceiveStep: CaseIterable {
	case connecting, requestingAccess, downloading, saving

	enum State { case done, now, todo }

	/// The stage a progress phase belongs to; before any event, connecting.
	static func current(_ phase: EventPhase?) -> ReceiveStep {
		switch phase {
		case .handshake, .access: return .requestingAccess
		case .download: return .downloading
		case .export: return .saving
		default: return .connecting
		}
	}

	func state(current: ReceiveStep) -> State {
		let all = Self.allCases
		guard let mine = all.firstIndex(of: self), let now = all.firstIndex(of: current) else { return .todo }
		if mine < now { return .done }
		return mine == now ? .now : .todo
	}

	var labelKey: String.LocalizationValue {
		switch self {
		case .connecting: return L10n.Progress.connecting
		case .requestingAccess: return L10n.Progress.requestingAccess
		case .downloading: return L10n.Progress.downloading
		case .saving: return L10n.Progress.saving
		}
	}
}

private struct StepRow: View {
	let step: ReceiveStep
	let state: ReceiveStep.State

	var body: some View {
		HStack(spacing: 12) {
			switch state {
			case .done: StatusTile(symbol: .checkmark, tone: .success, size: 24)
			case .now: StatusTile(symbol: .arrowDown, tone: .brand, size: 24)
			case .todo: StatusTile(symbol: .circle, tone: .neutral, size: 24)
			}
			Text(String(localized: step.labelKey))
				.foregroundStyle(state == .todo ? .secondary : .primary)
		}
		.accessibilityElement(children: .combine)
	}
}
