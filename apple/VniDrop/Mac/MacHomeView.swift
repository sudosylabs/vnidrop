#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI
import UniformTypeIdentifiers

/// Home: one drop area that also holds Send Files… and Receive…, what is
/// running now, then the saved devices.
struct MacHomeView: View {
	let session: AppSession
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	@ObservedObject var savedDevicesModel: SavedDevicesModel

	@State private var dropCount: Int?
	@State private var dropTask: Task<Void, Never>?
	@State private var deviceRequest: MacDeviceRequest?
	@State private var stopTarget: Transfer?
	@State private var deleteTarget: Transfer?

	private var activeTransfers: [Transfer] {
		sendModel.coreState.transfers
			.filter { transfer in
				switch (transfer.direction, transfer.status) {
				case (.send, .sharing), (.send, .importing), (.receive, .receiving): true
				default: false
				}
			}
			.sorted { $0.updatedAt > $1.updatedAt }
	}

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: MacMetrics.groupSpacing) {
				zone
				if !activeTransfers.isEmpty {
					MacGroup(header: String(localized: L10n.Mac.active)) {
						ForEach(activeTransfers, id: \.localId) { transfer in
							MacActiveTransferRow(transfer: transfer, sendModel: sendModel, receiveModel: receiveModel)
								.contextMenu { transferMenu(transfer) }
						}
					}
					.motionTransition()
				}
				if !savedDevicesModel.state.attentionItems.isEmpty {
					MacGroup(header: String(localized: L10n.Saved.devicesAttentionTitle)) {
						ForEach(savedDevicesModel.state.attentionItems) { item in
							HomeAttentionRow(model: savedDevicesModel, item: item).macRow()
						}
					}
					.motionTransition()
				}
				devices
			}
			.motionChange(value: activeTransfers.map(\.localId))
			.motionChange(value: savedDevicesModel.state.savedDevices.map(\.endpointId))
			.motionChange(value: savedDevicesModel.state.attentionItems.map(\.id))
			.padding(.horizontal, MacMetrics.margin)
			.padding(.top, 14)
			.padding(.bottom, MacMetrics.margin)
		}
		.scrollBounceBehavior(.basedOnSize)
		.onDisappear { dropTask?.cancel() }
		.macDeviceConfirmations(model: savedDevicesModel, request: $deviceRequest)
		.alert(
			Text(stopTarget.map { L10n.Mac.stopSharingTitle(name: $0.displayName) } ?? ""),
			isPresented: Binding(get: { stopTarget != nil }, set: { if !$0 { stopTarget = nil } }),
			presenting: stopTarget
		) { transfer in
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
				.keyboardShortcut(.defaultAction)
			Button(String(localized: L10n.Mac.stopSharing), role: .destructive) {
				sendModel.stopSharing(transferId: transfer.transferId)
			}
		} message: { _ in
			Text(String(localized: L10n.Mac.stopSharingBody))
		}
		.alert(
			Text(String(localized: L10n.Transfer.deleteTitle)),
			isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
			presenting: deleteTarget
		) { transfer in
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
				.keyboardShortcut(.defaultAction)
			Button(String(localized: L10n.Macos.actionDelete), role: .destructive) {
				sendModel.deleteTransfer(id: transfer.transferId)
			}
		} message: { transfer in
			Text(L10n.Transfer.deleteDescription(transferName: transfer.displayName))
		}
	}

	/// What a running transfer allows: a share can stop or go, a receive can stop.
	@ViewBuilder
	private func transferMenu(_ transfer: Transfer) -> some View {
		switch transfer.direction {
		case .send:
			if transfer.status == .sharing, transfer.ticket != nil {
				Button(String(localized: L10n.Macos.showInvitation)) { sendModel.openTransfer(transfer.transferId) }
			} else {
				Button(String(localized: L10n.Macos.showDetails)) { sendModel.openTransfer(transfer.transferId) }
			}
			Divider()
			if transfer.status == .sharing {
				Button(String(localized: L10n.Mac.stopSharingEllipsis)) { stopTarget = transfer }
			}
			Button(String(localized: L10n.Mac.deleteEllipsis), role: .destructive) { deleteTarget = transfer }
		case .receive:
			Button(String(localized: L10n.Macos.showDetails)) { receiveModel.openTransfer(transfer.transferId) }
			if receiveModel.state.activeReceiveTransferId == transfer.transferId {
				Divider()
				Button(String(localized: L10n.Mac.stopReceiving), role: .destructive) {
					receiveModel.cancelActiveReceive()
				}
			}
		}
	}

	@ViewBuilder
	private func deviceMenu(_ device: SavedDeviceModel) -> some View {
		Button(String(localized: L10n.Button.sendFilesEllipsis)) {
			savedDevicesModel.beginSend(to: device.endpointId)
			savedDevicesModel.selectSendFiles()
		}
		Divider()
		Button(String(localized: L10n.Mac.renameEllipsis)) {
			savedDevicesModel.openDevice(device.endpointId)
			savedDevicesModel.openLabelEditor(device.endpointId)
		}
		Button(String(localized: L10n.Mac.forgetEllipsis)) {
			deviceRequest = MacDeviceRequest(peerId: device.endpointId, kind: .forget)
		}
		Button(String(localized: L10n.Mac.blockEllipsis), role: .destructive) {
			deviceRequest = MacDeviceRequest(peerId: device.endpointId, kind: .block)
		}
	}

	private var zone: some View {
		MacDropZone(isTargeted: dropCount != nil) {
			ZStack {
				VStack(spacing: 6) {
					MacZoneHeading(
						symbol: .paperplane,
						title: String(localized: L10n.Mac.homeTitle),
						message: String(localized: L10n.Mac.homeBody)
					)
					HStack(spacing: 12) {
						Button(String(localized: L10n.Button.sendFilesEllipsis)) { session.startSending(.files) }
							.prominentButtonStyle()
							.keyboardShortcut(.defaultAction)
						Button(String(localized: L10n.Mac.receiveEllipsis), action: session.startReceiving)
					}
					.controlSize(.large)
					.padding(.top, 12)
				}
				.opacity(dropCount == nil ? 1 : 0)
				if let dropCount {
					VStack(spacing: 6) {
						MacZoneHeading(symbol: .arrowDownDoc, title: String(localized: L10n.Mac.dropToSend))
						Text(L10n.Mac.itemCount(count: dropCount))
							.font(.caption)
							.foregroundStyle(.secondary)
					}
				}
			}
		}
		.onDrop(of: [.fileURL], delegate: MacFileDrop(count: $dropCount, accept: acceptDrop))
		.animation(.easeOut(duration: 0.15), value: dropCount)
	}

	@ViewBuilder
	private var devices: some View {
		let saved = savedDevicesModel.state.savedDevices
		if saved.isEmpty {
			VStack(alignment: .leading, spacing: 6) {
				Text(String(localized: L10n.Mac.savedDevices))
					.fontWeight(.semibold)
					.padding(.leading, 2)
				MacEmptyBlock(
					symbol: .person2,
					title: String(localized: L10n.Mac.noSavedDevices),
					message: String(localized: L10n.Mac.noSavedDevicesBody)
				)
			}
		} else {
			MacGroup(header: String(localized: L10n.Mac.savedDevices)) {
				ForEach(saved) { device in
					Button { savedDevicesModel.openDevice(device.endpointId) } label: {
						HStack(spacing: 10) {
							MacDeviceSymbol(symbol: device.remoteKind.symbol)
							MacTitleSubtitle(title: device.displayName, subtitle: device.lastSeenText())
							Image(systemSymbol: .chevronRight)
								.font(.system(size: 11, weight: .semibold))
								.foregroundStyle(.tertiary)
						}
						.macRow()
						.contentShape(Rectangle())
					}
					.buttonStyle(.plain)
					.contextMenu { deviceMenu(device) }
					.disabled(savedDevicesModel.state.busyPeerIds.contains(device.endpointId))
				}
			}
		}
	}

	/// Files open the Send step; a single invitation file opens Receive with it.
	private func acceptDrop(_ urls: [URL]) {
		guard !urls.isEmpty else { sendModel.onFilePickFailed(""); return }
		if urls.count == 1, !urls[0].hasDirectoryPath,
			UTType(filenameExtension: urls[0].pathExtension)?.conforms(to: vniDropInvitationType) == true {
			let url = urls[0]
			guard !session.isComposingOrReceiving else { return }
			Task {
				let result = await Task.detached { Result { try readInvitationFile(url) } }.value
				receiveModel.onInvitationResult(.invitationFile, result)
			}
			return
		}
		guard sendModel.canAcceptNewTransferFiles, !receiveModel.state.isAcquisitionOpen else { return }
		guard let kind = PickerSupport.selectionKind(urls) else {
			PickerSupport.showInvalidSelection()
			return
		}
		dropTask?.cancel()
		dropTask = PickerSupport.loadShareSelection(urls, isDirectory: kind == .folder) { files in
			guard sendModel.canAcceptNewTransferFiles else { return false }
			guard !files.isEmpty else { sendModel.onFilePickFailed(""); return false }
			sendModel.onFilesPicked(files)
			return true
		}
	}
}

