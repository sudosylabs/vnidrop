import SwiftUI
import SFSafeSymbols
#if os(macOS)
import AppKit
#endif

/// The selected saved device's details, pushed on phones and shown beside the
/// list on wider windows.
struct SavedDeviceDetail: View {
	@ObservedObject var model: SavedDevicesModel
	let windowClass: WindowClass

	var body: some View {
		if let peerId = model.state.selectedPeerId {
			#if os(macOS)
			if model.state.device(peerId) == nil, model.state.hasAttentionRequest(peerId) {
				AttentionRequestInspector(model: model, peerEndpointId: peerId)
			} else {
				SavedDeviceDetailsView(model: model, peerEndpointId: peerId, windowClass: windowClass,
									   onClose: model.closeDevice)
			}
			#else
			SavedDeviceDetailsView(model: model, peerEndpointId: peerId, windowClass: windowClass,
								   onClose: model.closeDevice)
			#endif
		}
	}
}

#if os(macOS)
/// A selected request on the Mac: who is asking, what remembering allows, and
/// the answer. Phones answer in the list row instead.
private struct AttentionRequestInspector: View {
	@ObservedObject var model: SavedDevicesModel
	let peerEndpointId: String

	private var state: SavedDevicesState { model.state }
	private var busy: Bool { state.busyPeerIds.contains(peerEndpointId) }
	private var relationship: DeviceRelationshipModel? {
		state.pendingRelationships.first { $0.remoteEndpointId == peerEndpointId }
	}
	private var eligibility: PairingEligibilityModel? {
		state.eligibilities.first { $0.peerEndpointId == peerEndpointId }
	}
	/// The untrusted hint from the qualifying transfer: the only name an unsaved
	/// peer has.
	private var name: String {
		eligibility?.remoteDisplayName ?? String(localized: L10n.Saved.devicesUnnamed)
	}

	var body: some View {
		Form {
			Section {
				VStack(alignment: .leading, spacing: 12) {
					HStack(spacing: 14) {
						Image(systemSymbol: DeviceSymbol.forName(eligibility?.remoteDisplayName))
							.font(.system(size: 32, weight: .light))
							.foregroundStyle(.secondary)
							.frame(width: 40)
							.accessibilityHidden(true)
						VStack(alignment: .leading, spacing: 3) {
							Text(name)
								.font(.system(size: 15, weight: .semibold))
								.lineLimit(2)
							Text(String(localized: detail))
								.font(VniType.rowDetail)
								.foregroundStyle(.secondary)
						}
						.frame(maxWidth: .infinity, alignment: .leading)
					}
					if let explanation {
						Text(explanation)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
					if let accept {
						HStack(spacing: 8) {
							Button(String(localized: accept.title), action: accept.run)
								.keyboardShortcut(.defaultAction)
							Button(String(localized: L10n.Saved.devicesDeclineAction), action: decline)
						}
						.disabled(busy)
					}
				}
				.padding(.vertical, 4)
			}
		}
		.formStyle(.grouped)
		.frame(maxWidth: 680)
		.frame(maxWidth: .infinity)
		.navigationTitle(Text(name))
		.overlay(alignment: .top) {
			if busy { ProgressView().controlSize(.small).padding(.top, 6) }
		}
	}

	private var detail: String.LocalizationValue {
		switch relationship?.state {
		case .pendingIncoming: return L10n.Saved.devicesPendingIncoming
		case .pendingOutgoing, .saved, .revoked, .blocked: return L10n.Saved.devicesPendingOutgoing
		case nil: return L10n.Saved.devicesEligibilityTitle
		}
	}

	private var explanation: String? {
		switch relationship?.state {
		case .pendingIncoming: return L10n.Pairing.requestBody(device: name)
		case .pendingOutgoing, .saved, .revoked, .blocked: return nil
		case nil: return String(localized: L10n.Pairing.allowBody)
		}
	}

	/// An outgoing request waits on the other device, so it has nothing to answer.
	private var accept: (title: String.LocalizationValue, run: () -> Void)? {
		switch relationship?.state {
		case .pendingIncoming:
			return (L10n.Saved.devicesAcceptPairingAction, { model.acceptIncoming(peerEndpointId) })
		case .pendingOutgoing, .saved, .revoked, .blocked: return nil
		case nil: return (L10n.Saved.devicesRememberAction, { model.rememberEligible(peerEndpointId) })
		}
	}

	private func decline() {
		if relationship != nil {
			model.declineIncoming(peerEndpointId)
		} else {
			model.declineEligible(peerEndpointId)
		}
	}
}
#endif

/// Per-device details: Send files, this device's direct transfers with their
/// lifecycle actions, and Label, Forget and Block in the toolbar menu.
private struct SavedDeviceDetailsView: View {
	@ObservedObject var model: SavedDevicesModel
	let peerEndpointId: String
	let windowClass: WindowClass
	let onClose: () -> Void

