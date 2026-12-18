import SwiftUI
import SFSafeSymbols
#if os(iOS)
import PhotosUI
#endif

#if os(iOS)
/// The phone's send-to-device sheet, laid out like the New transfer composer:
/// the files, the name, and the confirm action in the toolbar. The two domains
/// stay distinct after creation, but choosing what to send works the same way.
struct TargetedSendComposer: View {
	@ObservedObject var model: SavedDevicesModel
	let deviceName: String
	let onClose: () -> Void

	@State private var showsPhotos = false
	@State private var photoItems: [PhotosPickerItem] = []

	private var state: SavedDevicesState { model.state }

	var body: some View {
		Form {
			Section {
				ForEach(state.sendFiles) { file in
					SelectedFileRow(
						file: file,
						canRemove: state.sendFiles.count > 1 && !state.isCreatingSend,
						onRemove: { model.removeSendFile(file.value) }
					)
				}
				Menu {
					PhoneSendSourceItems(
						onPhotos: { showsPhotos = true },
						onFiles: model.selectSendFiles,
						onFolder: model.selectSendFolder
					)
				} label: {
					// The whole row answers a tap, not only the label's text.
					Label(String(localized: L10n.Button.addFiles), systemSymbol: .plus)
						.frame(maxWidth: .infinity, alignment: .leading)
						.contentShape(Rectangle())
				}
			} header: {
				if !state.sendFiles.isEmpty { Text(selectionSummary) }
			}
			if !state.sendFiles.isEmpty {
				Section {
					TextField(
						String(localized: L10n.Field.name),
						text: Binding(get: { state.sendTransferName }, set: { model.setSendTransferName($0) })
					)
				} header: {
					Text(String(localized: L10n.Field.name))
				} footer: {
					if state.isCreatingSend {
						// Reaching an unavailable device can take minutes, so the wait says so.
						Label {
							Text(String(localized: L10n.Saved.devicesSendWaiting))
						} icon: {
							ProgressView().controlSize(.small)
						}
					} else {
						Text(String(localized: L10n.Saved.devicesApprovalNote))
					}
				}
			}
		}
		.formStyle(.grouped)
		.headerProminence(.increased)
		.disabled(state.isCreatingSend)
		// While preparing, a stray swipe must not abandon the send; Cancel does that on purpose.
		.interactiveDismissDisabled(state.isCreatingSend)
		.navigationTitle(Text(String(localized: L10n.Saved.devicesSendAction)))
		.navigationSubtitle(L10n.Saved.devicesTransferDirectionOutgoing(device: deviceName))
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .cancellationAction) {
				// Never disabled: a create in flight can take minutes against an
				// unavailable device, and leaving then abandons the send.
				Button(role: .cancel, action: onClose) {
					Label(String(localized: state.isCreatingSend ? L10n.Button.cancel : L10n.Button.close),
						  systemSymbol: .xmark)
				}
			}
			ToolbarItem(placement: .confirmationAction) {
				Button(role: .confirm, action: model.createTargetedTransfer) {
					if state.isCreatingSend {
						ProgressView()
					} else {
						Label(String(localized: L10n.Saved.devicesSendAction), systemSymbol: .arrowUp)
					}
				}
				.disabled(!state.canCreateTargetedTransfer)
			}
		}
		.savedDeviceSendPickers(model: model)
		.photosPicker(isPresented: $showsPhotos, selection: $photoItems, matching: .any(of: [.images, .videos]))
		.onChange(of: photoItems) { _, items in
			guard !items.isEmpty else { return }
			photoItems = []
			let peerId = state.sendTargetPeerId
			Task {
				let pick = await PhonePhotoLoader.load(items)
				guard model.state.sendTargetPeerId == peerId else { return }
				model.addSendFiles(pick.files)
				if pick.files.isEmpty {
					model.onSendFilePickFailed("")
				} else {
					model.onPicksSkipped(pick.skipped)
				}
			}
		}
	}

	private var selectionSummary: String {
		let count = L10n.Transfer.fileCount(count: state.sendFiles.count)
		let sizes = state.sendFiles.compactMap(\.sizeBytes)
		guard !sizes.isEmpty else { return count }
		return L10n.Format.separatedPair(first: count, second: formatBytes(sizes.reduce(0, +)))
	}
}
#endif

private struct TargetedSourceCard: View {
	let file: PickedShareFile
	let canRemove: Bool
	let onRemove: () -> Void

	var body: some View {
		HStack(spacing: 12) {
			Image(systemSymbol: file.isDirectory ? .folder : .doc)
				.foregroundStyle(.secondary)
				.frame(width: 44, height: 44)
				.background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
			VStack(alignment: .leading, spacing: 3) {
				Text(file.displayName).lineLimit(1)
				Text(subtitle).font(.caption).foregroundStyle(.secondary)
			}
			Spacer()
			if canRemove {
				Button(role: .destructive, action: onRemove) {
					Image(systemSymbol: .trash)
				}
				.buttonStyle(.borderless)
				.tint(.red)
			}
		}
		.padding(14)
		.frame(maxWidth: .infinity)
		.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
	}

	private var subtitle: String {
		if file.isDirectory { return String(localized: L10n.Send.folderLabel) }
		if let size = file.sizeBytes { return formatBytes(size) }
		return String(localized: L10n.Send.fileSizeUnknown)
	}
}

