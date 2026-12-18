import SwiftUI

/// Incoming-transfer modals hosted by the Transfers screen: the receive sheet
/// (method chooser, invitation review, or failure) and the history delete
/// confirmation.
struct ReceiveSheets: ViewModifier {
	@ObservedObject var model: ReceiveModel
	@State private var actions: ReceiveInvitationActions = makeReceiveInvitationActions()

	private var transfers: [Transfer] {
		model.coreState.transfers.filter { $0.direction == .receive }
	}

	private var showsSheet: Bool { model.state.isAcquisitionOpen }

	func body(content: Content) -> some View {
		content
			.sheet(isPresented: Binding(get: { showsSheet }, set: { if !$0 { model.dismissAcquisition() } })) {
				ReceiveSheet(model: model, actions: actions, pickInvitation: pickInvitation)
					.interactiveDismissDisabled(model.state.isInspecting)
					.messageHost()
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

	private func pickInvitation() {
		actions.pickInvitation { result in
			// Cancelling the panel goes back to the sheet, which stays open.
			if case .failure(let error) = result, error.isUserCancellation { return }
			model.onInvitationResult(.invitationFile, result)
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

/// Incoming-transfer details pushed inside the Transfers `NavigationStack` on phones.
struct ReceiveTransferNavigation: ViewModifier {
	@ObservedObject var model: ReceiveModel
	let pushesDetails: Bool
	let savedDevices: [SavedDeviceModel]
	let zoom: Namespace.ID

	private var selectedLocalId: String? {
		guard let id = model.state.selectedTransferId else { return nil }
		return model.coreState.transfers.first { $0.direction == .receive && $0.transferId == id }?.id
	}

	func body(content: Content) -> some View {
		content.navigationDestination(isPresented: Binding(
			get: { pushesDetails && model.state.selectedTransferId != nil },
			set: { if !$0 { model.closeTransferDetails() } }
		)) {
			ReceiveTransferDetail(model: model, savedDevices: savedDevices)
				.zoomTransition(from: selectedLocalId, in: zoom)
		}
	}
}
