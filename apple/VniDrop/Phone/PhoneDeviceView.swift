#if os(iOS)
import PhotosUI
import SFSafeSymbols
import SwiftUI

/// A saved device: Send Files is the one prominent action. Name and device ID
/// below, then Block and Forget.
struct PhoneDeviceView: View {
	@Environment(\.dismiss) private var dismiss
	@ObservedObject var model: SavedDevicesModel
	let peerId: String

	@State private var confirmation: Confirmation?
	@State private var showsPhotos = false
	@State private var photoItems: [PhotosPickerItem] = []

	private enum Confirmation: Identifiable {
		case forget, block
		var id: Self { self }
	}

	private var device: SavedDeviceModel? { model.state.device(peerId) }
	private var transfers: [SavedDeviceTransferItem] { model.state.transfers(for: peerId) }
	private var busy: Bool { model.state.busyPeerIds.contains(peerId) }

	var body: some View {
		Group {
			if let device {
				list(device)
			} else {
				Color.clear.onAppear { dismiss() }
			}
		}
		.navigationTitle(Text(device?.displayName ?? ""))
		.navigationBarTitleDisplayMode(.inline)
		.motionChange(value: transfers)
		.onAppear { model.openDevice(peerId) }
		.photosPicker(isPresented: $showsPhotos, selection: $photoItems, matching: .any(of: [.images, .videos]))
		.onChange(of: photoItems) { _, items in
			guard !items.isEmpty else { return }
			photoItems = []
			Task {
				let pick = await PhonePhotoLoader.load(items)
				guard !pick.files.isEmpty else { return model.onSendFilePickFailed("") }
				model.beginSend(to: peerId)
				model.addSendFiles(pick.files)
				model.onPicksSkipped(pick.skipped)
			}
		}
		.sheet(isPresented: Binding(
			get: { model.state.sendTargetPeerId == peerId },
			set: { if !$0 { model.closeSend() } }
		)) {
			NavigationStack {
				TargetedSendComposer(model: model, deviceName: device?.displayName ?? "", onClose: model.closeSend)
			}
			.messageHost()
		}
		.alert(
			Text(String(localized: L10n.Saved.devicesLabelTitle)),
			isPresented: Binding(
				get: { model.state.labelingPeerId == peerId },
				set: { if !$0 { model.dismissLabelEditor() } }
			)
		) {
			TextField(String(localized: L10n.Saved.devicesLabelPlaceholder), text: Binding(
				get: { model.state.labelDraft }, set: { model.setLabelDraft($0) }
			))
			Button(String(localized: L10n.Saved.devicesLabelSave), action: model.saveLabel)
				.disabled(!model.state.canSaveLabel)
			Button(String(localized: L10n.Button.cancel), role: .cancel, action: model.dismissLabelEditor)
		}
	}

	private var confirmationTitle: String {
		switch confirmation {
		case .forget: String(localized: L10n.Saved.devicesForgetConfirmTitle)
		case .block: String(localized: L10n.Saved.devicesBlockConfirmTitle)
		case nil: ""
		}
	}

	private func list(_ device: SavedDeviceModel) -> some View {
		List {
			Section {
				VStack(spacing: 4) {
					Image(systemSymbol: device.remoteKind.symbol)
						.font(.system(size: 38, weight: .light))
						.frame(width: 80, height: 80)
						.background(Color(.secondarySystemGroupedBackground), in: Circle())
						.padding(.bottom, 10)
					Text(device.displayName).font(.title2.bold()).multilineTextAlignment(.center)
					if let meta = deviceMetaLine(device) {
						Text(meta).font(.subheadline).foregroundStyle(.secondary)
					}
					// Choosing what to send comes first, as on Home; the sheet then
					// shows the selection with Send.
					Menu {
						PhoneSendSourceItems(
							onPhotos: { showsPhotos = true },
							onFiles: { model.beginSend(to: peerId); model.selectSendFiles() },
							onFolder: { model.beginSend(to: peerId); model.selectSendFolder() }
						)
					} label: {
						Label(String(localized: L10n.Ios.sendFiles), systemSymbol: .arrowUp).frame(maxWidth: 260)
					}
					.prominentButtonStyle()
					.buttonBorderShape(.capsule)
					.controlSize(.extraLarge)
					.fontWeight(.semibold)
					.disabled(busy)
					.padding(.top, 18)
				}
				.frame(maxWidth: .infinity)
			}
			.listRowBackground(Color.clear)
			Section {
				Button { model.openLabelEditor(peerId) } label: {
					LabeledContent(String(localized: L10n.Field.name)) {
						HStack(spacing: 6) {
							Text(device.displayName).lineLimit(1)
							Image(systemSymbol: .chevronRight).font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
						}
					}
					.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.disabled(busy)
				PhoneDeviceIdRow(id: device.endpointId)
			} footer: {
				Text(String(localized: L10n.Ios.deviceFooter))
			}
			if !transfers.isEmpty {
				Section(String(localized: L10n.Saved.devicesTransfersTitle)) {
					ForEach(transfers) { PhoneDirectTransferRow(model: model, transfer: $0) }
				}
			}
			Section {
				destructive(L10n.Ios.blockDevice) { confirmation = .block }
				destructive(L10n.Ios.forgetDevice) { confirmation = .forget }
			}
			.disabled(busy)
			// On the buttons' section, so the confirmation points at them and
			// not at the top of the page.
			.confirmationDialog(
				Text(confirmationTitle),
				isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
				titleVisibility: .visible,
				presenting: confirmation
			) { kind in
				switch kind {
				case .forget:
					Button(String(localized: L10n.Ios.forgetDevice), role: .destructive) { model.forget(peerId) }
				case .block:
					Button(String(localized: L10n.Ios.blockDevice), role: .destructive) { model.block(peerId) }
				}
			} message: { kind in
				let name = device.displayName
				Text(kind == .forget ? L10n.Saved.devicesForgetConfirmBody(device: name) : L10n.Saved.devicesBlockConfirmBody(device: name))
			}
		}
		.listStyle(.insetGrouped)
		.headerProminence(.increased)
	}

	private func destructive(_ title: String.LocalizationValue, action: @escaping () -> Void) -> some View {
		Button(role: .destructive, action: action) {
			Text(String(localized: title)).frame(maxWidth: .infinity)
		}
		// The separator otherwise starts where the centered text does.
		.alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
	}
}

/// Photos, Files and Folder, the same three sources as Send on Home.
struct PhoneSendSourceItems: View {
	let onPhotos: () -> Void
	let onFiles: () -> Void
	let onFolder: () -> Void

