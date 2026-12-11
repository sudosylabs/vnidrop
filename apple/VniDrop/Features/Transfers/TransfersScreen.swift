import SFSafeSymbols
import SwiftUI

/// The screen people return to: what is running now, then recent transfers in
/// both directions. Send and Receive are its two toolbar actions. Wider windows
/// show the selected transfer's details beside the list; phones zoom into them.
struct TransfersScreen: View {
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	let windowClass: WindowClass
	@ObservedObject var savedDevicesModel: SavedDevicesModel
	let onSend: (ShareSourceKind) -> Void
	let onSendToDevice: (String) -> Void
	let onReceive: () -> Void
	var column: SplitColumn = .whole
	/// macOS: opens the inspector, for the Show Details command.
	var onShowDetails: () -> Void = {}

	/// Outgoing transfer pending a list-level delete confirmation.
	@State private var sendDeleteTarget: Transfer?
	/// Outgoing transfer pending a list-level stop-sharing confirmation.
	@State private var stopSharingTarget: Transfer?
	@State private var isDropTargeted = false
	@State private var dropTask: Task<Void, Never>?
	@Namespace private var zoom

	private var sections: TransferSections { TransferSections(sendModel.coreState.transfers) }
	private var showsDetailBeside: Bool {
		windowClass != .phone
			&& (sendModel.state.selectedTransferId != nil || receiveModel.state.selectedTransferId != nil)
	}

	var body: some View {
		switch column {
		case .whole: wholeScreen
		case .list: listColumn
		case .detail: detailColumn
		}
	}

	/// The list column of the macOS window: its title says what is running, and
	/// files dropped on it open the send review.
	private var listColumn: some View {
		Group {
			if sections.isEmpty {
				emptyState
			} else {
				#if os(macOS)
				macList
				#else
				list
				#endif
			}
		}
		#if os(macOS)
		// Fills the column even when the empty state is short, so the footer stays
		// on the window's bottom edge.
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.safeAreaInset(edge: .bottom, spacing: 0) { macFooter }
		#endif
		.overlay { if isDropTargeted { dropOutline } }
		.animation(.easeOut(duration: 0.15), value: isDropTargeted)
		.dropDestination(for: URL.self) { urls, _ in
			acceptDrop(urls)
		} isTargeted: { isDropTargeted = $0 }
		.navigationTitle(Text(String(localized: L10n.Linux.transfers)))
		#if os(macOS)
		.navigationSubtitle(listSubtitle)
		#endif
		.onChange(of: sendModel.state.selectedTransferId) { _, id in
			if id != nil { receiveModel.closeTransferDetails() }
		}
		.onChange(of: receiveModel.state.selectedTransferId) { _, id in
			if id != nil { sendModel.closeTransferDetails() }
		}
		.modifier(SendSheets(model: sendModel, deleteTarget: $sendDeleteTarget))
		.stopSharingConfirmation(target: $stopSharingTarget, model: sendModel)
		.modifier(ReceiveSheets(model: receiveModel))
		#if os(macOS)
		// Hosts the invitation sheet that Show Invitation opens; the phone layout
		// attaches it inside its own NavigationStack.
		.modifier(SendTransferNavigation(model: sendModel, pushesDetails: false, zoom: zoom))
		.focusedSceneValue(\.transferMenuActions, selectedTransfer.map { menuActions(for: $0) })
		#endif
	}

