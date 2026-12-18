import SwiftUI
import SFSafeSymbols
#if os(macOS)
import AppKit
#endif

/// The New transfer sheet: the files, the name, and who can receive it. On the
/// Mac it opens empty and asks for files or a folder first. Nothing is shared
/// until Create.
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
						// The confirm role gets the system's prominent glass with a white glyph;
						// a custom glass style in this slot draws the glyph lilac.
						Button(role: .confirm, action: model.createShare) {
							if state.isSharing {
								ProgressView()
							} else {
								Label(String(localized: L10n.Button.create), systemSymbol: .checkmark)
							}
						}
						.disabled(!canShare)
					}
				}
		}
		.sendPickers(model: model)
		#else
		Group {
			if state.selectedFiles.isEmpty {
				// Asks what to send before any panel opens.
				MacSheet(
					title: String(localized: L10n.Send.chooseFileTitle),
					message: String(localized: L10n.Send.chooseFileBody)
				) {
					MacSheetSymbol(symbol: .docOnDoc)
				} content: {
					EmptyView()
				} actions: {
					Button(String(localized: L10n.Button.cancel), action: model.dismissComposer)
						.keyboardShortcut(.cancelAction)
					Button(String(localized: L10n.Button.chooseFolder), action: model.selectFolder)
					Button(String(localized: L10n.Button.chooseFiles), action: model.selectFile)
						.prominentButtonStyle()
						.keyboardShortcut(.defaultAction)
				}
			} else {
				MacSheet(title: String(localized: L10n.Send.newTransferTitle), width: 480) {
					EmptyView()
				} content: {
					macForm
				} actions: {
					Button(String(localized: L10n.Button.cancel), action: model.dismissComposer)
						.keyboardShortcut(.cancelAction)
						.disabled(state.isSharing)
					Button(String(localized: L10n.Button.create), action: model.createShare)
						.prominentButtonStyle()
						.keyboardShortcut(.defaultAction)
						.disabled(!canShare)
				}
			}
		}
		.sendPickers(model: model)
		#endif
	}

	#if os(macOS)
	/// The name, every picked file in a list that scrolls past a few rows (each
	/// removable), then who can receive as two cards.
	private var macForm: some View {
		VStack(alignment: .leading, spacing: 18) {
			VStack(alignment: .leading, spacing: 6) {
				Text(String(localized: L10n.Field.name)).fontWeight(.semibold)
				TextField(
					String(localized: L10n.Field.name),
					text: Binding(get: { state.transferName }, set: { model.setTransferName($0) })
				)
				.labelsHidden()
				.textFieldStyle(.roundedBorder)
				.controlSize(.large)
			}
			VStack(alignment: .leading, spacing: 6) {
				HStack(alignment: .firstTextBaseline) {
					Text(selectionSummary).fontWeight(.semibold)
					Spacer(minLength: 8)
					addFilesMenu.fixedSize().controlSize(.small)
				}
				MacPickedFileList(
					files: state.selectedFiles,
					canRemove: state.selectedFiles.count > 1 && !state.isSharing,
					onRemove: { value in withAnimation(.snappy) { model.removeSelectedFile(value) } }
				)
			}
			VStack(alignment: .leading, spacing: 6) {
				Text(String(localized: L10n.Send.accessTitle)).fontWeight(.semibold)
				HStack(spacing: 10) {
					ForEach([ShareAccessPolicy.requireApproval, .anyoneWithTransfer], id: \.self) { policy in
						MacAccessCard(
							policy: policy,
							isSelected: state.accessPolicy == policy,
							select: { withAnimation(.snappy) { model.setAccessPolicy(policy) } }
						)
					}
				}
				// Both cards take the taller one's height.
				.fixedSize(horizontal: false, vertical: true)
				if state.accessPolicy == .anyoneWithTransfer {
					HStack(alignment: .firstTextBaseline, spacing: 6) {
						Image(systemSymbol: .exclamationmarkTriangleFill).foregroundStyle(.orange)
						Text(String(localized: L10n.Send.accessAnyoneWarning))
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
					.font(.callout)
					.padding(.top, 2)
					.transition(.opacity)
				}
			}
		}
		.padding(.horizontal, 20)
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

	private var canShare: Bool { state.canCreateShare(coreInitialized: model.coreState.isInitialized) }

	private var selectionSummary: String {
		let count = L10n.Transfer.fileCount(count: state.selectedFiles.count)
		let sizes = state.selectedFiles.compactMap(\.sizeBytes)
		guard !sizes.isEmpty else { return count }
		return L10n.Format.separatedPair(first: count, second: formatBytes(sizes.reduce(0, +)))
	}
}

#if os(iOS)
/// One picked file in a composer form, shared with the send-to-device sheet.
struct SelectedFileRow: View {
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
			// The list starts the divider at a row's first text, which for a PDF
			// tile is its badge; pin it to the file name instead.
			.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
			if canRemove {
				// Not destructive: it only drops the file from this draft, and the
				// destructive role would tint the grey symbol red.
				Button(action: onRemove) {
					Image(systemSymbol: .xmarkCircleFill)
						.font(.title3)
						// A plain `.tertiary` would derive from the app tint and turn lilac.
						.foregroundStyle(Color(.tertiaryLabel))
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
#endif

#if os(macOS)
/// Every picked file, in a box that grows to about six rows and then scrolls,
/// so a large pick never pushes the buttons off the sheet.
private struct MacPickedFileList: View {
	let files: [PickedShareFile]
	let canRemove: Bool
	let onRemove: (String) -> Void

	private static let rowHeight: CGFloat = 40
	private static let visibleRows: CGFloat = 6

	var body: some View {
		ScrollView {
			LazyVStack(spacing: 0) {
				ForEach(files) { file in
					MacPickedFileRow(file: file, canRemove: canRemove, onRemove: { onRemove(file.value) })
						.frame(height: Self.rowHeight)
					if file.id != files.last?.id {
						Divider().padding(.leading, 48)
					}
				}
			}
			.padding(.vertical, 4)
		}
		.scrollBounceBehavior(.basedOnSize)
		.frame(height: min(CGFloat(files.count), Self.visibleRows) * Self.rowHeight + 8)
		.background(.background.secondary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
		.overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
	}
}

private struct MacPickedFileRow: View {
	let file: PickedShareFile
	let canRemove: Bool
	let onRemove: () -> Void
	@State private var isHovering = false

	var body: some View {
		HStack(spacing: 10) {
			TransferArtwork(
				thumbnail: file.thumbnailData,
				glyph: file.isDirectory ? .folder : TransferGlyph(name: file.displayName, fileCount: 1),
				size: 28,
				cornerRadius: 6
			)
			Text(file.displayName)
				.lineLimit(1)
				.truncationMode(.middle)
				.frame(maxWidth: .infinity, alignment: .leading)
				.help(file.displayName)
			Text(subtitle)
				.foregroundStyle(.secondary)
				.monospacedDigit()
			if canRemove {
				Button(action: onRemove) {
					Image(systemSymbol: .xmarkCircleFill)
						.font(.system(size: 14))
						.foregroundStyle(isHovering ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
				}
				.buttonStyle(.borderless)
				.help(String(localized: L10n.Button.removeFile))
				.accessibilityLabel(Text(String(localized: L10n.Button.removeFile)))
			}
		}
		.padding(.horizontal, 10)
		.contentShape(Rectangle())
		.onHover { isHovering = $0 }
		.transition(.opacity)
	}

	private var subtitle: String {
		if file.isDirectory { return String(localized: L10n.Send.folderLabel) }
		if let size = file.sizeBytes { return formatBytes(size) }
		return String(localized: L10n.Send.fileSizeUnknown)
	}
}

/// One way to let people receive: an icon, the choice and what it means, in a
/// card that takes the accent when chosen, as the transfer list marks a selection.
private struct MacAccessCard: View {
	@Environment(\.vniColors) private var colors
	let policy: ShareAccessPolicy
	let isSelected: Bool
	let select: () -> Void

	private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }

	var body: some View {
		Button(action: select) {
			VStack(alignment: .leading, spacing: 6) {
				HStack {
					Image(systemSymbol: policy == .requireApproval ? .checkmarkShield : .person2)
						.font(.system(size: 16, weight: .medium))
						.foregroundStyle(isSelected ? AnyShapeStyle(colors.accent) : AnyShapeStyle(.secondary))
					Spacer(minLength: 4)
					Image(systemSymbol: isSelected ? .checkmarkCircleFill : .circle)
						.font(.system(size: 14))
						.foregroundStyle(isSelected ? AnyShapeStyle(colors.accent) : AnyShapeStyle(.tertiary))
				}
				Text(accessPolicyLabel(policy))
					.fontWeight(.medium)
					.foregroundStyle(.primary)
				Text(String(localized: policy == .requireApproval
					? L10n.Send.accessApprovalDescription
					: L10n.Send.accessAnyoneDescription))
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
			.padding(12)
			.background(isSelected ? colors.accentFill : Color.primary.opacity(0.03), in: shape)
			.overlay(shape.strokeBorder(isSelected ? colors.accent.opacity(0.6) : Color.primary.opacity(0.08),
				lineWidth: isSelected ? 1.5 : 1))
			.contentShape(shape)
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(isSelected ? [.isSelected] : [])
	}
}
#endif
