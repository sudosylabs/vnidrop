#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI
import UniformTypeIdentifiers

/// The Mac transfers list: one card per transfer under "In Progress" and
/// "Recent". Each card shows the file's artwork with a send or receive badge,
/// the status and size, and a purple bar while bytes move. Arrow keys move the
/// selection, Return or a double-click opens the details.
struct MacTransferList<RowMenu: View>: View {
	let sections: TransferSections
	let presentation: (Transfer) -> TransferPresentation
	let thumbnail: (Transfer) -> Data?
	@Binding var selection: String?
	let onOpen: (Transfer) -> Void
	let onStop: (Transfer) -> Void
	@ViewBuilder let rowMenu: (Transfer) -> RowMenu

	@FocusState private var isFocused: Bool

	private var ordered: [Transfer] { sections.now + sections.earlier }

	var body: some View {
		GeometryReader { proxy in
			ScrollView {
				LazyVStack(alignment: .leading, spacing: 6, pinnedViews: []) {
					section(L10n.Transfers.sectionInProgress, sections.now)
					section(L10n.Transfers.sectionRecent, sections.earlier)
				}
				.padding(.horizontal, 16)
				.padding(.vertical, 12)
				// Fills the visible area, so a click below the last card lands on
				// the background and clears the selection, as in Finder.
				.frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .top)
				.background {
					Color.clear
						.contentShape(Rectangle())
						.onTapGesture { selection = nil }
				}
			}
			.scrollBounceBehavior(.basedOnSize)
		}
		.focusable()
		.focusEffectDisabled()
		.focused($isFocused)
		.onKeyPress(.downArrow) { move(by: 1) }
		.onKeyPress(.upArrow) { move(by: -1) }
		.onKeyPress(.escape) {
			guard selection != nil else { return .ignored }
			selection = nil
			return .handled
		}
		.onKeyPress(.return) {
			guard let transfer = ordered.first(where: { $0.id == selection }) else { return .ignored }
			onOpen(transfer)
			return .handled
		}
		.animation(.snappy(duration: 0.25), value: sections)
	}

	@ViewBuilder
	private func section(_ title: String.LocalizationValue, _ transfers: [Transfer]) -> some View {
		if !transfers.isEmpty {
			Text(String(localized: title))
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(.secondary)
				.padding(.leading, 4)
				.padding(.top, transfers == sections.now ? 0 : 12)
				.padding(.bottom, 2)
			ForEach(transfers) { transfer in
				MacTransferCard(
					transfer: transfer,
					presentation: presentation(transfer),
					thumbnail: thumbnail(transfer),
					isSelected: selection == transfer.id,
					onSelect: {
						selection = transfer.id
						isFocused = true
					},
					onOpen: {
						selection = transfer.id
						onOpen(transfer)
					},
					onStop: { onStop(transfer) }
				)
				.contextMenu { rowMenu(transfer) }
			}
		}
	}

	private func move(by step: Int) -> KeyPress.Result {
		guard !ordered.isEmpty else { return .ignored }
		let index = ordered.firstIndex { $0.id == selection }.map { $0 + step } ?? (step > 0 ? 0 : ordered.count - 1)
		selection = ordered[min(max(index, 0), ordered.count - 1)].id
		return .handled
	}
}

/// One transfer: artwork with its direction badge, name over status and size,
/// and the percent with a stop button, or the date once it has finished.
private struct MacTransferCard: View {
	@Environment(\.vniColors) private var colors
	let transfer: Transfer
	let presentation: TransferPresentation
	let thumbnail: Data?
	let isSelected: Bool
	let onSelect: () -> Void
	let onOpen: () -> Void
	let onStop: () -> Void

	@State private var isHovered = false