	/// The selected transfer, cross-faded when another is picked; nothing when
	/// none is, as the window leaves the column empty.
	private var detailColumn: some View {
		ZStack {
			if let id = sendModel.state.selectedTransferId {
				SendTransferDetail(model: sendModel)
					.id("send-\(id)")
					.transition(.opacity)
			} else if let id = receiveModel.state.selectedTransferId {
				ReceiveTransferDetail(model: receiveModel, savedDevices: savedDevicesModel.state.savedDevices, thumbnail: sendModel.state.transferThumbnails[id])
					.id("receive-\(id)")
					.transition(.opacity)
			} else {
				Color.clear
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
		.animation(.easeInOut(duration: 0.18), value: sendModel.state.selectedTransferId)
		.animation(.easeInOut(duration: 0.18), value: receiveModel.state.selectedTransferId)
	}

	private var listSubtitle: String {
		if sections.isEmpty { return "" }
		return sections.now.isEmpty
			? String(localized: L10n.Transfers.upToDate)
			: L10n.Transfers.inProgressCount(count: sections.now.count)
	}

	private var dropOutline: some View {
		RoundedRectangle(cornerRadius: 14)
			.strokeBorder(.tint, lineWidth: 3)
			.background(RoundedRectangle(cornerRadius: 14).fill(.tint.opacity(0.06)))
			.overlay {
				VStack(spacing: 4) {
					Image(systemSymbol: .squareAndArrowDown)
						.font(.system(size: 34, weight: .light))
						.foregroundStyle(.tint)
						.padding(.bottom, 8)
					Text(String(localized: L10n.Drop.toShareTitle)).font(.headline)
					Text(String(localized: L10n.Drop.toShareBody))
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
						.frame(maxWidth: 220)
				}
				.padding(24)
			}
			.padding(EdgeInsets(top: 4, leading: 10, bottom: 10, trailing: 10))
			.transition(.opacity)
			.allowsHitTesting(false)
	}

	/// One dropped folder shares that folder; otherwise the dropped files are
	/// shared and any folders among them are left out.
	private func acceptDrop(_ urls: [URL]) -> Bool {
		guard sendModel.canAcceptNewTransferFiles, !urls.isEmpty else { return false }
		let isFolder = urls.count == 1 && urls[0].hasDirectoryPath
		let picked = isFolder ? urls : urls.filter { !$0.hasDirectoryPath }
		guard !picked.isEmpty else { return false }
		dropTask?.cancel()
		dropTask = PickerSupport.loadShareSelection(picked, isDirectory: isFolder) { files in
			guard !files.isEmpty, sendModel.canAcceptNewTransferFiles else { return false }
			sendModel.onFilesPicked(files)
			return true
		}
		return true
	}

	private var wholeScreen: some View {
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
								ReceiveTransferDetail(model: receiveModel, savedDevices: savedDevicesModel.state.savedDevices, thumbnail: receiveModel.state.selectedTransferId.flatMap { sendModel.state.transferThumbnails[$0] })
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
			.modifier(SendTransferNavigation(model: sendModel, pushesDetails: windowClass == .phone, zoom: zoom))
			.modifier(ReceiveTransferNavigation(
				model: receiveModel,
				pushesDetails: windowClass == .phone,
				savedDevices: savedDevicesModel.state.savedDevices,
				zoom: zoom
			))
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
		.stopSharingConfirmation(target: $stopSharingTarget, model: sendModel)
		.modifier(ReceiveSheets(model: receiveModel))
	}

	@ToolbarContentBuilder
	private var toolbar: some ToolbarContent {
		ToolbarItem(placement: .primaryAction) {
			Button(action: onReceive) {
				#if os(iOS)
				Label(String(localized: L10n.Button.receive), systemSymbol: .qrcodeViewfinder)
					.labelStyle(.iconOnly)
				#else
				Label(String(localized: L10n.Button.receive), systemSymbol: .arrowDownToLine)
					.labelStyle(.titleAndIcon)
				#endif
			}
		}
		#if os(iOS)
		ToolbarSpacer(.fixed, placement: .primaryAction)
		#endif
		ToolbarItem(placement: .primaryAction) {
			#if os(iOS)
			Menu {
				sendMenuItems
			} label: {
				Label(String(localized: L10n.Nav.send), systemSymbol: .plus)
					.labelStyle(.titleAndIcon)
			}
			.menuStyle(.button)
			.glassProminentButtonStyle()
			#else
			Button { onSend(.files) } label: {
				Label(String(localized: L10n.Nav.send), systemSymbol: .arrowUpToLine)
					.labelStyle(.titleAndIcon)
			}
			.glassProminentButtonStyle()
			#endif
		}
		// The button brings its own glass; the bar's shared capsule would wrap it in a second one.
		.sharedBackgroundVisibility(.hidden)
	}

	private var list: some View {
		List(selection: selectionBinding) {
			if !sections.now.isEmpty {
				Section {
					ForEach(sections.now) { row(for: $0) }
				} header: {
					Text(String(localized: L10n.Transfers.sectionInProgress))
				}
			}
			if !sections.earlier.isEmpty {
				Section {
					ForEach(sections.earlier) { row(for: $0) }
				} header: {
					Text(String(localized: L10n.Transfers.sectionRecent))
				}
			}
		}
		#if os(iOS)
		.listStyle(.insetGrouped)
		.headerProminence(.increased)
		#endif
		.animation(.snappy(duration: 0.25), value: sections)
	}

	@ViewBuilder
	private func row(for transfer: Transfer) -> some View {
		Button {
			select(transfer)
		} label: {
			TransferRow(
				presentation: TransferPresenter.present(
					transfer,
					sendModel: sendModel,
					receiveModel: receiveModel,
					savedDevices: savedDevicesModel.state.savedDevices
				),
				thumbnail: sendModel.state.transferThumbnails[transfer.transferId],
				glyph: TransferGlyph(name: transfer.transferName, fileCount: transfer.fileCount),
				opensDetails: windowClass == .phone,
				date: transfer.updatedDate
			)
			#if os(iOS)
			.matchedTransitionSource(id: transfer.id, in: zoom)
			#endif
		}
		.buttonStyle(.plain)
		// Inset to the text column: a failure status starts with a symbol, which the
		// list would otherwise take as the separator inset.
		.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 52 }
		#if os(macOS)
		.listRowSeparator(.hidden)
		#endif
		.tag(transfer.id)
		.transition(.asymmetric(
			insertion: .scale(scale: 0.96).combined(with: .opacity),
			removal: .opacity
		))
		.swipeActions(edge: .trailing, allowsFullSwipe: true) { deleteAction(transfer) }
		.contextMenu { contextMenu(transfer) }
	}

	@ViewBuilder
	private func deleteAction(_ transfer: Transfer) -> some View {
		switch transfer.direction {
		case .send:
			Button(role: .destructive) {
				sendDeleteTarget = transfer
			} label: {
				Label(String(localized: L10n.Button.deleteTransfer), systemSymbol: .trash)
			}
		case .receive:
			if transfer.status.isTerminalReceiveHistory {
				Button(role: .destructive) {
					receiveModel.requestDeleteHistoryItem(transfer.transferId)
				} label: {
					Label(String(localized: L10n.Button.deleteTransfer), systemSymbol: .trash)
				}
			}
		}
	}

	@ViewBuilder
	private func contextMenu(_ transfer: Transfer) -> some View {
		#if os(macOS)
		let actions = menuActions(for: transfer)
		Button(String(localized: L10n.Macos.showDetails)) { actions.showDetails?() }
		if let showInvitation = actions.showInvitation {
			Button(String(localized: L10n.Macos.showInvitation), action: showInvitation)
		}
		if let showInFinder = actions.showInFinder {
			Button(String(localized: L10n.Apple.showInFinder), action: showInFinder)
		}
		Divider()
		if let stopSharing = actions.stopSharing {
			Button(String(localized: L10n.Send.stopSharing), action: stopSharing)
		}
		deleteAction(transfer)
		#else
		if transfer.direction == .send {
			if transfer.ticket != nil && transfer.status == .sharing {
				Button {
					sendModel.openShareTarget(transfer.transferId)
				} label: {
					Label(String(localized: L10n.Transfer.shareTitle), systemSymbol: .squareAndArrowUp)
				}
			}
			if transfer.status == .sharing {
				Button(role: .destructive) {
					stopSharingTarget = transfer
				} label: {
					Label(String(localized: L10n.Send.stopSharing), systemSymbol: .stopCircle)
				}
			}
			Divider()
		}
		deleteAction(transfer)
		#endif
	}

	#if os(macOS)
	private var macList: some View {
		MacTransferList(
			sections: sections,
			presentation: {
				TransferPresenter.present(
					$0, sendModel: sendModel, receiveModel: receiveModel,
					savedDevices: savedDevicesModel.state.savedDevices)
			},
			thumbnail: { sendModel.state.transferThumbnails[$0.transferId] },
			selection: selectionBinding,
			onOpen: { transfer in
				select(transfer)
				onShowDetails()
			},
			onStop: { transfer in
				switch transfer.direction {
				case .send: stopSharingTarget = transfer
				case .receive: receiveModel.cancelActiveReceive()
				}
			},
			rowMenu: { contextMenu($0) }
		)
	}

	/// Where received files land, as AirDrop's window footer says it.
	private var macFooter: some View {
		VStack(spacing: 0) {
			Divider()
			HStack(spacing: 0) {
				if let folder = receiveModel.state.receiveFolder?.displayName {
					Text(L10n.Macos.receivedFilesGoTo(folder: folder))
				}
				Spacer(minLength: 0)
			}
			.font(.caption)
			.foregroundStyle(.secondary)
			.lineLimit(1)
			.padding(.horizontal, 14)
			.frame(height: 30)
		}
		.background(.bar)
	}

	private var selectedTransfer: Transfer? {
		if let id = sendModel.state.selectedTransferId { return transfer(id, .send) }
		return receiveModel.state.selectedTransferId.flatMap { transfer($0, .receive) }
	}

	/// What the Transfer menu and the row's context menu can do with `transfer`.
	private func menuActions(for transfer: Transfer) -> TransferMenuActions {
		var actions = TransferMenuActions(showDetails: {
			select(transfer)
			onShowDetails()
		})
		switch transfer.direction {
		case .send:
			if transfer.status == .sharing {
				if transfer.ticket != nil {
					actions.showInvitation = { sendModel.openShareTarget(transfer.transferId) }
				}
				actions.stopSharing = { stopSharingTarget = transfer }
			}
			actions.delete = { sendDeleteTarget = transfer }
		case .receive:
			if transfer.status == .done && receiveModel.canShowReceivedFiles {
				actions.showInFinder = { receiveModel.showReceivedFiles(of: transfer) }
			}
			if transfer.status.isTerminalReceiveHistory {
				actions.delete = { receiveModel.requestDeleteHistoryItem(transfer.transferId) }
			}
		}
		return actions
	}
	#endif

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
			Label(String(localized: L10n.Button.sendFiles), systemSymbol: .doc)
		}
		Button {
			onSend(.folder)
		} label: {
			Label(String(localized: L10n.Button.sendFolder), systemSymbol: .folder)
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

	private var emptyState: some View {
		#if os(macOS)
		ContentUnavailableView {
			Label {
				Text(String(localized: L10n.Transfers.emptyTitleMac))
			} icon: {
				Image(systemSymbol: .arrowUpArrowDown)
			}
		} description: {
			Text(String(localized: L10n.Macos.emptyShortcuts))
		} actions: {
			HStack(spacing: 8) {
				Button(String(localized: L10n.Button.openInvitationEllipsis), action: onReceive)
				Button(String(localized: L10n.Button.sendFilesEllipsis)) { onSend(.files) }
					.keyboardShortcut(.defaultAction)
			}
			.fixedSize()
		}
		#else
		ContentUnavailableView {
			Label {
				Text(String(localized: L10n.Transfers.emptyTitle))
			} icon: {
				Image(systemSymbol: .arrowUpArrowDown)
			}
		} description: {
			Text(String(localized: L10n.Transfers.emptyBody))
		} actions: {
			HStack(spacing: 10) {
				Button(String(localized: L10n.Nav.send)) { onSend(.files) }
					.prominentButtonStyle()
				Button(String(localized: L10n.Button.receive), action: onReceive)
					.buttonStyle(.bordered)
			}
			.buttonBorderShape(.capsule)
			.controlSize(.large)
		}
		#endif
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

/// One transfer in either direction: its artwork, name and status, and a bar
/// while bytes move. A failure adds a red warning glyph to the status.
struct TransferRow: View {
	@Environment(\.vniColors) private var colors
	let presentation: TransferPresentation
	let thumbnail: Data?
	let glyph: TransferGlyph
	let opensDetails: Bool
	var date: Date?

	var body: some View {
		#if os(macOS)
		macBody
		#else
		phoneBody
		#endif
	}

	#if os(macOS)
	/// Mail-style: a 32 pt thumbnail, the name in bold with the percent or date
	/// trailing, the status below and a thin bar while bytes move.
	private var macBody: some View {
		HStack(spacing: 10) {
			TransferArtwork(thumbnail: thumbnail, glyph: glyph, size: 32, cornerRadius: 6)
			VStack(alignment: .leading, spacing: 0) {
				HStack(alignment: .firstTextBaseline, spacing: 8) {
					Text(presentation.title)
						.fontWeight(.semibold)
						.lineLimit(1)
					Spacer(minLength: 0)
					trailing
						.font(.subheadline.monospacedDigit())
						.foregroundStyle(.secondary)
				}
				HStack(spacing: 4) {
					if presentation.isFailure {
						Image(systemSymbol: .exclamationmarkTriangleFill)
							.imageScale(.small)
							.foregroundStyle(.orange)
					}
					Text(presentation.status)
				}
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.lineLimit(1)
				if presentation.isLive {
					bar.controlSize(.mini).padding(.top, 5)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.padding(.vertical, 6)
		.contentShape(Rectangle())
		.accessibilityElement(children: .combine)
	}

	@ViewBuilder
	private var trailing: some View {
		if let percent = presentation.percentText {
			Text(percent)
				.contentTransition(.numericText())
				.animation(.smooth, value: presentation.fraction)
		} else if let date {
			Text(TransferRow.dateLabel(date))
		}
	}
	#endif

	/// The time today, “Yesterday”, a weekday within the week, then the day and
	/// month, as Mail labels its rows.
	static func dateLabel(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
		let style = Date.FormatStyle(
			locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
		if calendar.isDate(date, inSameDayAs: now) {
			return date.formatted(style.hour().minute())
		}
		let days = calendar.dateComponents(
			[.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
		).day ?? 0
		if days == 1 {
			// Not DateFormatter's relative formatting: it measures from the real
			// clock, so a label for another `now` came out as a plain date.
			let formatter = RelativeDateTimeFormatter()
			formatter.calendar = calendar
			formatter.locale = calendar.locale ?? .current
			formatter.dateTimeStyle = .named
			formatter.formattingContext = .beginningOfSentence
			return formatter.localizedString(from: DateComponents(day: -1))
		}
		if days > 1 && days < 7 {
			return date.formatted(style.weekday(.abbreviated))
		}
		return date.formatted(style.day().month(.abbreviated))
	}

	private var phoneBody: some View {
		HStack(spacing: 12) {
			TransferArtwork(thumbnail: thumbnail, glyph: glyph, size: 40, cornerRadius: 7)
			VStack(alignment: .leading, spacing: 2) {
				Text(presentation.title)
					.font(.body)
					.lineLimit(1)
				statusLine
				if presentation.isLive {
					bar.padding(.top, 5)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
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
	private var statusLine: some View {
		HStack(spacing: 4) {
			if presentation.isFailure {
				Image(systemSymbol: .exclamationmarkTriangle)
					.imageScale(.small)
			}
			Text(presentation.statusWithPercent)
				.contentTransition(.numericText())
				.animation(.smooth, value: presentation.fraction)
		}
		.font(.subheadline)
		.foregroundStyle(presentation.isFailure ? AnyShapeStyle(colors.danger) : AnyShapeStyle(.secondary))
		.lineLimit(1)
	}

	@ViewBuilder
	private var bar: some View {
		if let value = presentation.fraction {
			ProgressView(value: value)
				.animation(.smooth, value: value)
		} else {
			ProgressView().progressViewStyle(.linear)
		}
	}
}

private extension View {
	/// Asks before a share started from a list or menu stops, as the details do.
	func stopSharingConfirmation(target: Binding<Transfer?>, model: SendModel) -> some View {
		confirmationDialog(
			String(localized: L10n.Send.stopSharingTitle),
			isPresented: Binding(get: { target.wrappedValue != nil }, set: { if !$0 { target.wrappedValue = nil } }),
			titleVisibility: .visible,
			presenting: target.wrappedValue
		) { transfer in
			Button(String(localized: L10n.Send.stopSharing), role: .destructive) {
				model.stopSharing(transferId: transfer.transferId)
			}
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
		} message: { _ in
			Text(String(localized: L10n.Send.stopSharingDescription))
		}
	}
}