	/// Which destructive action is awaiting confirmation.
	@State private var confirming: DestructiveAction?
	#if os(macOS)
	/// The Mac edits the label in place; this holds it until Return or focus loss.
	@State private var nameDraft = ""
	@FocusState private var nameFocused: Bool
	#endif

	private enum DestructiveAction: String, Identifiable {
		case forget
		case block
		var id: String { rawValue }
	}

	private var state: SavedDevicesState { model.state }
	private var device: SavedDeviceModel? { state.device(peerEndpointId) }
	private var busy: Bool { state.busyPeerIds.contains(peerEndpointId) }
	private var transfers: [SavedDeviceTransferItem] { state.transfers(for: peerEndpointId) }

	var body: some View {
		Group {
			if let device {
				content(device)
			} else {
				// The device can disappear underneath us — forget, block, or a peer
				// reinstall all remove it. Close rather than render a stale identity.
				Color.clear.onAppear(perform: onClose)
			}
		}
		.confirmationDialog(
			Text(String(localized: confirming == .block
				? L10n.Saved.devicesBlockConfirmTitle
				: L10n.Saved.devicesForgetConfirmTitle)),
			isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
			titleVisibility: .visible
		) {
			Button(String(localized: L10n.Button.cancel), role: .cancel) { confirming = nil }
			Button(
				String(localized: confirming == .block
					? L10n.Saved.devicesBlockAction
					: L10n.Saved.devicesForgetAction),
				role: .destructive
			) {
				let action = confirming
				confirming = nil
				switch action {
				case .forget: model.forget(peerEndpointId)
				case .block: model.block(peerEndpointId)
				case nil: break
				}
			}
		} message: {
			let name = device?.displayName ?? String(localized: L10n.Saved.devicesUnnamed)
			Text(confirming == .block
				? L10n.Saved.devicesBlockConfirmBody(device: name)
				: L10n.Saved.devicesForgetConfirmBody(device: name))
		}
		#if os(macOS)
		.onChange(of: device?.localLabel, initial: true) { _, label in
			if !nameFocused { nameDraft = label ?? device?.remoteDisplayName ?? "" }
		}
		.onChange(of: nameFocused) { _, focused in
			if !focused, let device { commitName(device) }
		}
		#else
		.sheet(isPresented: Binding(
			get: { state.labelingPeerId == peerEndpointId },
			set: { if !$0 { model.dismissLabelEditor() } }
		)) {
			LabelEditorSheet(model: model, windowClass: windowClass)
		}
		#endif
		.sheet(isPresented: Binding(
			get: { state.sendTargetPeerId == peerEndpointId },
			set: { if !$0 { model.cancelSend() } }
		)) {
			TargetedSendSheet(
				model: model,
				windowClass: windowClass,
				deviceName: device?.displayName ?? String(localized: L10n.Saved.devicesUnnamed)
			)
		}
	}

