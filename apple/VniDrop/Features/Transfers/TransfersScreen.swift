import SFSafeSymbols
import SwiftUI

/// The screen people return to: what is running now, then earlier transfers in
/// both directions. Send and Receive are its two primary actions. Wider windows
/// show the selected transfer's details beside the list; phones push them.
struct TransfersScreen: View {
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	let windowClass: WindowClass
	@ObservedObject var savedDevicesModel: SavedDevicesModel
	let onSend: (ShareSourceKind) -> Void
	let onSendToDevice: (String) -> Void
	let onReceive: () -> Void

	/// Outgoing transfer pending a list-level delete confirmation.
	@State private var sendDeleteTarget: Transfer?

	private var sections: TransferSections { TransferSections(sendModel.coreState.transfers) }
	private var showsDetailBeside: Bool {
		windowClass != .phone
			&& (sendModel.state.selectedTransferId != nil || receiveModel.state.selectedTransferId != nil)
	}
	private var hasDeletableHistory: Bool {
		sendModel.coreState.transfers.contains { $0.direction == .receive && $0.status.isTerminalReceiveHistory }
	}

	var body: some View {
		NavigationStack {
			Group {
				if sections.isEmpty {
					emptyState
				} else if showsDetailBeside {
					HStack(spacing: 0) {
						list.frame(width: 360)
						Divider()
						Group {
							if sendModel.state.selectedTransferId != nil {
								SendTransferDetail(model: sendModel)
							} else {
								ReceiveTransferDetail(model: receiveModel)
							}
						}
						.frame(maxWidth: .infinity, maxHeight: .infinity)
					}
				} else {
					list
				}
			}
			.navigationTitle(Text(String(localized: L10n.Linux.transfers)))
			.toolbar { toolbar }
			.modifier(SendTransferNavigation(model: sendModel, pushesDetails: windowClass == .phone))
			.modifier(ReceiveTransferNavigation(model: receiveModel, pushesDetails: windowClass == .phone))
		}
		// The models open their own details too (a new share, a started receive):
		// keep one open at a time.
		.onChange(of: sendModel.state.selectedTransferId) { _, id in
			if id != nil { receiveModel.closeTransferDetails() }
		}
		.onChange(of: receiveModel.state.selectedTransferId) { _, id in
			if id != nil { sendModel.closeTransferDetails() }
		}
		.modifier(SendSheets(model: sendModel, deleteTarget: $sendDeleteTarget))
		.modifier(ReceiveSheets(model: receiveModel))
	}

	@ToolbarContentBuilder
	private var toolbar: some ToolbarContent {
		#if os(macOS)
		ToolbarItemGroup(placement: .primaryAction) {
			Button(action: onReceive) {
				Label(String(localized: L10n.Button.openInvitation), systemSymbol: .arrowDown)
			}
			Menu {
				sendMenuItems
			} label: {
				Label(String(localized: L10n.Button.sendFiles), systemSymbol: .arrowUp)
			} primaryAction: {
				onSend(.files)
			}
			.prominentButtonStyle()
		}
		#endif
		if hasDeletableHistory {
			ToolbarItem(placement: .secondaryAction) {
				Button(role: .destructive, action: receiveModel.requestClearHistory) {
					Label(String(localized: L10n.Receive.clearHistory), systemSymbol: .trash)
				}
			}
		}
	}

	private var list: some View {
		List(selection: selectionBinding) {
			#if os(iOS)
			Section {
				primaryActions
			}
			.listRowInsets(EdgeInsets())
			.listRowBackground(Color.clear)
			#endif
			if !sections.now.isEmpty {
				Section {
					ForEach(sections.now) { row(for: $0) }
				} header: {
					Text(String(localized: L10n.Transfers.sectionNow))
				}
			}
			if !sections.earlier.isEmpty {
				Section {
					ForEach(sections.earlier) { row(for: $0) }
				} header: {
					Text(String(localized: L10n.Transfers.sectionEarlier))
				}
			}
		}
		.animation(.snappy(duration: 0.25), value: sections)
	}

	@ViewBuilder
	private func row(for transfer: Transfer) -> some View {
		switch transfer.direction {
		case .send: sendRow(transfer)
		case .receive: receiveRow(transfer)
		}
	}

