import SwiftUI
import SFSafeSymbols

/// Review sheet for a new transfer, shown once files are picked: the files, the
/// name and sender, and who can receive it.
struct TransferComposer: View {
	@ObservedObject var model: SendModel
	@Environment(\.vniColors) private var colors

	private var state: SendState { model.state }

	var body: some View {
		#if os(iOS)
		NavigationStack {
			form
				.navigationTitle(Text(String(localized: L10n.Send.reviewTitle)))
				.navigationBarTitleDisplayMode(.inline)
				.toolbar {
					ToolbarItem(placement: .cancellationAction) {
						Button(String(localized: L10n.Button.cancel), action: model.dismissComposer)
							.disabled(state.isSharing)
					}
					ToolbarItem(placement: .confirmationAction) {
						Button(shareTitle, action: model.createShare)
							.disabled(!canShare)
					}
				}
		}
		.sendPickers(model: model)
		#else
		VStack(alignment: .leading, spacing: 0) {
			Text(String(localized: L10n.Send.reviewTitle))
				.font(VniType.titleLarge)
				.padding([.horizontal, .top], 20)
			form
			Divider()
			HStack(spacing: 8) {
				changeFilesMenu.fixedSize()
				Spacer()
				Button(String(localized: L10n.Button.cancel), action: model.dismissComposer)
					.keyboardShortcut(.cancelAction)
					.disabled(state.isSharing)
				Button(shareTitle, action: model.createShare)
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
					.disabled(!canShare)
			}
			.padding(16)
		}
		.frame(width: 520)
		.frame(minHeight: 500)
		.sendPickers(model: model)
		#endif
	}

	private var form: some View {
		Form {
			Section {
				ForEach(state.selectedFiles) { file in
					SelectedFileRow(
						file: file,
						canRemove: state.selectedFiles.count > 1 && !state.isSharing,
						onRemove: { model.removeSelectedFile(file.value) }
					)
				}
				#if os(iOS)
				changeFilesMenu
				#endif
			} header: {
				Text(selectionSummary)
			}
			Section {
				nameField(L10n.Field.name, text: Binding(get: { state.transferName }, set: { model.setTransferName($0) }))
				nameField(L10n.Field.sender, text: Binding(get: { state.senderName }, set: { model.setSenderName($0) }))
			}
			Section {
				Picker(selection: Binding(get: { state.accessPolicy }, set: { model.setAccessPolicy($0) })) {
					policyLabel(L10n.Send.accessApproval, L10n.Send.accessApprovalDescription)
						.tag(ShareAccessPolicy.requireApproval)
					policyLabel(L10n.Send.accessAnyone, L10n.Send.accessAnyoneDescription)
						.tag(ShareAccessPolicy.anyoneWithTransfer)
				} label: {
					Text(String(localized: L10n.Send.accessTitle))
				}
				#if os(iOS)
				.pickerStyle(.inline)
				#else
				.pickerStyle(.radioGroup)
				#endif
				.labelsHidden()
				if state.accessPolicy == .anyoneWithTransfer {
					Label(String(localized: L10n.Send.accessAnyoneWarning), systemSymbol: .exclamationmarkTriangleFill)
						.font(VniType.rowDetail)
						.foregroundStyle(colors.warning)
				}
			} header: {
				Text(String(localized: L10n.Send.accessTitle))
			}
		}
		.formStyle(.grouped)
		.disabled(state.isSharing)
	}

	private var changeFilesMenu: some View {
		Menu {
			Button(String(localized: L10n.Button.chooseFiles), action: model.selectFile)
			Button(String(localized: L10n.Button.chooseFolder), action: model.selectFolder)
		} label: {
			Label(String(localized: L10n.Button.changeFiles), systemSymbol: .arrowTriangle2Circlepath)
		}
		.disabled(state.isSharing)
	}

	@ViewBuilder
	private func nameField(_ label: String.LocalizationValue, text: Binding<String>) -> some View {
		#if os(iOS)
		LabeledContent {
			TextField(String(localized: label), text: text)
				.multilineTextAlignment(.trailing)
		} label: {
			Text(String(localized: label))
		}
		#else
		TextField(String(localized: label), text: text)
		#endif
	}

	private func policyLabel(_ title: String.LocalizationValue, _ detail: String.LocalizationValue) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(String(localized: title))
			Text(String(localized: detail))
				.font(VniType.rowDetail)
				.foregroundStyle(.secondary)
		}
	}

	private var shareTitle: String {
		String(localized: state.isSharing ? L10n.Button.sharingFile : L10n.Button.shareFile)
	}

	private var canShare: Bool { state.canCreateShare(coreInitialized: model.coreState.isInitialized) }

	private var selectionSummary: String {
		let count = L10n.Transfer.fileCount(count: state.selectedFiles.count)
		let sizes = state.selectedFiles.compactMap(\.sizeBytes)
		guard !sizes.isEmpty else { return count }
		return L10n.Format.separatedPair(first: count, second: formatBytes(sizes.reduce(0, +)))
	}
}

private struct SelectedFileRow: View {
	let file: PickedShareFile
	let canRemove: Bool
	let onRemove: () -> Void

	var body: some View {
		HStack(spacing: 12) {
			Group {
				if file.isDirectory {
					StatusTile(symbol: .folder, tone: .brand)
				} else if file.thumbnailData != nil {
					FileArtwork(thumbnail: file.thumbnailData)
				} else {
					StatusTile(symbol: .doc, tone: .neutral)
				}
			}
			.frame(width: StatusTile.defaultSize, height: StatusTile.defaultSize)
			VStack(alignment: .leading, spacing: 2) {
				Text(file.displayName)
					.font(VniType.rowTitle)
					.lineLimit(1)
					.truncationMode(.middle)
				Text(subtitle)
					.font(VniType.rowDetail)
					.foregroundStyle(.secondary)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			if canRemove {
				Button(role: .destructive, action: onRemove) {
					Image(systemSymbol: .minusCircleFill)
						.symbolRenderingMode(.multicolor)
				}
				.buttonStyle(.borderless)
				.accessibilityLabel(Text(String(localized: L10n.Button.removeFile)))
			}
		}
	}

	private var subtitle: String {
		if file.isDirectory { return String(localized: L10n.Send.folderLabel) }
		if let size = file.sizeBytes { return formatBytes(size) }
		return String(localized: L10n.Send.fileSizeUnknown)
	}
}