	#if os(macOS)
	/// Saves the in-place name through the same label path the iOS sheet uses.
	/// The field starts on the device's own name; an empty field, or that name
	/// typed back, clears the label rather than storing a copy of it.
	private func commitName(_ device: SavedDeviceModel) {
		let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
		let label = trimmed == device.remoteDisplayName ? "" : trimmed
		guard label != (device.localLabel ?? "") else {
			if trimmed.isEmpty { nameDraft = device.remoteDisplayName ?? "" }
			return
		}
		model.openLabelEditor(peerEndpointId)
		model.setLabelDraft(label)
		model.saveLabel()
	}
	#endif

	private var sendButton: some View {
		Button {
			model.beginSend(to: peerEndpointId)
		} label: {
			Label(String(localized: L10n.Saved.devicesSendAction), systemSymbol: .arrowUp)
				.frame(maxWidth: .infinity)
		}
		.prominentButtonStyle()
		.controlSize(.large)
		.disabled(busy)
	}

	@ViewBuilder
	private func content(_ device: SavedDeviceModel) -> some View {
		Form {
			#if os(macOS)
			Section {
				HStack(spacing: 12) {
					DeviceHeader(device: device)
					Button(String(localized: L10n.Button.sendFilesEllipsis)) { model.beginSend(to: peerEndpointId) }
						.keyboardShortcut(.defaultAction)
						.disabled(busy)
					// Forget and Block change what this device may do, so they sit
					// behind the menu beside the page's one everyday action.
					Menu {
						Button(String(localized: L10n.Saved.devicesForgetAction) + "…") { confirming = .forget }
						Button(String(localized: L10n.Saved.devicesBlockAction) + "…", role: .destructive) {
							confirming = .block
						}
					} label: {
						Image(systemSymbol: .ellipsisCircle)
					}
					.menuStyle(.borderlessButton)
					.menuIndicator(.hidden)
					.fixedSize()
					.help(L10n.Saved.devicesMoreActions(device: device.displayName))
					.accessibilityLabel(L10n.Saved.devicesMoreActions(device: device.displayName))
					.disabled(busy)
				}
			}
			Section {
				LabeledContent {
					TextField(
						device.remoteDisplayName ?? String(localized: L10n.Saved.devicesLabelPlaceholder),
						text: $nameDraft
					)
					.labelsHidden()
					.textFieldStyle(.roundedBorder)
					.multilineTextAlignment(.leading)
					.frame(width: 200)
					.focused($nameFocused)
					.onSubmit { commitName(device) }
					.disabled(busy)
				} label: {
					Text(String(localized: L10n.Field.name))
					Text(String(localized: L10n.Macos.deviceNameFooter))
				}
				// The whole ID, unbroken and copyable: it is what two people compare
				// to tell a device from an impostor with the same name.
				MacCopyableId(label: String(localized: L10n.Device.idLabel), value: device.endpointId, boxed: false)
			}
			Section {
				if transfers.isEmpty {
					Text(String(localized: L10n.Saved.devicesTransferEmpty))
						.foregroundStyle(.secondary)
				} else {
					ForEach(transfers) { transfer in
						MacTargetedTransferRow(
							transfer: transfer,
							busy: state.busyTransferIds.contains(transfer.id) || state.pullingTransferIds.contains(transfer.id),
							cancelEnabled: !state.busyTransferIds.contains(transfer.id),
							onReceive: { model.receiveTargetedTransfer(transfer.id) },
							onResume: { model.resumeTargetedTransfer(transfer.id) },
							onCancel: { model.cancelTargetedTransfer(transfer.id) },
							onDelete: { model.deleteTargetedTransfer(transfer.id) }
						)
					}
				}
			} header: {
				Text(String(localized: L10n.Saved.devicesTransfersTitle))
			} footer: {
				Text(String(localized: L10n.Saved.devicesApprovalNote))
			}
			#else
			Section {
				DeviceHeader(device: device)
				sendButton
			}

			Section {
				if transfers.isEmpty {
					Text(String(localized: L10n.Saved.devicesTransferEmpty))
						.foregroundStyle(.secondary)
				} else {
					ForEach(transfers) { transfer in
						TargetedTransferRow(
							transfer: transfer,
							busy: state.busyTransferIds.contains(transfer.id) || state.pullingTransferIds.contains(transfer.id),
							cancelEnabled: !state.busyTransferIds.contains(transfer.id),
							onReceive: { model.receiveTargetedTransfer(transfer.id) },
							onResume: { model.resumeTargetedTransfer(transfer.id) },
							onCancel: { model.cancelTargetedTransfer(transfer.id) },
							onDelete: { model.deleteTargetedTransfer(transfer.id) }
						)
					}
				}
			} header: {
				Text(String(localized: L10n.Saved.devicesTransfersTitle))
			} footer: {
				Text(String(localized: L10n.Saved.devicesApprovalNote))
			}

			Section {
				TechnicalDetails(endpointId: device.endpointId)
			}
			#endif
		}
		.formStyle(.grouped)
		#if os(macOS)
		// A device page fills the window, as System Settings' panes do, without
		// stretching its rows across a wide window.
		.frame(maxWidth: 680)
		.frame(maxWidth: .infinity)
		.navigationTitle(Text(device.displayName))
		#else
		.navigationTitle(Text(device.displayName))
		.navigationBarTitleDisplayMode(.inline)
		#endif
		#if os(iOS)
		.toolbar {
			ToolbarItem(placement: .primaryAction) {
				Menu {
					Button {
						model.openLabelEditor(peerEndpointId)
					} label: {
						Label(String(localized: L10n.Saved.devicesLabelAction), systemSymbol: .pencil)
					}
					Divider()
					Button(role: .destructive) {
						confirming = .forget
					} label: {
						Label(String(localized: L10n.Saved.devicesForgetAction), systemSymbol: .trash)
					}
					Button(role: .destructive) {
						confirming = .block
					} label: {
						Label(String(localized: L10n.Saved.devicesBlockAction), systemSymbol: .nosign)
					}
				} label: {
					Label(L10n.Saved.devicesMoreActions(device: device.displayName), systemSymbol: .ellipsisCircle)
				}
				.disabled(busy)
			}
		}
		#endif
		.overlay(alignment: .top) {
			if busy { ProgressView().controlSize(.small).padding(.top, 6) }
		}
	}
}

// MARK: - Pieces

private struct DeviceHeader: View {
	let device: SavedDeviceModel

