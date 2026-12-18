import SwiftUI
import SFSafeSymbols

/// Outgoing-transfer navigation that must live inside the Transfers
/// `NavigationStack`: details pushed on phones, and the list-level invitation.
struct SendTransferNavigation: ViewModifier {
	@ObservedObject var model: SendModel
	/// Phones push details; wider windows show them beside the list instead.
	let pushesDetails: Bool
	/// The list rows' transition sources, so details zoom out of their row.
	let zoom: Namespace.ID

	/// The transfer whose list-level invitation is open, resolved from the model's
	/// `shareTargetId` (kept in the model so the approval flow can dismiss it).
	private var shareTarget: Transfer? {
		guard let id = model.state.shareTargetId else { return nil }
		return model.coreState.transfers.first { $0.direction == .send && $0.transferId == id }
	}

	private var selectedLocalId: String? {
		guard let id = model.state.selectedTransferId else { return nil }
		return model.coreState.transfers.first { $0.direction == .send && $0.transferId == id }?.id
	}

	private var detailsBinding: Binding<Bool> {
		Binding(
			get: { pushesDetails && model.state.selectedTransferId != nil },
			set: { if !$0 { model.closeTransferDetails() } }
		)
	}

	func body(content: Content) -> some View {
		content
			.navigationDestination(isPresented: detailsBinding) {
				SendTransferDetail(model: model)
					.zoomTransition(from: selectedLocalId, in: zoom)
			}
			// Inside the NavigationStack: a different sheet host than the composer
			// outside it, so the two don't clash.
			.sheet(
				isPresented: Binding(get: { shareTarget != nil }, set: { if !$0 { model.closeShareTarget() } }),
				onDismiss: model.shareSheetDidDismiss
			) {
				if let shareTarget {
					TransferInvitationView(model: model, transfer: shareTarget, onDone: model.closeShareTarget)
						.messageHost()
				}
			}
	}
}

/// The selected outgoing transfer's details, with its delete alert attached here
/// so it presents from the details' own context (presenting from the parent
/// stack while details are pushed is unreliable on macOS).
struct SendTransferDetail: View {
	@ObservedObject var model: SendModel

	private var transfer: Transfer? {
		guard let id = model.state.selectedTransferId else { return nil }
		return model.coreState.transfers.first { $0.direction == .send && $0.transferId == id }
	}

	var body: some View {
		if let transfer {
			TransferDetailsView(model: model, transfer: transfer, events: model.coreState.events)
				.alert(
					Text(String(localized: L10n.Transfer.deleteTitle)),
					isPresented: Binding(get: { model.state.isDeleteConfirmationOpen }, set: { if !$0 { Task { @MainActor in model.dismissDeleteTransfer() } } })
				) {
					Button(String(localized: L10n.Button.cancel), role: .cancel, action: model.dismissDeleteTransfer)
					Button(String(localized: L10n.Button.deleteTransfer), role: .destructive, action: model.confirmDeleteTransfer)
				} message: {
					Text(L10n.Transfer.deleteDescription(transferName: transfer.displayName))
				}
		}
	}
}

/// Outgoing-transfer modals hosted outside the Transfers `NavigationStack`: the
/// review sheet and the list-level delete confirmation.
struct SendSheets: ViewModifier {
	@ObservedObject var model: SendModel
	/// Transfer pending a list-level delete confirmation, set from a row's menu.
	@Binding var deleteTarget: Transfer?

	func body(content: Content) -> some View {
		content
			.sheet(isPresented: Binding(get: { model.state.isComposerOpen }, set: { if !$0 { model.dismissComposer() } })) {
				TransferComposer(model: model)
					.interactiveDismissDisabled(model.state.isSharing)
					.messageHost()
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
					Text(L10n.Transfer.deleteDescription(transferName: target.displayName))
				}
			}
	}
}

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
