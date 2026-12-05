import SwiftUI

/// Incoming-transfer modals hosted by the Transfers screen: the acquisition flow
/// (method chooser, then invitation review) and the history delete confirmation.
struct ReceiveSheets: ViewModifier {
	@ObservedObject var model: ReceiveModel
	let windowClass: WindowClass

	private var transfers: [Transfer] {
		model.coreState.transfers.filter { $0.direction == .receive }
	}

	func body(content: Content) -> some View {
		content
			.adaptiveDrawer(
				isPresented: Binding(get: { model.state.isAcquisitionOpen }, set: { _ in }),
				windowClass: windowClass,
				onDismiss: model.dismissAcquisition
			) {
				if model.state.ticket.isEmpty {
					ReceiveMethodPanel(model: model)
				} else {
					InvitationReviewPanel(model: model)
				}
			}
			.alert(
				Text(String(localized: clearAllPending ? L10n.Receive.clearHistoryTitle : L10n.Receive.deleteHistoryTitle)),
				isPresented: Binding(get: { model.state.historyDeleteTarget != nil }, set: { if !$0 { Task { @MainActor in model.dismissHistoryDelete() } } })
			) {
				Button(String(localized: L10n.Button.cancel), role: .cancel, action: model.dismissHistoryDelete)
				Button(String(localized: clearAllPending ? L10n.Receive.clearHistory : L10n.Button.deleteTransfer),
					   role: .destructive, action: model.confirmHistoryDelete)
			} message: {
				historyDeleteMessage
			}
	}

	private var clearAllPending: Bool { model.state.historyDeleteTarget == .all }

	@ViewBuilder
	private var historyDeleteMessage: some View {
		if let target = model.state.historyDeleteTarget {
			if target == .all {
				Text(String(localized: L10n.Receive.clearHistoryDescription))
			} else {
				Text(L10n.Receive.deleteHistoryDescription(
					transferName: transferName(for: target) ?? String(localized: L10n.Receive.unknownTransfer)))
			}
		}
	}

	private func transferName(for target: ReceiveHistoryDeleteTarget) -> String? {
		if case .transfer(let id) = target {
			return transfers.first { $0.transferId == id }?.transferName
		}
		return nil
	}
}