	var body: some View {
		Button(action: onPhotos) { Label(String(localized: L10n.Ios.photos), systemSymbol: .photo) }
		Button(action: onFiles) { Label(String(localized: L10n.Ios.files), systemSymbol: .doc) }
		Button(action: onFolder) { Label(String(localized: L10n.Send.folderLabel), systemSymbol: .folder) }
	}
}

/// A direct transfer with this device and the one action it allows now.
struct PhoneDirectTransferRow: View {
	@Environment(\.dynamicTypeSize) private var typeSize
	@ObservedObject var model: SavedDevicesModel
	let transfer: SavedDeviceTransferItem

	/// Shows that something is running for this transfer; which buttons work is `canUse`.
	private var inProgress: Bool {
		model.state.busyTransferIds.contains(transfer.id) || model.state.pullingTransferIds.contains(transfer.id)
	}

	/// At accessibility sizes a bar and a Cancel button beside the name leave it a
	/// column a few letters wide, breaking words, so they move to their own line under it.
	static func stacksControls(for size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }

	var body: some View {
		if Self.stacksControls(for: typeSize) {
			HStack(alignment: .firstTextBaseline, spacing: 12) {
				PhoneDirectionGlyph(isOutgoing: transfer.direction == .outgoing)
				VStack(alignment: .leading, spacing: 8) {
					PhoneRowText(title: transfer.transferName, subtitle: model.statusLine(for: transfer))
					HStack(spacing: 12) { controls(barWidth: nil) }
				}
			}
			.swipeActions { swipeDelete }
		} else {
			HStack(spacing: 12) {
				PhoneDirectionGlyph(isOutgoing: transfer.direction == .outgoing)
				PhoneRowText(title: transfer.transferName, subtitle: model.statusLine(for: transfer))
				controls(barWidth: 70)
			}
			.swipeActions { swipeDelete }
		}
	}

	@ViewBuilder private var swipeDelete: some View {
		if model.state.canUse(.delete, on: transfer) {
			Button(String(localized: L10n.Macos.actionDelete), role: .destructive) {
				model.deleteTargetedTransfer(transfer.id)
			}
		}
	}

	/// The bar fills the stacked line, so `nil` means as wide as there is room.
	@ViewBuilder private func controls(barWidth: CGFloat?) -> some View {
		// Shown while connecting or transferring, and kept on an interrupted transfer.
		if let fraction = transfer.progressFraction {
			PhoneBar(fraction: fraction).frame(width: barWidth).frame(maxWidth: barWidth == nil ? .infinity : nil)
		}
		ForEach(transfer.availableActions.filter { $0 != .delete }, id: \.self) { action in
			switch action {
			case .receive:
				Button(String(localized: L10n.Button.receive)) { model.receiveTargetedTransfer(transfer.id) }
					.disabled(!model.state.canUse(.receive, on: transfer))
			case .resume:
				Button(String(localized: L10n.Saved.devicesTransferResume)) { model.resumeTargetedTransfer(transfer.id) }
					.disabled(!model.state.canUse(.resume, on: transfer))
			case .cancel:
				Button(String(localized: L10n.Button.cancel)) { model.cancelTargetedTransfer(transfer.id) }
					.disabled(!model.state.canUse(.cancel, on: transfer))
			case .delete:
				EmptyView()
			}
		}
		.buttonStyle(.bordered)
		.buttonBorderShape(.capsule)
		.controlSize(.small)
		// The bar gives way to the buttons, never the other way round.
		.fixedSize()
		if transfer.availableActions.contains(.delete) {
			Button(role: .destructive) {
				model.deleteTargetedTransfer(transfer.id)
			} label: {
				Image(systemSymbol: .trash)
			}
			.buttonStyle(.borderless)
			.tint(.red)
			.accessibilityLabel(String(localized: L10n.Macos.actionDelete))
			.disabled(!model.state.canUse(.delete, on: transfer))
		}
		if inProgress, transfer.progressFraction == nil {
			ProgressView().controlSize(.small)
		}
	}
}
#endif
