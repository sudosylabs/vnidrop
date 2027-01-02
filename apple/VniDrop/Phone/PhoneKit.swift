#if os(iOS)
import SFSafeSymbols
import SwiftUI

/// A thin progress capsule for list rows and the receiving sheet.
struct PhoneBar: View {
	@Environment(\.vniColors) private var colors
	let fraction: Double
	var height: CGFloat = 5

	var body: some View {
		GeometryReader { proxy in
			ZStack(alignment: .leading) {
				Capsule().fill(Color(.systemFill))
				Capsule().fill(colors.accentFilled)
					.frame(width: max(height, proxy.size.width * min(max(fraction, 0), 1)))
			}
			.animation(Motion.progress, value: fraction)
		}
		.frame(height: height)
		.accessibilityElement()
		.accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
	}
}

/// A list row's title and grey subtitle.
struct PhoneRowText: View {
	@Environment(\.dynamicTypeSize) private var typeSize
	let title: String
	var subtitle: String?

	/// One line keeps rows even at ordinary sizes. At accessibility sizes one line holds a
	/// few words, so the name and the device that tells rows apart would be cut; let both wrap.
	static func lineLimit(for size: DynamicTypeSize) -> Int {
		size.isAccessibilitySize ? 4 : 1
	}

	var body: some View {
		let lines = Self.lineLimit(for: typeSize)
		VStack(alignment: .leading, spacing: 2) {
			Text(title).lineLimit(lines).truncationMode(.middle)
			if let subtitle {
				Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(lines)
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

/// The device glyph in a list row, in the label colour as on the canvas.
struct PhoneDeviceGlyph: View {
	let symbol: SFSymbol
	@ScaledMetric(relativeTo: .body) private var size: CGFloat = 19

	var body: some View {
		let size = PhoneRowArtwork.capped(size, regular: 19)
		Image(systemSymbol: symbol)
			.font(.system(size: size))
			.foregroundStyle(.primary)
			.frame(width: size * 30 / 19)
	}
}

/// Which way a transfer went, leading its row on History and on a device page.
/// History tints a failed transfer red; a device page says Interrupted in the row instead.
struct PhoneDirectionGlyph: View {
	@Environment(\.vniColors) private var colors
	let isOutgoing: Bool
	var isFailure = false
	@ScaledMetric(relativeTo: .body) private var size: CGFloat = 20

	var body: some View {
		let size = PhoneRowArtwork.capped(size, regular: 20)
		Image(systemSymbol: isOutgoing ? .arrowUpCircle : .arrowDownCircle)
			.font(.system(size: size))
			.foregroundStyle(isFailure ? AnyShapeStyle(colors.danger) : AnyShapeStyle(.secondary))
			.frame(width: size * 1.5)
			.accessibilityHidden(true)
	}
}

/// A transfer's thumbnail or type tile.
struct PhoneTransferThumb: View {
	var thumbnail: Data?
	var name: String?
	var fileCount: UInt64 = 1
	var isFolder = false
	@ScaledMetric(relativeTo: .body) private var size: CGFloat = 30

	var body: some View {
		let size = PhoneRowArtwork.capped(size, regular: 30)
		TransferArtwork(
			thumbnail: thumbnail,
			glyph: isFolder ? .folder : TransferGlyph(name: name, fileCount: fileCount),
			size: size,
			cornerRadius: size / 5
		)
	}
}

/// Row artwork grows with the text beside it, so a large name is not led by a speck,
/// but stops at twice its regular size: at the accessibility sizes text grows about
/// threefold, and artwork that large would push the name into a narrow column.
enum PhoneRowArtwork {
	static let maximumScale: CGFloat = 2

	static func capped(_ scaled: CGFloat, regular: CGFloat) -> CGFloat {
		min(scaled, regular * maximumScale)
	}
}

/// The device ID with a Copy button, as in the device page and Settings.
struct PhoneDeviceIdRow: View {
	@Environment(\.vniColors) private var colors
	let id: String
	@State private var copied = false

	var body: some View {
		HStack(spacing: 12) {
			VStack(alignment: .leading, spacing: 3) {
				Text(String(localized: L10n.Device.idLabel))
				Text(id)
					.font(.system(.caption, design: .monospaced))
					.foregroundStyle(.secondary)
					.textSelection(.enabled)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			Button {
				UIPasteboard.general.string = id
				copied = true
			} label: {
				Image(systemSymbol: copied ? .checkmark : .docOnDoc)
					.font(.system(size: 17))
					.foregroundStyle(colors.accent)
					.contentTransition(.symbolEffect(.replace))
			}
			.buttonStyle(.borderless)
			.accessibilityLabel(String(localized: L10n.Button.copy))
		}
		.task(id: copied) {
			guard copied else { return }
			try? await Task.sleep(for: .seconds(1.5))
			copied = false
		}
	}
}

/// An inline error card at the top of a sheet, with an optional action.
struct PhoneErrorCard: View {
	@Environment(\.vniColors) private var colors
	let title: String
	let message: String
	var actionTitle: String?
	var action: (() -> Void)?
	@ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 19

	var body: some View {
		HStack(alignment: .top, spacing: 12) {
			Image(systemSymbol: .exclamationmarkTriangle)
				.font(.system(size: PhoneRowArtwork.capped(iconSize, regular: 19)))
				.foregroundStyle(colors.danger)
			VStack(alignment: .leading, spacing: 4) {
				Text(title).font(.headline)
				Text(message).font(.subheadline).foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
				if let actionTitle, let action {
					Button(actionTitle, action: action)
						.buttonStyle(.bordered)
						.buttonBorderShape(.capsule)
						.controlSize(.small)
						.padding(.top, 6)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.padding(16)
		.background(colors.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
	}
}

/// “Android · Last seen today”.
func deviceMetaLine(_ device: SavedDeviceModel) -> String? {
	let parts = [device.remotePlatform.displayName, device.lastSeenText()].compactMap { $0 }
	switch parts.count {
	case 2: return L10n.Format.separatedPair(first: parts[0], second: parts[1])
	case 1: return parts[0]
	default: return nil
	}
}

/// On iPad the phone layout would stretch rows and buttons across the whole
/// screen; past a readable width, lists gain side margins instead.
struct ReadableListWidth: ViewModifier {
	static let maximum: CGFloat = 720
	@State private var width: CGFloat = 0

	/// nil keeps the system's own list margins, which an explicit 0 would remove
	/// on every iPhone.
	static func horizontalMargin(forWidth width: CGFloat) -> CGFloat? {
		width > maximum ? (width - maximum) / 2 : nil
	}

	func body(content: Content) -> some View {
		content
			.contentMargins(.horizontal, Self.horizontalMargin(forWidth: width), for: .scrollContent)
			.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
	}
}

extension View {
	func readableListWidth() -> some View { modifier(ReadableListWidth()) }
}
#endif