/// Counts the hovering files for “Drop to Send” and hands over their URLs.
struct MacFileDrop: DropDelegate {
	@Binding var count: Int?
	let accept: ([URL]) -> Void

	func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.fileURL]) }
	func dropEntered(info: DropInfo) { count = info.itemProviders(for: [.fileURL]).count }
	func dropExited(info: DropInfo) { count = nil }

	func performDrop(info: DropInfo) -> Bool {
		count = nil
		let providers = info.itemProviders(for: [.fileURL])
		guard !providers.isEmpty else { return false }
		let group = DispatchGroup()
		let collected = DroppedURLs()
		for provider in providers {
			group.enter()
			_ = provider.loadObject(ofClass: URL.self) { url, _ in
				if let url { collected.append(url) }
				group.leave()
			}
		}
		let expected = providers.count
		group.notify(queue: .main) {
			let urls = collected.urls
			accept(urls.count == expected ? urls : [])
		}
		return true
	}
}

/// URLs arriving from the drop’s loading callbacks, on any queue.
private final class DroppedURLs: @unchecked Sendable {
	private let lock = NSLock()
	private var values: [URL] = []

	func append(_ url: URL) { lock.withLock { values.append(url) } }
	var urls: [URL] { lock.withLock { values } }
}

/// A running share or receive on Home; clicking it opens its step.
private struct MacActiveTransferRow: View {
	let transfer: Transfer
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel

	var body: some View {
		Button(action: open) {
			HStack(spacing: 10) {
				MacTransferIcon(thumbnail: sendModel.state.transferThumbnails[transfer.transferId],
					fileName: transfer.transferName, isMultiple: transfer.fileCount > 1, size: 24)
				MacTitleSubtitle(title: transfer.displayName, subtitle: subtitle)
				Image(systemSymbol: .chevronRight)
					.font(.system(size: 11, weight: .semibold))
					.foregroundStyle(.tertiary)
			}
			.macRow()
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}

	private var subtitle: String {
		if transfer.direction == .receive {
			if isAwaitingSenderApproval(events: receiveModel.coreState.events, transferId: transfer.transferId) {
				return String(localized: L10n.Status.awaitingApproval)
			}
			return String(localized: L10n.Status.receiving)
		}
		let receivers = sendModel.receiversByTransfer[transfer.transferId] ?? []
		return invitationStatusLine(receivers: receivers, transfer: transfer)
	}

	private func open() {
		if transfer.direction == .receive {
			receiveModel.openTransfer(transfer.transferId)
		} else {
			sendModel.openTransfer(transfer.transferId)
		}
	}
}

/// A file's thumbnail, else the Finder icon for its type; a stack for several.
struct MacTransferIcon: View {
	var thumbnail: Data?
	var fileName: String?
	var isMultiple = false
	var isFolder = false
	var size: CGFloat = 20

	var body: some View {
		Group {
			if let thumbnail, let image = NSImage(data: thumbnail) {
				Image(nsImage: image)
					.resizable()
					.scaledToFill()
					.frame(width: size, height: size)
					.clipShape(RoundedRectangle(cornerRadius: max(3, size / 8), style: .continuous))
			} else {
				Image(nsImage: icon)
					.resizable()
					.scaledToFit()
					.frame(width: size, height: size)
			}
		}
		.accessibilityHidden(true)
	}

	private var icon: NSImage {
		if isFolder { return NSWorkspace.shared.icon(for: .folder) }
		if isMultiple { return NSWorkspace.shared.icon(for: .folder) }
		let ext = (fileName as NSString?)?.pathExtension ?? ""
		return NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data)
	}
}
#endif
