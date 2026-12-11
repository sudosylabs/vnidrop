#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI

/// The Mac device page: a header with the device's tile, its name edited in
/// place, its platform and ID, then its direct transfers as cards in the main
/// list's style.
struct MacSavedDevicePage: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SavedDevicesModel
	let device: SavedDeviceModel
	let busy: Bool
	@Binding var nameDraft: String
	var nameFocused: FocusState<Bool>.Binding
	let onCommitName: () -> Void
	let onForget: () -> Void
	let onBlock: () -> Void

	private var state: SavedDevicesState { model.state }
	private var transfers: [SavedDeviceTransferItem] { state.transfers(for: device.endpointId) }

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 28) {
				header
				transfersSection
			}
			.padding(.horizontal, 28)
			.padding(.vertical, 24)
			// Fills the window without stretching the cards across a wide one.
			.frame(maxWidth: 720, alignment: .leading)
			.frame(maxWidth: .infinity)
		}
		.scrollBounceBehavior(.basedOnSize)
	}

	// MARK: Header

	private var header: some View {
		HStack(alignment: .top, spacing: 16) {
			Image(systemSymbol: device.remotePlatform.symbol)
				.font(.system(size: 28, weight: .regular))
				.foregroundStyle(colors.accent)
				.frame(width: 64, height: 64)
				.background(colors.accentFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
				.accessibilityHidden(true)

			VStack(alignment: .leading, spacing: 4) {
				MacDeviceNameField(
					placeholder: device.remoteDisplayName ?? String(localized: L10n.Saved.devicesLabelPlaceholder),
					text: $nameDraft,
					focused: nameFocused,
					disabled: busy,
					onSubmit: onCommitName
				)
				Text(verbatim: metaLine)
					.font(.subheadline)
					.foregroundStyle(.secondary)
					.lineLimit(1)
					.padding(.leading, 4)
				// The peer's own name, shown only when a local label overrides it,
				// so the user can tell the two apart.
				if device.localLabel?.isEmpty == false, let remote = device.remoteDisplayName {
					Text(L10n.Saved.devicesAuthenticatedName(name: remote))
						.font(.subheadline)
						.foregroundStyle(.secondary)
						.lineLimit(1)
						.padding(.leading, 4)
				}
				MacDeviceIdChip(value: device.endpointId)
					.padding(.top, 6)
					.padding(.leading, 4)
			}
			.frame(maxWidth: .infinity, alignment: .leading)

			HStack(spacing: 8) {
				Button(String(localized: L10n.Button.sendFilesEllipsis)) { model.beginSend(to: device.endpointId) }
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
					.disabled(busy)
				// Forget and Block change what this device may do, so they sit
				// behind the menu beside the page's one everyday action.
				Menu {
					Button(String(localized: L10n.Saved.devicesForgetAction) + "…", action: onForget)
					Button(String(localized: L10n.Saved.devicesBlockAction) + "…", role: .destructive, action: onBlock)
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
			.padding(.top, 4)
		}
	}

	private var metaLine: String {
		[device.remotePlatform.displayName, device.lastSeenText()]
			.compactMap { $0 }
			.joined(separator: " · ")
	}

	// MARK: Transfers

	private var transfersSection: some View {
		VStack(alignment: .leading, spacing: 6) {
			VStack(alignment: .leading, spacing: 2) {
				Text(String(localized: L10n.Saved.devicesTransfersTitle))
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(.secondary)
				Text(String(localized: L10n.Saved.devicesApprovalNote))
					.font(.caption)
					.foregroundStyle(.tertiary)
			}
			.padding(.leading, 4)
			.padding(.bottom, 4)

			if transfers.isEmpty {
				VStack(spacing: 8) {
					Image(systemSymbol: .arrowUpArrowDown)
						.font(.system(size: 26, weight: .light))
						.foregroundStyle(.tertiary)
					Text(String(localized: L10n.Saved.devicesTransferEmpty))
						.foregroundStyle(.secondary)
				}
				.frame(maxWidth: .infinity)
				.padding(.vertical, 40)
			} else {
				ForEach(transfers) { transfer in
					MacDirectTransferCard(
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
		}
		.animation(.snappy(duration: 0.25), value: transfers)
	}
}

extension DevicePlatformModel {
	/// Product names, the same in every language; nil when the peer sent none.
	var displayName: String? {
		switch self {
		case .android: return "Android"
		case .ios: return "iOS"
		case .macos: return "macOS"
		case .linux: return "Linux"
		case .windows: return "Windows"
		case .unknown: return nil
		}
	}
}

/// The device name as a borderless title that turns into a field on click.
/// The label is local, so the tooltip says only this Mac sees it.
private struct MacDeviceNameField: View {
	@Environment(\.vniColors) private var colors
	let placeholder: String
	@Binding var text: String
	var focused: FocusState<Bool>.Binding
	let disabled: Bool
	let onSubmit: () -> Void

	@State private var isHovered = false

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
		HStack(spacing: 6) {
			TextField(placeholder, text: $text)
				.textFieldStyle(.plain)
				.font(.system(size: 20, weight: .semibold))
				.focused(focused)
				.onSubmit(onSubmit)
				.disabled(disabled)
				.fixedSize()
			Image(systemSymbol: .pencil)
				.font(.system(size: 12, weight: .medium))
				.foregroundStyle(.secondary)
				.opacity(isHovered && !focused.wrappedValue ? 1 : 0)
				.accessibilityHidden(true)
		}
		.padding(.horizontal, 4)
		.padding(.vertical, 2)
		.background(shape.fill(Color.primary.opacity(isHovered || focused.wrappedValue ? 0.06 : 0)))
		.overlay(shape.strokeBorder(colors.accent.opacity(focused.wrappedValue ? 0.6 : 0), lineWidth: 1))
		.onHover { isHovered = $0 }
		.animation(.smooth(duration: 0.15), value: isHovered)
		.help(String(localized: L10n.Macos.deviceNameFooter))
		.accessibilityLabel(String(localized: L10n.Field.name))
	}
}

/// The whole endpoint ID in one quiet, copyable line: it is what two people
/// compare to tell a device from an impostor with the same name.
private struct MacDeviceIdChip: View {
	let value: String
	@State private var copied = false

	var body: some View {
		HStack(spacing: 6) {
			Text(String(localized: L10n.Device.idLabel))
				.font(.caption.weight(.medium))
				.foregroundStyle(.secondary)
			Text(verbatim: value)
				.font(.system(size: 11).monospaced())
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.truncationMode(.middle)
				.textSelection(.enabled)
				.help(value)
			Button(action: copy) {
				Image(systemSymbol: copied ? .checkmark : .docOnDoc)
					.font(.system(size: 11))
					.contentTransition(.symbolEffect(.replace))
					.foregroundStyle(copied ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
			}
			.buttonStyle(.borderless)
			.help(String(localized: L10n.Button.copy))
			.accessibilityLabel(String(localized: L10n.Button.copy))
		}
		.padding(.horizontal, 8)
		.padding(.vertical, 4)
		.background(Color.primary.opacity(0.05), in: Capsule())
	}

	private func copy() {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(value, forType: .string)
		copied = true
		Task {
			try? await Task.sleep(for: .seconds(1.5))
			copied = false
		}
	}
}

/// One direct transfer, drawn like a card in the main list: artwork with its
/// direction badge, name over status and size, then the percent or date and the
/// action its state calls for. Cancel and Delete sit in the ⋯ and context menus.
private struct MacDirectTransferCard: View {
	@Environment(\.vniColors) private var colors
	let transfer: SavedDeviceTransferItem
	let busy: Bool
	let cancelEnabled: Bool
	let onReceive: () -> Void
	let onResume: () -> Void
	let onCancel: () -> Void
	let onDelete: () -> Void

	@State private var isHovered = false

	private var isSend: Bool { transfer.direction == .outgoing }
	private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }
	private var name: String {
		transfer.transferName.isEmpty ? String(localized: L10n.Saved.devicesUnnamed) : transfer.transferName
	}
	private var isFailure: Bool {
		switch transfer.state {
		case .failed, .declined, .interrupted: return true
		case .preparing, .offering, .awaitingApproval, .approved, .connecting, .transferring,
			 .completed, .cancelled, .deleted: return false
		}
	}

	var body: some View {
		VStack(spacing: 10) {
			HStack(spacing: 12) {
				artwork
				VStack(alignment: .leading, spacing: 2) {
					Text(name)
						.font(.system(size: 13, weight: .semibold))
						.lineLimit(1)
						.truncationMode(.middle)
					HStack(spacing: 4) {
						if isFailure {
							Image(systemSymbol: .exclamationmarkTriangleFill)
								.imageScale(.small)
								.foregroundStyle(colors.warning)
						}
						Text(L10n.Format.separatedPair(
							first: transfer.state.label,
							second: Int64(clamping: transfer.totalSize).formatted(.byteCount(style: .file))))
					}
					.font(.subheadline)
					.foregroundStyle(.secondary)
					.lineLimit(1)
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				trailing
			}
			if let fraction = transfer.progressFraction {
				bar(fraction)
			}
		}
		.padding(.horizontal, 12)
		.padding(.vertical, 10)
		.background(shape.fill(Color.primary.opacity(isHovered ? 0.07 : 0.04)))
		.overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
		.contentShape(shape)
		.onHover { isHovered = $0 }
		.animation(.smooth(duration: 0.15), value: isHovered)
		.contextMenu { overflowItems }
	}

	private var artwork: some View {
		TransferArtwork(
			thumbnail: nil,
			glyph: TransferGlyph(name: transfer.transferName, fileCount: transfer.fileCount),
			size: 40, cornerRadius: 9
		)
		.overlay(alignment: .bottomTrailing) {
			Image(systemSymbol: isSend ? .arrowUp : .arrowDown)
				.font(.system(size: 9, weight: .heavy))
				.foregroundStyle(.white)
				.frame(width: 18, height: 18)
				.background(isSend ? colors.accentFilled : colors.success, in: Circle())
				.overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 2))
				.offset(x: 5, y: 5)
		}
		.padding(.trailing, 4)
		.padding(.bottom, 4)
		.accessibilityHidden(true)
	}

	@ViewBuilder
	private var trailing: some View {
		HStack(spacing: 8) {
			if busy {
				ProgressView().controlSize(.small)
			} else if let fraction = transfer.progressFraction {
				Text(fraction.formatted(.percent.precision(.fractionLength(0))))
					.font(.system(size: 13, weight: .semibold).monospacedDigit())
					.foregroundStyle(colors.accent)
					.contentTransition(.numericText())
			} else {
				Text(TransferRow.dateLabel(Date(timeIntervalSince1970: TimeInterval(transfer.updatedAt) / 1000)))
					.font(.subheadline)
					.foregroundStyle(.secondary)
					.lineLimit(1)
			}
			if transfer.availableActions.contains(.receive) {
				Button(String(localized: L10n.Saved.devicesTransferReceive), action: onReceive)
					.prominentButtonStyle()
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
					.accessibilityLabel(String(localized: L10n.Button.moreActions))
			}
		}
	}

	/// A slim purple bar under the card's text, as in the main list.
	private func bar(_ fraction: Double) -> some View {
		GeometryReader { proxy in
			ZStack(alignment: .leading) {
				Capsule().fill(Color.primary.opacity(0.08))
				Capsule()
					.fill(colors.accent)
					.frame(width: max(4, proxy.size.width * fraction))
			}
		}
		.frame(height: 4)
		.animation(.smooth, value: fraction)
		.accessibilityHidden(true)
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