	var body: some View {
		HStack(spacing: 14) {
			#if os(macOS)
			Image(systemSymbol: DeviceSymbol.forName(device.displayNameOrNil))
				.font(.system(size: 32, weight: .light))
				.foregroundStyle(.secondary)
				.frame(width: 40)
				.accessibilityHidden(true)
			#else
			StatusTile(symbol: .macbookAndIphone, tone: .brand, size: 48)
			#endif
			VStack(alignment: .leading, spacing: 3) {
				Text(device.displayName)
					#if os(macOS)
					.font(.system(size: 15, weight: .semibold))
					#else
					.font(VniType.titleLarge)
					#endif
					.lineLimit(2)
				if let lastSeen = device.lastSeenText() {
					Text(lastSeen)
						.font(VniType.rowDetail)
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
				// The authenticated peer-supplied name, shown only when a local
				// label overrides it, so the user can tell the two apart.
				if device.localLabel?.isEmpty == false, let remote = device.remoteDisplayName {
					Text(L10n.Saved.devicesAuthenticatedName(name: remote))
						.font(VniType.rowDetail)
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.padding(.vertical, 4)
	}
}

/// One targeted transfer. The action its state actually calls for is a visible
/// button; everything else lives behind an overflow menu so a list of transfers
/// does not turn into a wall of buttons.
private struct TargetedTransferRow: View {
	let transfer: SavedDeviceTransferItem
	let busy: Bool
	let cancelEnabled: Bool
	let onReceive: () -> Void
	let onResume: () -> Void
	let onCancel: () -> Void
	let onDelete: () -> Void

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 12) {
				StatusTile(symbol: transfer.direction == .outgoing ? .arrowUp : .arrowDown, tone: transfer.state.tone)
				VStack(alignment: .leading, spacing: 2) {
					Text(name)
						.font(VniType.rowTitle)
						.lineLimit(1)
						.truncationMode(.middle)
					Text(L10n.Saved.devicesTransferFiles(
						count: "\(transfer.fileCount)",
						size: formatBytes(transfer.totalSize)
					))
					.font(VniType.rowDetail)
					.foregroundStyle(.secondary)
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				if busy {
					ProgressView().controlSize(.small)
				} else {
					StatusPill(label: transfer.state.label, tone: transfer.state.tone)
				}
			}

			HStack(spacing: 8) {
				Spacer(minLength: 0)

				if let primary = primaryAction {
					Button(String(localized: primary.title), action: primary.run)
						.prominentButtonStyle()
						.controlSize(.small)
						.disabled(busy)
				}
				if !overflowActions.isEmpty {
					Menu {
						ForEach(overflowActions, id: \.id) { action in
							Button(String(localized: action.title), role: .destructive, action: action.run)
						}
					} label: {
						Image(systemSymbol: .ellipsisCircle)
					}
					.menuStyle(.borderlessButton)
					.menuIndicator(.hidden)
					.fixedSize()
					.disabled(transfer.availableActions.contains(.cancel) ? !cancelEnabled : busy)
				}
			}

			if let progress = transfer.progressFraction {
				ProgressView(value: progress)
				Text(L10n.Saved.devicesTransferProgress(
					verified: formatBytes(transfer.verifiedBytes),
					total: formatBytes(transfer.totalSize)
				))
				.font(VniType.rowDetail)
				.foregroundStyle(.secondary)
			}
		}
		.padding(.vertical, 2)
	}

	private var name: String {
		transfer.transferName.isEmpty
			? String(localized: L10n.Saved.devicesUnnamed)
			: transfer.transferName
	}

	private struct TransferAction {
		let id: String
		let title: String.LocalizationValue
		let run: () -> Void
	}

	/// At most one of receive/resume applies: one state each, receiving side only.
	private var primaryAction: TransferAction? {
		if transfer.availableActions.contains(.receive) {
			return TransferAction(id: "receive", title: L10n.Saved.devicesTransferReceive, run: onReceive)
		}
		if transfer.availableActions.contains(.resume) {
			return TransferAction(id: "resume", title: L10n.Saved.devicesTransferResume, run: onResume)
		}
		return nil
	}

	private var overflowActions: [TransferAction] {
		var actions: [TransferAction] = []
		if transfer.availableActions.contains(.cancel) {
			actions.append(TransferAction(id: "cancel", title: L10n.Saved.devicesTransferCancel, run: onCancel))
		}
		if transfer.availableActions.contains(.delete) {
			actions.append(TransferAction(id: "delete", title: L10n.Saved.devicesTransferDelete, run: onDelete))
		}
		return actions
	}
}

#if os(macOS)
/// A direct transfer on the Mac device page: one compact row with the file
/// icon, and the state and date where Finder puts a value.
private struct MacTargetedTransferRow: View {
	let transfer: SavedDeviceTransferItem
	let busy: Bool
	let cancelEnabled: Bool
	let onReceive: () -> Void
	let onResume: () -> Void
	let onCancel: () -> Void
	let onDelete: () -> Void

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 8) {
				Image(nsImage: NSWorkspace.shared.icon(for: MacFileIcon.contentType(
					name: transfer.transferName, fileCount: transfer.fileCount)))
					.resizable()
					.frame(width: 16, height: 16)
					.accessibilityHidden(true)
				Text(transfer.transferName.isEmpty ? String(localized: L10n.Saved.devicesUnnamed) : transfer.transferName)
					.lineLimit(1)
					.truncationMode(.middle)
					.frame(maxWidth: .infinity, alignment: .leading)
				if busy {
					ProgressView().controlSize(.small)
				} else {
					Text(verbatim: "\(transfer.state.label) · \(MacTransferDate.label(Date(timeIntervalSince1970: TimeInterval(transfer.updatedAt) / 1000)))")
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
				if transfer.availableActions.contains(.receive) {
					Button(String(localized: L10n.Saved.devicesTransferReceive), action: onReceive)
						.controlSize(.small)
						.disabled(busy)
				} else if transfer.availableActions.contains(.resume) {
					Button(String(localized: L10n.Saved.devicesTransferResume), action: onResume)
						.controlSize(.small)
						.disabled(busy)
				}
				if hasOverflow {
					Menu { overflowItems } label: { Image(systemSymbol: .ellipsisCircle) }
						.menuStyle(.borderlessButton)
						.menuIndicator(.hidden)
						.fixedSize()
						.foregroundStyle(.secondary)
				}
			}
			if let progress = transfer.progressFraction {
				ProgressView(value: progress).controlSize(.small)
			}
		}
		.contextMenu { overflowItems }
	}