	private func sendRow(_ transfer: Transfer) -> some View {
		Button {
			select(transfer)
		} label: {
			TransferRow(
				transfer: transfer,
				thumbnail: sendModel.state.transferThumbnails[transfer.transferId],
				progress: transfer.status.isActive ? sendModel.listProgress(for: transfer) : nil,
				opensDetails: windowClass == .phone
			)
		}
		.buttonStyle(.plain)
		.tag(transfer.id)
		.contextMenu {
			if transfer.ticket != nil {
				Button {
					sendModel.openShareTarget(transfer.transferId)
				} label: {
					Label(String(localized: L10n.Transfer.shareTitle), systemSymbol: .squareAndArrowUp)
				}
			}
			if transfer.status == .sharing {
				Button(role: .destructive) {
					sendModel.stopSharing(transferId: transfer.transferId)
				} label: {
					Label(String(localized: L10n.Send.stopSharing), systemSymbol: .stopCircle)
				}
			}
			Divider()
			Button(role: .destructive) {
				sendDeleteTarget = transfer
			} label: {
				Label(String(localized: L10n.Button.deleteTransfer), systemSymbol: .trash)
			}
		}
	}

	/// Highlights the transfer whose details are open, in either direction.
	private var selectionBinding: Binding<String?> {
		Binding(
			get: {
				if let id = sendModel.state.selectedTransferId {
					return transfer(id, .send)?.id
				}
				return receiveModel.state.selectedTransferId.flatMap { transfer($0, .receive)?.id }
			},
			set: { id in
				if let transfer = sendModel.coreState.transfers.first(where: { $0.id == id }) {
					select(transfer)
				} else {
					sendModel.closeTransferDetails()
					receiveModel.closeTransferDetails()
				}
			}
		)
	}

	private func transfer(_ id: UInt64, _ direction: TransferDirection) -> Transfer? {
		sendModel.coreState.transfers.first { $0.transferId == id && $0.direction == direction }
	}

	/// One transfer's details are open at a time, whichever its direction.
	private func select(_ transfer: Transfer) {
		switch transfer.direction {
		case .send:
			receiveModel.closeTransferDetails()
			sendModel.openTransfer(transfer.transferId)
		case .receive:
			sendModel.closeTransferDetails()
			receiveModel.openTransfer(transfer.transferId)
		}
	}

	@ViewBuilder
	private var sendMenuItems: some View {
		Button {
			onSend(.files)
		} label: {
			Label(String(localized: L10n.Button.chooseFiles), systemSymbol: .doc)
		}
		Button {
			onSend(.folder)
		} label: {
			Label(String(localized: L10n.Button.chooseFolder), systemSymbol: .folder)
		}
		if !savedDevicesModel.state.savedDevices.isEmpty {
			Divider()
			Menu {
				ForEach(savedDevicesModel.state.savedDevices) { device in
					Button(device.displayName) { onSendToDevice(device.endpointId) }
				}
			} label: {
				Label(String(localized: L10n.Send.menuSavedDevice), systemSymbol: .macbookAndIphone)
			}
		}
	}

	private func receiveRow(_ transfer: Transfer) -> some View {
		Button {
			select(transfer)
		} label: {
			TransferRow(
				transfer: transfer,
				thumbnail: nil,
				progress: transfer.status == .receiving
					? progressForTransfer(events: receiveModel.coreState.events, transferId: transfer.transferId)
					: nil,
				opensDetails: windowClass == .phone
			)
		}
		.buttonStyle(.plain)
		.tag(transfer.id)
		.swipeActions(edge: .trailing, allowsFullSwipe: true) {
			if transfer.status.isTerminalReceiveHistory {
				Button(role: .destructive) {
					receiveModel.requestDeleteHistoryItem(transfer.transferId)
				} label: {
					Label(String(localized: L10n.Button.deleteTransfer), systemSymbol: .trash)
				}
			}
		}
		.contextMenu {
			if transfer.status.isTerminalReceiveHistory {
				Button(role: .destructive) {
					receiveModel.requestDeleteHistoryItem(transfer.transferId)
				} label: {
					Label(String(localized: L10n.Button.deleteTransfer), systemSymbol: .trash)
				}
			}
		}
	}

	#if os(iOS)
	/// Send and Receive as the screen's two primary buttons. On macOS they live in
	/// the window toolbar and the File menu instead.
	private var primaryActions: some View {
		HStack(spacing: 10) {
			Menu {
				sendMenuItems
			} label: {
				Label(String(localized: L10n.Nav.send), systemSymbol: .arrowUp)
					.frame(maxWidth: .infinity)
			}
			.menuStyle(.button)
			.prominentButtonStyle()
			Button(action: onReceive) {
				Label(String(localized: L10n.Button.receive), systemSymbol: .arrowDown)
					.frame(maxWidth: .infinity)
			}
			.buttonStyle(.bordered)
		}
		.font(.headline)
		.controlSize(.extraLarge)
		.buttonBorderShape(.capsule)
	}
	#endif

