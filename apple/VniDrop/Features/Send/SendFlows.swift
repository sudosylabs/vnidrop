import SwiftUI
import SFSafeSymbols

/// Outgoing-transfer navigation that must live inside the Transfers
/// `NavigationStack`: the pushed details view and the list-level share sheet.
struct SendTransferNavigation: ViewModifier {
	@ObservedObject var model: SendModel
	let windowClass: WindowClass

	private var outgoing: [Transfer] {
		model.coreState.transfers.filter { $0.direction == .send }
	}
	/// The transfer whose list-level share sheet is open, resolved from the model's
	/// `shareTargetId` (kept in the model so the approval flow can dismiss it).
	private var shareTarget: Transfer? {
		guard let id = model.state.shareTargetId else { return nil }
		return outgoing.first { $0.transferId == id }
	}
	private var selectedTransfer: Transfer? {
		guard let id = model.state.selectedTransferId else { return nil }
		return outgoing.first { $0.transferId == id }
	}

	private var detailsBinding: Binding<Bool> {
		Binding(get: { model.state.selectedTransferId != nil }, set: { if !$0 { model.closeTransferDetails() } })
	}

	func body(content: Content) -> some View {
		content
			.navigationDestination(isPresented: detailsBinding) {
				if let transfer = selectedTransfer {
					detailView(for: transfer)
				}
			}
			// Attached inside the NavigationStack (a different sheet host than the
			// composer drawer outside it, so the two don't clash). Opens the share
			// panel over the list without navigating into the transfer detail.
			.adaptiveDrawer(
				isPresented: Binding(get: { shareTarget != nil }, set: { if !$0 { model.closeShareTarget() } }),
				windowClass: windowClass,
				onDismiss: model.closeShareTarget,
				onDismissed: model.shareSheetDidDismiss
			) {
				if let shareTarget {
					TransferSharePanel(model: model, transfer: shareTarget)
				}
			}
	}

	/// The pushed transfer details view, with its detail-panel sheet and delete
	/// alert attached here so they present from the detail's own context (presenting
	/// modals from the parent stack while a detail is pushed is unreliable on macOS).
	private func detailView(for transfer: Transfer) -> some View {
		TransferDetailsView(model: model, transfer: transfer, events: model.coreState.events)
			.adaptiveDrawer(
				isPresented: Binding(get: { model.state.detailPanel != nil }, set: { _ in }),
				windowClass: windowClass,
				onDismiss: model.closeDetailPanel,
				onDismissed: model.shareSheetDidDismiss
			) {
				if let panel = model.state.detailPanel {
					DetailPanelContent(model: model, transfer: transfer, panel: panel)
				}
			}
			.alert(
				Text(String(localized: L10n.Transfer.deleteTitle)),
				isPresented: Binding(get: { model.state.isDeleteConfirmationOpen }, set: { if !$0 { Task { @MainActor in model.dismissDeleteTransfer() } } })
			) {
				Button(String(localized: L10n.Button.cancel), role: .cancel, action: model.dismissDeleteTransfer)
				Button(String(localized: L10n.Button.deleteTransfer), role: .destructive, action: model.confirmDeleteTransfer)
			} message: {
				Text(L10n.Transfer.deleteDescription(
					transferName: transfer.transferName ?? String(localized: L10n.Send.newTransferTitle)))
			}
	}
}

/// Outgoing-transfer modals hosted outside the Transfers `NavigationStack`: the
/// composer and the list-level delete confirmation.
struct SendSheets: ViewModifier {
	@ObservedObject var model: SendModel
	let windowClass: WindowClass
	/// Transfer pending a list-level delete confirmation, set from a row's menu.
	@Binding var deleteTarget: Transfer?

	func body(content: Content) -> some View {
		content
			.adaptiveDrawer(
				isPresented: Binding(get: { model.state.isComposerOpen }, set: { _ in }),
				windowClass: windowClass,
				onDismiss: model.dismissComposer
			) {
				TransferComposer(model: model, windowClass: windowClass)
			}
			.alert(
				Text(String(localized: L10n.Transfer.deleteTitle)),
				isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })
			) {
				Button(String(localized: L10n.Button.cancel), role: .cancel) { deleteTarget = nil }
				Button(String(localized: L10n.Button.deleteTransfer), role: .destructive) {
					if let target = deleteTarget { model.deleteTransfer(id: target.transferId) }
					deleteTarget = nil
				}
			} message: {
				if let target = deleteTarget {
					Text(L10n.Transfer.deleteDescription(
						transferName: target.transferName ?? String(localized: L10n.Send.newTransferTitle)))
				}
			}
	}
}

extension SendModel {
	/// List progress for an outgoing transfer: import progress while preparing, then
	/// the combined progress of receivers still downloading.
	func listProgress(for transfer: Transfer) -> TransferProgress? {
		switch transfer.status {
		case .importing: return progressForTransfer(events: coreState.events, transferId: transfer.transferId)
		case .sharing: return sharingProgress(for: transfer)
		default: return nil
		}
	}

	/// Progress for an active share, driven by receivers whose delivery is still
	/// in flight (`.accepted`). Returns nil when none are downloading, so the bar
	/// clears once every receiver has completed even if byte events lag.
	private func sharingProgress(for transfer: Transfer) -> TransferProgress? {
		let active = (receiversByTransfer[transfer.transferId] ?? []).filter { $0.status == .accepted }
		if active.isEmpty { return nil }
		let fractions = active.compactMap {
			progressForReceiver(events: coreState.events, transferId: transfer.transferId,
								 remoteEndpointId: $0.progressKey ?? $0.remoteEndpointId, totalSizeHint: transfer.totalSize)?.progress
		}
		let combined = fractions.isEmpty ? nil : fractions.reduce(0, +) / Double(fractions.count)
		if active.count == 1 {
			return TransferProgress(transferId: transfer.transferId, phase: .transfer, kind: .progress,
									labelKey: L10n.Progress.sending, progress: combined)
		}
		return TransferProgress(transferId: transfer.transferId, phase: .transfer, kind: .progress,
								labelKey: L10n.Progress.sending, progress: combined,
								label: L10n.Progress.sendingToCount(count: active.count))
	}
}

struct FileArtwork: View {
	let thumbnail: Data?

	var body: some View {
		if let thumbnail, let image = PlatformImage.from(data: thumbnail) {
			image.resizable().aspectRatio(contentMode: .fill)
				.clipShape(RoundedRectangle(cornerRadius: 8))
		} else {
			Image(systemSymbol: .doc)
				.font(.system(size: 18))
				.foregroundStyle(.secondary)
		}
	}
}

func statusLabel(_ status: TransferStatus) -> String {
	String(localized: statusLabelKey(status))
}

func accessPolicyLabel(_ policy: ShareAccessPolicy) -> String {
	switch policy {
	case .requireApproval: return String(localized: L10n.Send.accessApproval)
	case .anyoneWithTransfer: return String(localized: L10n.Send.accessAnyone)
	}
}
