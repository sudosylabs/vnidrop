#if os(macOS)
import SFSafeSymbols
import SwiftUI

let macHistoryWindowId = "history"

/// The History window (⌘Y, or the clock on Home): finished invitation transfers,
/// newest first. Each row leads with the direction arrow as on a device page, then
/// the thumbnail and the name. Double-click or Return shows the transfer in the main
/// window; Delete or the context menu removes the record, never the files.
struct MacHistoryView: View {
	@Environment(\.openWindow) private var openWindow
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	@ObservedObject var savedDevicesModel: SavedDevicesModel

	@State private var selection: String?
	@State private var removeTarget: Transfer?

	var body: some View {
		let transfers = TransferHistory.finished(sendModel.coreState.transfers)
		VStack(alignment: .leading, spacing: 0) {
			List(selection: $selection) {
				ForEach(transfers, id: \.localId) { transfer in
					MacHistoryRow(
						transfer: transfer,
						presentation: TransferPresenter.present(
							transfer, sendModel: sendModel, receiveModel: receiveModel,
							savedDevices: savedDevicesModel.state.savedDevices
						),
						thumbnail: sendModel.state.transferThumbnails[transfer.transferId]
					)
					.tag(transfer.localId)
				}
			}
			.listStyle(.inset)
			.contextMenu(forSelectionType: String.self) { ids in
				if let transfer = transfer(ids, in: transfers) {
					Button(String(localized: L10n.Macos.showDetails)) { open(transfer) }
					Divider()
					Button(String(localized: L10n.Mac.removeFromHistoryEllipsis), role: .destructive) { removeTarget = transfer }
				}
			} primaryAction: { ids in
				if let transfer = transfer(ids, in: transfers) { open(transfer) }
			}
			.onDeleteCommand {
				removeTarget = transfers.first { $0.localId == selection }
			}
			.overlay {
				if transfers.isEmpty {
					ContentUnavailableView {
						Label(String(localized: L10n.Ios.historyEmptyTitle), systemSymbol: .clock)
					} description: {
						Text(String(localized: L10n.Ios.historyEmptyBody))
					}
				}
			}
			if !transfers.isEmpty {
				Text(String(localized: L10n.Mac.historyFooter))
					.font(.caption)
					.foregroundStyle(.secondary)
					.padding(.horizontal, 14)
					.padding(.vertical, 8)
			}
		}
		.frame(minWidth: 340, minHeight: 280)
		.motionChange(value: transfers.map(\.localId))
		.alert(
			Text(String(localized: L10n.Receive.deleteHistoryTitle)),
			isPresented: Binding(get: { removeTarget != nil }, set: { if !$0 { removeTarget = nil } }),
			presenting: removeTarget
		) { transfer in
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
				.keyboardShortcut(.defaultAction)
			Button(String(localized: L10n.Receive.deleteHistoryItem), role: .destructive) {
				TransferHistory.remove(transfer, sendModel: sendModel, receiveModel: receiveModel)
			}
		} message: { transfer in
			Text(L10n.Receive.deleteHistoryDescription(transferName: transfer.displayName))
		}
	}

	private func transfer(_ ids: Set<String>, in transfers: [Transfer]) -> Transfer? {
		guard ids.count == 1, let id = ids.first else { return nil }
		return transfers.first { $0.localId == id }
	}

	/// Details live in the main window's steps, so bring it forward first.
	private func open(_ transfer: Transfer) {
		openWindow(id: macMainWindowId)
		switch transfer.direction {
		case .send: sendModel.openTransfer(transfer.transferId)
		case .receive: receiveModel.openTransfer(transfer.transferId)
		}
	}
}

private struct MacHistoryRow: View {
	let transfer: Transfer
	let presentation: TransferPresentation
	let thumbnail: Data?

	var body: some View {
		HStack(spacing: 10) {
			MacDirectionSymbol(isOutgoing: transfer.direction == .send, isFailure: presentation.isFailure)
			MacTransferIcon(thumbnail: thumbnail, fileName: transfer.transferName, isMultiple: transfer.fileCount > 1, size: 24)
			MacTitleSubtitle(title: presentation.title, subtitle: presentation.status)
		}
		.padding(.vertical, 3)
		.accessibilityElement(children: .combine)
	}
}
#endif