	private var emptyState: some View {
		VStack(spacing: 0) {
			#if os(iOS)
			primaryActions.padding(.horizontal, 16).padding(.vertical, 8)
			#endif
			ContentUnavailableView {
				Label {
					Text(String(localized: L10n.Transfers.emptyTitle))
				} icon: {
					Image(systemSymbol: .drop).foregroundStyle(.tint)
				}
			} description: {
				Text(String(localized: L10n.Linux.emptyBody))
				Text(String(localized: L10n.Transfers.emptyConsent))
			} actions: {
				#if os(macOS)
				HStack(spacing: 8) {
					Button(String(localized: L10n.Button.sendFiles)) { onSend(.files) }
						.prominentButtonStyle()
					Button(String(localized: L10n.Button.openInvitation), action: onReceive)
				}
				.controlSize(.large)
				#endif
			}
		}
	}
}

/// Transfers split into what is running and what has finished, each in core order.
struct TransferSections: Equatable {
	let now: [Transfer]
	let earlier: [Transfer]

	init(_ transfers: [Transfer]) {
		now = transfers.filter { $0.status.isActive }
		earlier = transfers.filter { !$0.status.isActive }
	}

	var isEmpty: Bool { now.isEmpty && earlier.isEmpty }
}

extension TransferStatus {
	/// Still preparing, sharing or receiving: listed under Now.
	var isActive: Bool {
		switch self {
		case .importing, .sharing, .receiving: return true
		case .done, .failed, .cancelled, .stopped: return false
		}
	}
}

/// One transfer in either direction: status tile, name, status and size, and a
/// progress bar while it runs.
private struct TransferRow: View {
	let transfer: Transfer
	let thumbnail: Data?
	let progress: TransferProgress?
	let opensDetails: Bool

	var body: some View {
		HStack(spacing: 12) {
			leading
			VStack(alignment: .leading, spacing: 4) {
				Text(name)
					.font(VniType.rowTitle)
					.lineLimit(1)
				Text(L10n.Format.separatedPair(first: statusText, second: formatBytes(transfer.totalSize)))
					.font(VniType.rowDetail)
					.foregroundStyle(.secondary)
					.lineLimit(1)
				if transfer.status.isActive {
					progressBar
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			if let percent {
				Text(L10n.Format.percent(percent: percent))
					.font(VniType.rowDetail.monospacedDigit())
					.foregroundStyle(.secondary)
					.contentTransition(.numericText())
			}
			if opensDetails {
				Image(systemSymbol: .chevronForward)
					.font(.footnote.weight(.semibold))
					.foregroundStyle(.tertiary)
			}
		}
		.padding(.vertical, 2)
		.contentShape(Rectangle())
		.accessibilityElement(children: .combine)
	}

	@ViewBuilder
	private var leading: some View {
		if let thumbnail {
			FileArtwork(thumbnail: thumbnail)
				.frame(width: StatusTile.defaultSize, height: StatusTile.defaultSize)
		} else {
			StatusTile(symbol: transfer.statusSymbol, tone: transfer.statusTone)
		}
	}

	@ViewBuilder
	private var progressBar: some View {
		if let value = progress?.progress {
			ProgressView(value: value)
				.animation(.linear(duration: 0.5), value: value)
		} else {
			ProgressView().progressViewStyle(.linear)
		}
	}

	private var percent: Int? {
		progress?.progress.map { Int(($0 * 100).rounded(.down)) }
	}

	private var name: String {
		transfer.transferName ?? String(localized: transfer.direction == .send
			? L10n.Send.newTransferTitle
			: L10n.Receive.unknownTransfer)
	}

	private var statusText: String {
		progress?.label ?? statusLabel(transfer.status)
	}
}

extension Transfer {
	/// Status vocabulary shared by the platforms: direction while running, then the
	/// outcome. Colour is a third cue; the status word is always shown beside it.
	var statusSymbol: SFSymbol {
		switch status {
		case .importing, .sharing: return .arrowUp
		case .receiving: return .arrowDown
		case .done: return .checkmark
		case .failed: return .xmark
		case .cancelled, .stopped: return .nosign
		}
	}

	var statusTone: PillTone {
		switch status {
		case .importing, .sharing, .receiving: return .brand
		case .done: return .success
		case .failed: return .destructive
		case .cancelled, .stopped: return .neutral
		}
	}
}