	private var hasOverflow: Bool {
		transfer.availableActions.contains(.cancel) || transfer.availableActions.contains(.delete)
	}

	@ViewBuilder
	private var overflowItems: some View {
		if transfer.availableActions.contains(.cancel) {
			Button(String(localized: L10n.Saved.devicesTransferCancel), role: .destructive, action: onCancel)
				.disabled(!cancelEnabled)
		}
		if transfer.availableActions.contains(.delete) {
			Button(String(localized: L10n.Saved.devicesTransferDelete), role: .destructive, action: onDelete)
				.disabled(busy)
		}
	}
}
#endif

// MARK: - Sheets

/// Label editor. Stays open and keeps its draft when the write fails, and blocks
/// its own dismissal while saving, so the retry path always survives.
///
/// Split per platform on purpose: macOS gets a compact dialog with one trailing
/// button row, iOS gets the native Cancel/Save toolbar. A single shared layout
/// produced two competing button rows and a lot of dead space.
private struct LabelEditorSheet: View {
	@ObservedObject var model: SavedDevicesModel
	let windowClass: WindowClass

	private var isSaving: Bool { model.state.isSavingLabel }

	/// The peer's own authenticated name, shown so it is obvious the label is a
	/// local override rather than a rename on the other device.
	private var remoteName: String? {
		guard let peerId = model.state.labelingPeerId else { return nil }
		guard let remote = model.state.device(peerId)?.remoteDisplayName, !remote.isEmpty else {
			return nil
		}
		return remote
	}

