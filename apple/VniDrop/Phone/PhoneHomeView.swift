#if os(iOS)
import PhotosUI
import SFSafeSymbols
import SwiftUI

/// Home: the two main actions, what is running, and the saved devices.
struct PhoneHomeView: View {
	@Environment(\.vniColors) private var colors
	let onSend: @MainActor (ShareSourceKind) -> Void
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	@ObservedObject var savedDevicesModel: SavedDevicesModel
	let onReceive: () -> Void
	let onSettings: () -> Void

	@State private var showsPhotos = false
	@State private var photoItems: [PhotosPickerItem] = []
	@State private var stopTarget: Transfer?
	@Environment(\.dynamicTypeSize) private var dynamicTypeSize

	private static let homeDeviceLimit = 3

	private var active: [Transfer] {
		sendModel.coreState.transfers
			.filter {
				($0.direction == .send && ($0.status == .sharing || $0.status == .importing))
					|| ($0.direction == .receive && $0.status == .receiving)
			}
			.sorted { $0.updatedAt > $1.updatedAt }
	}

	private var devices: [SavedDeviceModel] { savedDevicesModel.state.savedDevices }

	var body: some View {
		List {
			Section { hero }
				.listRowBackground(Color.clear)
				.listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
			if !active.isEmpty {
				Section(String(localized: L10n.Mac.active)) {
					ForEach(active) { transfer in
						PhoneActiveRow(transfer: transfer, sendModel: sendModel, receiveModel: receiveModel)
							.swipeActions {
								if transfer.direction == .send {
									Button(String(localized: L10n.Mac.stopSharing), role: .destructive) { stopTarget = transfer }
								}
							}
							.contextMenu {
								if transfer.direction == .send {
									Button(role: .destructive) {
										stopTarget = transfer
									} label: {
										Label(String(localized: L10n.Mac.stopSharingEllipsis), systemSymbol: .stopCircle)
									}
								}
							}
					}
				}
			}
			if !savedDevicesModel.state.attentionItems.isEmpty {
				Section(String(localized: L10n.Saved.devicesAttentionTitle)) {
					ForEach(savedDevicesModel.state.attentionItems) { item in
						HomeAttentionRow(model: savedDevicesModel, item: item)
					}
				}
			}
			if devices.isEmpty {
				Section {
					ContentUnavailableView {
						Label(String(localized: L10n.Mac.noSavedDevices), systemSymbol: .person2)
					} description: {
						Text(String(localized: L10n.Mac.noSavedDevicesBody))
					}
				}
				.listRowBackground(Color.clear)
			} else {
				Section(String(localized: L10n.Mac.savedDevices)) {
					ForEach(devices.prefix(Self.homeDeviceLimit)) { device in
						PhoneDeviceRow(device: device)
					}
					if devices.count > Self.homeDeviceLimit {
						NavigationLink(value: PhoneRoute.allDevices) {
							Text(String(localized: L10n.Ios.seeAll)).foregroundStyle(colors.accent)
						}
					}
				}
			}
		}
		.listStyle(.insetGrouped)
		.headerProminence(.increased)
		.motionChange(value: active.map(\.localId))
		.motionChange(value: devices.map(\.endpointId))
		.motionChange(value: savedDevicesModel.state.attentionItems.map(\.id))
		.toolbar {
			ToolbarItem(placement: .topBarLeading) {
				NavigationLink(value: PhoneRoute.history) {
					Label(String(localized: L10n.Receive.historyTitle), systemSymbol: .clock)
				}
			}
			ToolbarItem(placement: .topBarTrailing) {
				Button(action: onSettings) {
					Label(String(localized: L10n.Nav.settings), systemSymbol: .gearshape)
				}
			}
		}
		.photosPicker(isPresented: $showsPhotos, selection: $photoItems, matching: .any(of: [.images, .videos]))
		.onChange(of: photoItems) { _, items in
			guard !items.isEmpty else { return }
			photoItems = []
			Task {
				let pick = await PhonePhotoLoader.load(items)
				guard sendModel.canAcceptNewTransferFiles else {
					await IosFileSystemService().discardPickedFiles(pick.files)
					return
				}
				if pick.files.isEmpty {
					sendModel.onFilePickFailed("")
				} else {
					sendModel.onFilesPicked(pick.files)
					sendModel.onPicksSkipped(pick.skipped)
				}
			}
		}
		.alert(
			Text(stopTarget.map { L10n.Mac.stopSharingTitle(name: $0.displayName) } ?? ""),
			isPresented: Binding(get: { stopTarget != nil }, set: { if !$0 { stopTarget = nil } }),
			presenting: stopTarget
		) { transfer in
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
			Button(String(localized: L10n.Mac.stopSharing), role: .destructive) {
				sendModel.stopSharing(transferId: transfer.transferId)
			}
		} message: { _ in
			Text(String(localized: L10n.Mac.stopSharingBody))
		}
	}