/// File/folder picker for targeted send. Attached to the composer so it presents
/// from the composer's own sheet rather than the already-presenting root — the
/// same constraint `SendPickers` documents.
private struct SavedDeviceSendPickers: ViewModifier {
	@ObservedObject var model: SavedDevicesModel
	@State private var selectionTask: Task<Void, Never>?

	func body(content: Content) -> some View {
		#if os(macOS)
		let peer = model.state.sendTargetPeerId
		content.modifier(ShareSourcePicker(
			addingFiles: !model.state.sendFiles.isEmpty,
			request: Binding(
				get: { model.pendingFolderPick ? .folder : (model.pendingFilePick ? .files : nil) },
				set: { model.pendingFolderPick = $0 == .folder; model.pendingFilePick = $0 == .files }
			),
			accept: { files in
				guard let peer, model.state.sendTargetPeerId == peer, !model.state.isCreatingSend else { return false }
				model.addSendFiles(files)
				return true
			},
			onFailure: model.onSendFilePickFailed
		))
		#else
		// One .fileImporter switched between files and folders: stacking two on a
		// single view silently breaks, with the second shadowing the first.
		content.fileImporter(
			isPresented: Binding(
				get: { model.pendingFilePick || model.pendingFolderPick },
				set: { presented in
					if !presented {
						model.pendingFilePick = false
						model.pendingFolderPick = false
					}
				}
			),
			allowedContentTypes: model.pendingFolderPick ? [.folder] : [.item],
			allowsMultipleSelection: !model.pendingFolderPick
		) { result in
			let isDirectory = model.pendingFolderPick
			model.pendingFilePick = false
			model.pendingFolderPick = false
			switch result {
			case .success(let urls):
				selectionTask?.cancel()
				let peerId = model.state.sendTargetPeerId
				selectionTask = PickerSupport.loadShareSelection(urls, isDirectory: isDirectory) { files in
					guard let peerId, model.state.sendTargetPeerId == peerId, !model.state.isCreatingSend else {
						return false
					}
					if files.isEmpty {
						model.onSendFilePickFailed("")
					} else {
						model.addSendFiles(files)
					}
					return true
				}
			case .failure(let error):
				if !error.isUserCancellation { model.onSendFilePickFailed(error.technicalDetail) }
			}
		}
		.onDisappear { selectionTask?.cancel() }
		#endif
	}
}

extension View {
	func savedDeviceSendPickers(model: SavedDevicesModel) -> some View {
		modifier(SavedDeviceSendPickers(model: model))
	}
}

#if os(macOS)
/// The Mac send-to-device sheet, on the shared sheet layout: it asks for files
/// or a folder first, then shows them with the name before Send.
struct MacTargetedSendSheet: View {
	@ObservedObject var model: SavedDevicesModel
	let deviceName: String
	let onClose: () -> Void

	private var state: SavedDevicesState { model.state }
	private var recipientLine: String { L10n.Saved.devicesTransferDirectionOutgoing(device: deviceName) }

	var body: some View {
		Group {
			if state.sendFiles.isEmpty {
				MacSheet(title: String(localized: L10n.Send.chooseFileTitle), message: recipientLine) {
					MacSheetSymbol(symbol: .docOnDoc)
				} content: {
					EmptyView()
				} actions: {
					cancelButton
					Button(String(localized: L10n.Button.chooseFolder), action: model.selectSendFolder)
					Button(String(localized: L10n.Button.chooseFiles), action: model.selectSendFiles)
						.prominentButtonStyle()
						.keyboardShortcut(.defaultAction)
				}
			} else {
				MacSheet(title: String(localized: L10n.Send.reviewTitle), message: recipientLine, width: 460) {
					EmptyView()
				} content: {
					review.padding(.horizontal, 20)
				} actions: {
					cancelButton
					Button(String(localized: L10n.Saved.devicesSendAction), action: model.createTargetedTransfer)
						.prominentButtonStyle()
						.keyboardShortcut(.defaultAction)
						.disabled(!state.canCreateTargetedTransfer || state.isCreatingSend)
				}
			}
		}
		.savedDeviceSendPickers(model: model)
	}

	/// Never disabled: reaching an unavailable device can take minutes, and
	/// leaving then abandons the send.
	private var cancelButton: some View {
		Button(String(localized: L10n.Button.cancel), action: onClose)
			.keyboardShortcut(.cancelAction)
	}

	private var review: some View {
		VStack(alignment: .leading, spacing: 12) {
			ForEach(state.sendFiles) { file in
				TargetedSourceCard(
					file: file,
					canRemove: state.sendFiles.count > 1 && !state.isCreatingSend,
					onRemove: { model.removeSendFile(file.value) }
				)
			}
			HStack(spacing: 8) {
				Button(String(localized: L10n.Button.changeFiles), action: model.selectSendFiles)
				Button(String(localized: L10n.Button.chooseFolder), action: model.selectSendFolder)
				Button(String(localized: L10n.Button.clear), action: model.clearSendFiles)
			}
			.controlSize(.small)
			.disabled(state.isCreatingSend)
			Field(
				label: String(localized: L10n.Field.transferName),
				value: Binding(get: { state.sendTransferName }, set: { model.setSendTransferName($0) }),
				enabled: !state.isCreatingSend
			)
			if state.isCreatingSend {
				HStack(spacing: 8) {
					ProgressView().controlSize(.small)
					Text(String(localized: L10n.Saved.devicesSendWaiting))
				}
				.font(.callout)
				.foregroundStyle(.secondary)
			} else {
				Label(String(localized: L10n.Send.accessApprovalDescription), systemSymbol: .checkmarkShield)
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		}
	}
}
#endif
