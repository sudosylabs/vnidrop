#if os(iOS)
import SFSafeSymbols
import SwiftUI

/// Finished invitation transfers, both directions, newest first: completed,
/// failed, cancelled and stopped. Reached from Home's toolbar; the phone has no
/// tab bar. Direct transfers with a saved device stay on that device's page.
/// Removing a record never touches files: the core deletes the list entry only.
struct PhoneHistoryView: View {
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	let savedDevices: [SavedDeviceModel]

	@State private var removeTarget: Transfer?

	var body: some View {
		let transfers = PhoneHistory.finished(sendModel.coreState.transfers)
		List {
			ForEach(transfers) { transfer in
				PhoneHistoryRow(
					transfer: transfer,
					presentation: TransferPresenter.present(
						transfer, sendModel: sendModel, receiveModel: receiveModel, savedDevices: savedDevices
					),
					thumbnail: sendModel.state.transferThumbnails[transfer.transferId],
					open: { open(transfer) }
				)
				.swipeActions {
					Button(String(localized: L10n.Receive.deleteHistoryItem), role: .destructive) { removeTarget = transfer }
				}
				.contextMenu {
					Button(role: .destructive) {
						removeTarget = transfer
					} label: {
						Label(String(localized: L10n.Receive.deleteHistoryItem), systemSymbol: .trash)
					}
				}
			}
		}
		.listStyle(.insetGrouped)
		.overlay {
			if transfers.isEmpty {
				ContentUnavailableView {
					Label(String(localized: L10n.Ios.historyEmptyTitle), systemSymbol: .clock)
				} description: {
					Text(String(localized: L10n.Ios.historyEmptyBody))
				}
			}
		}
		.motionChange(value: transfers.map(\.localId))
		.navigationTitle(String(localized: L10n.Receive.historyTitle))
		.navigationBarTitleDisplayMode(.inline)
		.alert(
			Text(String(localized: L10n.Receive.deleteHistoryTitle)),
			isPresented: Binding(get: { removeTarget != nil }, set: { if !$0 { removeTarget = nil } }),
			presenting: removeTarget
		) { transfer in
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
			Button(String(localized: L10n.Receive.deleteHistoryItem), role: .destructive) { remove(transfer) }
		} message: { transfer in
			Text(L10n.Receive.deleteHistoryDescription(transferName: transfer.displayName))
		}
	}

	private func open(_ transfer: Transfer) {
		switch transfer.direction {
		case .send: sendModel.openTransfer(transfer.transferId)
		case .receive: receiveModel.openTransfer(transfer.transferId)
		}
	}

	private func remove(_ transfer: Transfer) {
		switch transfer.direction {
		case .send: sendModel.deleteTransfer(id: transfer.transferId)
		case .receive:
			receiveModel.requestDeleteHistoryItem(transfer.transferId)
			receiveModel.confirmHistoryDelete()
		}
	}
}

enum PhoneHistory {
	/// Invitation transfers that can no longer change, newest first. A share still
	/// available or preparing, and a receive still running, belong to Home's Active.
	static func finished(_ transfers: [Transfer]) -> [Transfer] {
		transfers
			.filter { transfer in
				switch transfer.direction {
				case .send: return [.done, .stopped, .cancelled, .failed].contains(transfer.status)
				case .receive: return transfer.status.isTerminalReceiveHistory
				}
			}
			.sorted { $0.updatedAt > $1.updatedAt }
	}
}

private struct PhoneHistoryRow: View {
	@Environment(\.vniColors) private var colors
	let transfer: Transfer
	let presentation: TransferPresentation
	let thumbnail: Data?
	let open: () -> Void

	var body: some View {
		Button(action: open) {
			HStack(spacing: 12) {
				PhoneTransferThumb(thumbnail: thumbnail, name: transfer.transferName, fileCount: transfer.fileCount)
				PhoneRowText(title: presentation.title, subtitle: presentation.status)
				Spacer(minLength: 0)
				Image(systemSymbol: transfer.direction == .send ? .arrowUpCircle : .arrowDownCircle)
					.foregroundStyle(presentation.isFailure ? AnyShapeStyle(colors.danger) : AnyShapeStyle(.secondary))
					.accessibilityHidden(true)
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityElement(children: .combine)
	}
}
#endif
