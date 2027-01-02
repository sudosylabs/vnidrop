/// Which invitation transfers History lists, on iPhone and on the Mac. Direct transfers
/// with a saved device stay on that device's page.
enum TransferHistory {
	/// Invitation transfers that can no longer change, newest first. A share still
	/// available or preparing, and a receive still running, belong to Home's Active list.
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

	/// Removes the record only; received files stay where they were saved.
	@MainActor
	static func remove(_ transfer: Transfer, sendModel: SendModel, receiveModel: ReceiveModel) {
		switch transfer.direction {
		case .send: sendModel.deleteTransfer(id: transfer.transferId)
		case .receive:
			receiveModel.requestDeleteHistoryItem(transfer.transferId)
			receiveModel.confirmHistoryDelete()
		}
	}
}