	private var hero: some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(String(localized: L10n.Mac.homeTitle))
				.font(.largeTitle.bold())
			Text(String(localized: L10n.Ios.homeBody))
				.font(.subheadline)
				.foregroundStyle(.secondary)
			// Side by side the labels truncate at accessibility sizes, so they stack there.
			(dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))) {
				Menu {
					Button { showsPhotos = true } label: { Label(String(localized: L10n.Ios.photos), systemSymbol: .photo) }
					Button { onSend(.files) } label: { Label(String(localized: L10n.Ios.files), systemSymbol: .doc) }
					Button { onSend(.folder) } label: { Label(String(localized: L10n.Send.folderLabel), systemSymbol: .folder) }
				} label: {
					Label(String(localized: L10n.Send.title), systemSymbol: .arrowUp)
						.frame(maxWidth: .infinity)
				}
				.prominentButtonStyle()
				Button(action: onReceive) {
					Label(String(localized: L10n.Button.receive), systemSymbol: .qrcodeViewfinder)
						.frame(maxWidth: .infinity)
				}
				.buttonStyle(.bordered)
				.tint(colors.accent)
			}
			.buttonBorderShape(.capsule)
			.controlSize(.extraLarge)
			.fontWeight(.semibold)
			.padding(.top, 18)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

/// A running send or receive: what it is, what is happening, and a bar.
private struct PhoneActiveRow: View {
	let transfer: Transfer
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel

	private var progress: TransferProgress? {
		transfer.direction == .send
			? sendModel.listProgress(for: transfer)
			: progressForTransfer(events: receiveModel.coreState.events, transferId: transfer.transferId)
	}

	var body: some View {
		Button(action: open) {
			HStack(spacing: 12) {
				PhoneTransferThumb(
					thumbnail: sendModel.state.transferThumbnails[transfer.transferId],
					name: transfer.transferName, fileCount: transfer.fileCount
				)
				PhoneRowText(title: transfer.displayName, subtitle: subtitle)
				if let fraction = progress?.progress {
					PhoneBar(fraction: fraction).frame(width: 90)
				}
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}

	private var subtitle: String {
		let percent = progress?.progress.map { $0.formatted(.percent.precision(.fractionLength(0))) }
		let line: String
		if transfer.direction == .receive {
			if isAwaitingSenderApproval(events: receiveModel.coreState.events, transferId: transfer.transferId) {
				return String(localized: L10n.Status.awaitingApproval)
			}
			let sender = TransferPresenter.senderName(transfer, model: receiveModel, savedDevices: [])
			line = sender.map { L10n.Live.activityReceivingFrom(device: $0) } ?? String(localized: L10n.Status.receiving)
		} else {
			let downloading = sendModel.downloadingReceivers(of: transfer)
			switch downloading.count {
			case 0: return invitationStatusLine(receivers: sendModel.receiversByTransfer[transfer.transferId] ?? [], transfer: transfer)
			case 1: line = L10n.Ios.sendingTo(device: downloading[0].receiver.displayName)
			default: line = L10n.Progress.sendingToCount(count: downloading.count)
			}
		}
		guard let percent else { return line }
		return L10n.Format.separatedPair(first: line, second: percent)
	}

	private func open() {
		if transfer.direction == .receive {
			receiveModel.openTransfer(transfer.transferId)
		} else {
			sendModel.openTransfer(transfer.transferId)
		}
	}
}

/// A saved device that opens its page.
struct PhoneDeviceRow: View {
	@Environment(\.phoneZoomNamespace) private var zoom
	let device: SavedDeviceModel

	var body: some View {
		NavigationLink(value: PhoneRoute.device(device.endpointId)) {
			HStack(spacing: 12) {
				PhoneDeviceGlyph(symbol: device.remoteKind.symbol)
				PhoneRowText(title: device.displayName, subtitle: device.lastSeenText())
			}
		}
		// The zoom starts from the whole card, not the text inside it: a source
		// that left out the row background made the page grow from the wrong
		// frame while the untouched card stayed behind it.
		.listRowBackground(
			Color(uiColor: .secondarySystemGroupedBackground)
				.zoomSource(id: device.endpointId, in: zoom)
		)
	}
}

/// Every saved device, from See All.
struct PhoneAllDevicesView: View {
	@ObservedObject var model: SavedDevicesModel

	var body: some View {
		List {
			ForEach(model.state.savedDevices) { PhoneDeviceRow(device: $0) }
		}
		.navigationTitle(Text(String(localized: L10n.Mac.savedDevices)))
		.navigationBarTitleDisplayMode(.inline)
	}
}

/// Copies picked photos and videos into the app's temporary folder, as the
/// file picker's copies are, so Rust can read them after the picker closes.
enum PhonePhotoLoader {
	private struct PickedMedia: Transferable {
		let url: URL

		static var transferRepresentation: some TransferRepresentation {
			FileRepresentation(importedContentType: .item) { received in
				let folder = try AppTemporaryDirectory.prepare()
					.appendingPathComponent("share-\(UUID().uuidString)", isDirectory: true)
				try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
				let destination = folder.appendingPathComponent(received.file.lastPathComponent)
				try FileManager.default.copyItem(at: received.file, to: destination)
				return PickedMedia(url: destination)
			}
		}
	}

	/// What a Photos pick produced. Items Photos could not hand over (an iCloud
	/// original that failed to download, say) are counted, never dropped quietly.
	struct Pick {
		var files: [PickedShareFile] = []
		var skipped = 0
	}

	static func load(_ items: [PhotosPickerItem]) async -> Pick {
		var pick = Pick()
		for item in items {
			guard let media = try? await item.loadTransferable(type: PickedMedia.self) else {
				pick.skipped += 1
				continue
			}
			let size = (try? media.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map { UInt64($0) }
			pick.files.append(PickedShareFile(
				value: media.url.path, displayName: media.url.lastPathComponent, sizeBytes: size,
				isTemporaryCopy: true, isDirectory: false
			))
		}
		return pick
	}
}
#endif
