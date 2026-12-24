import SwiftUI
import SFSafeSymbols

extension View {
	/// Zooms a pushed page out of the list row it was opened from (iOS).
	@ViewBuilder
	func zoomTransition(from sourceId: String?, in namespace: Namespace.ID) -> some View {
		#if os(iOS)
		if let sourceId {
			navigationTransition(.zoom(sourceID: sourceId, in: namespace))
		} else {
			self
		}
		#else
		self
		#endif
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

	/// The receivers the provider is sending to now, each with its live activity.
	/// Approval alone is not sending: an accepted receiver with no current sample
	/// (connecting, between requests, or dropped) is left out and reads Approved.
	func downloadingReceivers(
		of transfer: Transfer,
		among receivers: [ReceiverRequestModel]? = nil
	) -> [(receiver: ReceiverRequestModel, progress: TransferProgress)] {
		(receivers ?? receiversByTransfer[transfer.transferId] ?? [])
			.compactMap { receiver in receiverProgress(for: receiver, of: transfer).map { (receiver, $0) } }
	}

	/// Activity for one accepted receiver while the provider serves it a request:
	/// Sending, with the bytes of the requests in flight. Nil without a current
	/// sample, which proves neither sending nor completion. Never a fraction: a
	/// request's bytes are not the receiver's share of the transfer, and only the
	/// durable status says it received the files.
	func receiverProgress(for receiver: ReceiverRequestModel, of transfer: Transfer) -> TransferProgress? {
		guard receiver.status == .accepted,
			let bytes = senderActivityBytes(
				samples: coreState.senderProgress, transferId: transfer.transferId,
				receiverKey: receiver.progressKey ?? receiver.remoteEndpointId
			)
		else { return nil }
		return TransferProgress(transferId: transfer.transferId, phase: .transfer, kind: .progress,
								labelKey: L10n.Progress.sending, progress: nil, detail: formatBytes(bytes))
	}

	/// An active share with receivers downloading: activity without a fraction.
	private func sharingProgress(for transfer: Transfer) -> TransferProgress? {
		let active = downloadingReceivers(of: transfer)
		if active.isEmpty { return nil }
		return TransferProgress(transferId: transfer.transferId, phase: .transfer, kind: .progress,
								labelKey: L10n.Progress.sending, progress: nil,
								label: L10n.Progress.sendingToCount(count: active.count))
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