	private var field: some View {
		TextField(
			String(localized: L10n.Saved.devicesLabelPlaceholder),
			text: Binding(
				get: { model.state.labelDraft },
				set: { model.setLabelDraft($0) }
			)
		)
		.textFieldStyle(.roundedBorder)
		.labelsHidden()
		.disabled(isSaving)
		.onSubmit { if model.state.canSaveLabel { model.saveLabel() } }
	}

	var body: some View {
		#if os(macOS)
		VStack(alignment: .leading, spacing: 14) {
			VStack(alignment: .leading, spacing: 4) {
				Text(String(localized: L10n.Saved.devicesLabelTitle))
					.font(.headline)
				if let remoteName {
					Text(L10n.Saved.devicesAuthenticatedName(name: remoteName))
						.font(.subheadline)
						.foregroundStyle(.secondary)
						.lineLimit(1)
						.truncationMode(.middle)
				}
			}
			field
			HStack(spacing: 10) {
				Button(String(localized: L10n.Saved.devicesLabelClear), role: .destructive) {
					model.clearLabel()
				}
				.buttonStyle(.link)
				// Nothing to clear when the device has no label yet.
				.disabled(isSaving || !model.state.hasExistingLabel)
				Spacer(minLength: 12)
				if isSaving { ProgressView().controlSize(.small) }
				Button(String(localized: L10n.Button.cancel), action: model.dismissLabelEditor)
					.keyboardShortcut(.cancelAction)
					.disabled(isSaving)
				Button(String(localized: L10n.Saved.devicesLabelSave), action: model.saveLabel)
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
					.disabled(isSaving || !model.state.canSaveLabel)
			}
		}
		.padding(20)
		.frame(width: 420)
		.interactiveDismissDisabled(isSaving)
		#else
		NavigationStack {
			Form {
				Section {
					field
				} footer: {
					if let remoteName {
						Text(L10n.Saved.devicesAuthenticatedName(name: remoteName))
					}
				}
				Section {
					Button(String(localized: L10n.Saved.devicesLabelClear), role: .destructive) {
						model.clearLabel()
					}
					.disabled(isSaving || !model.state.hasExistingLabel)
				}
			}
			.navigationTitle(Text(String(localized: L10n.Saved.devicesLabelTitle)))
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button(String(localized: L10n.Button.cancel), action: model.dismissLabelEditor)
						.disabled(isSaving)
				}
				ToolbarItem(placement: .confirmationAction) {
					if isSaving {
						ProgressView().controlSize(.small)
					} else {
						Button(String(localized: L10n.Saved.devicesLabelSave), action: model.saveLabel)
							.disabled(!model.state.canSaveLabel)
					}
				}
			}
		}
		.sheetSize(windowClass: windowClass, minWidth: 380, minHeight: 240)
		.interactiveDismissDisabled(isSaving)
		#endif
	}
}

