import SwiftUI
import SFSafeSymbols
#if os(macOS)
import AppKit
#endif

/// The New transfer sheet, shown once files are picked: the files, the name, and
/// who can receive it. Nothing is shared until Create.
struct TransferComposer: View {
	@ObservedObject var model: SendModel

	private var state: SendState { model.state }

	var body: some View {
		#if os(iOS)
		NavigationStack {
			form
				.navigationTitle(Text(String(localized: L10n.Send.newTransferTitle)))
				.navigationBarTitleDisplayMode(.inline)
				.toolbar {
					ToolbarItem(placement: .cancellationAction) {
						Button(role: .cancel, action: model.dismissComposer) {
							Label(String(localized: L10n.Button.cancel), systemSymbol: .xmark)
						}
						.disabled(state.isSharing)
					}
					ToolbarItem(placement: .confirmationAction) {
						Button(action: model.createShare) {
							if state.isSharing {
								ProgressView()
							} else {
								Label(String(localized: L10n.Button.create), systemSymbol: .checkmark)
							}
						}
						.glassProminentButtonStyle()
						.disabled(!canShare)
					}
				}
		}
		.sendPickers(model: model)
		#else
		VStack(alignment: .leading, spacing: 0) {
			Text(String(localized: L10n.Send.newTransferTitle))
				.font(.headline)
				.padding([.horizontal, .top], 20)
			macForm
			HStack(spacing: 8) {
				Spacer()
				Button(String(localized: L10n.Button.cancel), action: model.dismissComposer)
					.keyboardShortcut(.cancelAction)
					.disabled(state.isSharing)
				Button(String(localized: L10n.Button.create), action: model.createShare)
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
					.disabled(!canShare)
			}
			.padding([.horizontal, .bottom], 20)
		}
		.frame(width: 480)
		.sendPickers(model: model)
		#endif
	}

	#if os(macOS)
	/// Name and files in one group, who can receive in the next, as label–control rows.
	private var macForm: some View {
		Form {
			Section {
				HStack(spacing: 0) {
					Text(String(localized: L10n.Field.name)).frame(width: 110, alignment: .leading)
					TextField(
						String(localized: L10n.Field.name),
						text: Binding(get: { state.transferName }, set: { model.setTransferName($0) })
					)
					.labelsHidden()
					.textFieldStyle(.roundedBorder)
				}
			}
			Section {
				ForEach(state.selectedFiles.prefix(Self.macShownFiles)) { file in
					MacInspectorRow(label: file.displayName) {
						Image(nsImage: NSWorkspace.shared.icon(for: MacFileIcon.contentType(
							name: file.displayName, fileCount: file.isDirectory ? 0 : 1)))
							.resizable()
							.frame(width: 16, height: 16)
					} trailing: {
						if let size = file.sizeBytes { Text(formatBytes(size)).monospacedDigit() }
					}
				}
				if state.selectedFiles.count > Self.macShownFiles {
					Text(L10n.Send.moreCount(count: state.selectedFiles.count - Self.macShownFiles))
						.foregroundStyle(.secondary)
				}
			} header: {
				HStack {
					Text(selectionSummary)
					Spacer()
					addFilesMenu.fixedSize().controlSize(.small)
				}
			}
			Section {
				HStack(alignment: .top, spacing: 0) {
					Text(String(localized: L10n.Send.accessTitle)).frame(width: 110, alignment: .leading)
					// The title sits in its own column; a hidden label would make the Form
					// lay the radio options out side by side.
					Picker(selection: Binding(get: { state.accessPolicy }, set: { model.setAccessPolicy($0) })) {
						policyLabel(.requireApproval).tag(ShareAccessPolicy.requireApproval)
						policyLabel(.anyoneWithTransfer).tag(ShareAccessPolicy.anyoneWithTransfer)
					} label: {
						EmptyView()
					}
					.pickerStyle(.radioGroup)
					.accessibilityLabel(Text(String(localized: L10n.Send.accessTitle)))
					.frame(maxWidth: .infinity, alignment: .leading)
				}
			} footer: {
				if state.accessPolicy == .anyoneWithTransfer {
					HStack(alignment: .firstTextBaseline, spacing: 6) {
						Image(systemSymbol: .exclamationmarkTriangleFill).foregroundStyle(.orange)
						Text(String(localized: L10n.Send.accessAnyoneWarning)).foregroundStyle(.secondary)
					}
					.font(.subheadline)
					.transition(.opacity)
				}
			}
		}
		.formStyle(.grouped)
		.scrollDisabled(true)
		.fixedSize(horizontal: false, vertical: true)
		.disabled(state.isSharing)
	}
	#endif