	private var isSend: Bool { transfer.direction == .send }
	private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }

	var body: some View {
		accessible(card)
	}

	private var card: some View {
		VStack(spacing: 10) {
			HStack(spacing: 12) {
				artwork
				VStack(alignment: .leading, spacing: 2) {
					Text(presentation.title)
						.font(.system(size: 13, weight: .semibold))
						.lineLimit(1)
						.truncationMode(.middle)
					HStack(spacing: 4) {
						if presentation.isFailure {
							Image(systemSymbol: .exclamationmarkTriangleFill)
								.imageScale(.small)
								.foregroundStyle(colors.warning)
						}
						Text(L10n.Format.separatedPair(
							first: presentation.status,
							second: Int64(clamping: transfer.totalSize).formatted(.byteCount(style: .file))))
					}
					.font(.subheadline)
					.foregroundStyle(.secondary)
					.lineLimit(1)
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.allowsHitTesting(false)
				trailing
			}
			if presentation.isLive {
				bar.allowsHitTesting(false)
			}
		}
		.padding(.horizontal, 12)
		.padding(.vertical, 10)
		// Clicks select and double-clicks open from the card's background only;
		// the content above it ignores clicks, except the stop button. A gesture
		// on the whole card would also fire for the button, so stopping would
		// open the side panel behind its confirmation.
		.background {
			shape.fill(background)
				.onTapGesture(count: 2, perform: onOpen)
				.simultaneousGesture(TapGesture().onEnded(onSelect))
		}
		.overlay(shape.strokeBorder(isSelected ? colors.accent.opacity(0.5) : Color.primary.opacity(0.08),
									lineWidth: isSelected ? 1 : 0.5))
		.contentShape(shape)
		.onHover { isHovered = $0 }
		.animation(.smooth(duration: 0.15), value: isHovered)

	}

	private func accessible(_ content: some View) -> some View {
		// One element whose default action selects, as a click does; combining
		// the children made the stop button the card's press action.
		content
			.accessibilityElement(children: .ignore)
			.accessibilityLabel(presentation.title)
			.accessibilityValue(accessibilityStatus)
			.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
			.accessibilityAction(.default, onSelect)
			.accessibilityAction(named: Text(String(localized: L10n.Button.details)), onOpen)
			.modifier(StopAccessibilityAction(isActive: transfer.status.isActive, name: stopHelp, run: onStop))
	}

	private var stopHelp: String {
		String(localized: isSend ? L10n.Send.stopSharing : L10n.Button.cancel)
	}

	private var accessibilityStatus: String {
		var parts = [presentation.status, Int64(clamping: transfer.totalSize).formatted(.byteCount(style: .file))]
		if let percent = presentation.percentText { parts.append(percent) }
		return parts.joined(separator: ", ")
	}

	private var background: Color {
		if isSelected { return colors.accentFill }
		return Color.primary.opacity(isHovered ? 0.07 : 0.04)
	}

	/// The thumbnail or file glyph, badged with an up arrow in purple for a send
	/// and a down arrow in green for a receive.
	private var artwork: some View {
		TransferArtwork(
			thumbnail: thumbnail,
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
		.allowsHitTesting(false)
	}

	@ViewBuilder
	private var trailing: some View {
		if transfer.status.isActive {
			HStack(spacing: 8) {
				if let percent = presentation.percentText {
					Text(percent)
						.font(.system(size: 13, weight: .semibold).monospacedDigit())
						.foregroundStyle(colors.accent)
						.contentTransition(.numericText())
						.allowsHitTesting(false)
				}
				let help = stopHelp
				Button(action: onStop) {
					Image(systemSymbol: .xmarkCircleFill)
						.font(.system(size: 15))
						.foregroundStyle(.secondary)
				}
				.buttonStyle(.plain)
				.help(help)
				.accessibilityLabel(help)
			}
		} else {
			Text(TransferRow.dateLabel(transfer.updatedDate))
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.allowsHitTesting(false)
		}
	}

	/// A slim purple bar under the card's text; indeterminate until bytes move.
	private var bar: some View {
		GeometryReader { proxy in
			ZStack(alignment: .leading) {
				Capsule().fill(Color.primary.opacity(0.08))
				if let fraction = presentation.fraction {
					Capsule()
						.fill(colors.accent)
						.frame(width: max(4, proxy.size.width * fraction))
				} else {
					Capsule().fill(colors.accent.opacity(0.35))
				}
			}
		}
		.frame(height: 4)
		.animation(.smooth, value: presentation.fraction)
		.accessibilityHidden(true)
	}
}

/// Stop as a named accessibility action, only while the transfer runs.
private struct StopAccessibilityAction: ViewModifier {
	let isActive: Bool
	let name: String
	let run: () -> Void

	func body(content: Content) -> some View {
		if isActive {
			content.accessibilityAction(named: Text(name), run)
		} else {
			content
		}
	}
}

/// Finder's Date Modified wording: "Today at 17:09", "Yesterday at 18:20", then
/// the full date.
enum MacTransferDate {
	static func label(_ date: Date) -> String { formatter.string(from: date) }

	private static let formatter: DateFormatter = {
		let formatter = DateFormatter()
		formatter.dateStyle = .medium
		formatter.timeStyle = .short
		formatter.doesRelativeDateFormatting = true
		return formatter
	}()
}

/// Finder's own icons: a folder for a multi-file transfer, the file type's
/// document icon otherwise.
enum MacFileIcon {
	static func contentType(name: String?, fileCount: UInt64) -> UTType {
		if fileCount != 1 { return .folder }
		let ext = (name ?? "").split(separator: ".", omittingEmptySubsequences: false).count > 1
			? String((name ?? "").split(separator: ".").last ?? "")
			: ""
		return UTType(filenameExtension: ext) ?? .data
	}
}
#endif