/// Hosts the targeted-send composer.
private struct TargetedSendSheet: View {
	@ObservedObject var model: SavedDevicesModel
	let windowClass: WindowClass
	let deviceName: String

	var body: some View {
		#if os(macOS)
		MacTargetedSendSheet(model: model, deviceName: deviceName) {
			if model.state.isCreatingSend {
				model.abandonSend()
			} else {
				model.cancelSend()
			}
		}
		#else
		NavigationStack {
			ScrollView {
				TargetedSendComposer(model: model, deviceName: deviceName)
			}
			#if os(iOS)
			.navigationBarTitleDisplayMode(.inline)
			#endif
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					// Never disabled: a create in flight can take minutes against an
					// unavailable device, and a dead Close left no way out at all.
					// It reads "Cancel" while waiting, because that is what leaving
					// now does — abandoning keeps the sources alive for the core's
					// import and cleans them up once the call lands.
					Button(String(localized: model.state.isCreatingSend
						? L10n.Button.cancel
						: L10n.Button.close)) {
						if model.state.isCreatingSend {
							model.abandonSend()
						} else {
							model.cancelSend()
						}
					}
				}
			}
		}
		.sheetSize(windowClass: windowClass, minWidth: 460, minHeight: 480)
		#endif
	}
}

private extension View {
	/// Sizes a sheet for its host. A phone must never get a `minWidth` — forcing
	/// one wider than the screen pushes the content out of bounds instead of
	/// growing the sheet, which is exactly what a fixed 460pt did.
	@ViewBuilder
	func sheetSize(windowClass: WindowClass, minWidth: CGFloat, minHeight: CGFloat) -> some View {
		if windowClass == .phone {
			self
				.presentationDetents([.medium, .large])
				.presentationDragIndicator(.visible)
		} else {
			frame(minWidth: minWidth, minHeight: minHeight)
		}
	}
}