	#if os(iOS)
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
				addFilesMenu
			} header: {
				Text(selectionSummary)
			}
			Section {
				TextField(
					String(localized: L10n.Field.name),
					text: Binding(get: { state.transferName }, set: { model.setTransferName($0) })
				)
			} header: {
				Text(String(localized: L10n.Field.name))
			}
			Section {
				ForEach([ShareAccessPolicy.requireApproval, .anyoneWithTransfer], id: \.self) { policy in
					Button {
						withAnimation(.snappy) { model.setAccessPolicy(policy) }
					} label: {
						HStack(spacing: 12) {
							policyLabel(policy)
							Spacer(minLength: 8)
							if state.accessPolicy == policy {
								Image(systemSymbol: .checkmark)
									.font(.body.weight(.semibold))
									.foregroundStyle(.tint)
							}
						}
						.contentShape(Rectangle())
					}
					.buttonStyle(.plain)
					.accessibilityAddTraits(state.accessPolicy == policy ? .isSelected : [])
				}
			} header: {
				Text(String(localized: L10n.Send.accessTitle))
			} footer: {
				if state.accessPolicy == .anyoneWithTransfer {
					Label {
						Text(String(localized: L10n.Send.accessAnyoneWarning)).foregroundStyle(.primary)
					} icon: {
						Image(systemSymbol: .exclamationmarkTriangleFill).foregroundStyle(.orange)
					}
					.transition(.opacity)
				}
			}
		}
		.formStyle(.grouped)
		.headerProminence(.increased)
		.disabled(state.isSharing)
	}
	#endif

	private var addFilesMenu: some View {
		Menu {
			Button(String(localized: L10n.Button.chooseFiles), action: model.selectFile)
			Button(String(localized: L10n.Button.chooseFolder), action: model.selectFolder)
		} label: {
			#if os(macOS)
			Text(String(localized: L10n.Button.addFilesEllipsis))
			#else
			Label(String(localized: L10n.Button.addFiles), systemSymbol: .plus)
			#endif
		} primaryAction: {
			model.selectFile()
		}
		.disabled(state.isSharing)
	}

	private func policyLabel(_ policy: ShareAccessPolicy) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(accessPolicyLabel(policy))
			Text(String(localized: policy == .requireApproval
				? L10n.Send.accessApprovalDescription
				: L10n.Send.accessAnyoneDescription))
				.font(.subheadline)
				.foregroundStyle(.secondary)
		}
	}

	#if os(macOS)
	private static let macShownFiles = 4
	#endif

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
			TransferArtwork(
				thumbnail: file.thumbnailData,
				glyph: file.isDirectory ? .folder : TransferGlyph(name: file.displayName, fileCount: 1),
				size: 40,
				cornerRadius: 7
			)
			VStack(alignment: .leading, spacing: 2) {
				Text(file.displayName)
					.lineLimit(1)
					.truncationMode(.middle)
				Text(subtitle)
					.font(.subheadline)
					.foregroundStyle(.secondary)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			if canRemove {
				Button(role: .destructive, action: onRemove) {
					Image(systemSymbol: .xmarkCircleFill)
						.font(.title3)
						.foregroundStyle(.tertiary)
				}
				.buttonStyle(.borderless)
				.accessibilityLabel(Text(String(localized: L10n.Button.removeFile)))
			}
		}
		.transition(.opacity.combined(with: .scale(scale: 0.96)))
	}

	private var subtitle: String {
		if file.isDirectory { return String(localized: L10n.Send.folderLabel) }
		if let size = file.sizeBytes { return formatBytes(size) }
		return String(localized: L10n.Send.fileSizeUnknown)
	}
}
