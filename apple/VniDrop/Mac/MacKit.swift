#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI

/// Sizes of the one fixed Mac window and the spacing every step shares.
enum MacMetrics {
	static let contentWidth: CGFloat = 440
	static let contentHeight: CGFloat = 520
	static let margin: CGFloat = 20
	static let groupSpacing: CGFloat = 20
	static let rowMinHeight: CGFloat = 40
	static let formLabelWidth: CGFloat = 112
}

/// A rounded group of rows, as in System Settings: a card, a hairline border and
/// inset separators between rows.
struct MacGroup<Content: View>: View {
	var header: String?
	var footer: String?
	@ViewBuilder var content: Content

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			if let header {
				Text(header)
					.fontWeight(.semibold)
					.padding(.leading, 2)
			}
			VStack(spacing: 0) {
				Group(subviews: content) { rows in
					// By each row's own identity, not its position, so a row
					// that comes or goes animates as itself.
					ForEach(rows) { row in
						VStack(spacing: 0) {
							if row.id != rows.first?.id {
								Divider().padding(.horizontal, 12)
							}
							row
						}
						.motionTransition()
					}
				}
			}
			.macCard()
			if let footer {
				Text(footer)
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
					.padding(.horizontal, 2)
			}
		}
	}
}

extension View {
	/// The card surface every group, drop area and summary box sits on.
	func macCard(cornerRadius: CGFloat = 10) -> some View {
		let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
		return background(Color(nsColor: .controlBackgroundColor), in: shape)
			.overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
	}

	/// One row in a `MacGroup`: 40 pt tall at least, 12 pt in from the edges.
	func macRow() -> some View {
		frame(maxWidth: .infinity, minHeight: MacMetrics.rowMinHeight, alignment: .leading)
			.padding(.horizontal, 12)
			.padding(.vertical, 6)
	}
}

/// A label on the left, right-aligned to a fixed column, and its control.
/// An icon Copy button that shows a check for a moment after it copied.
struct MacCopyButton: View {
	let value: String
	@State private var copied = false
	@State private var resetTask: Task<Void, Never>?

	var body: some View {
		Button {
			NSPasteboard.general.clearContents()
			NSPasteboard.general.setString(value, forType: .string)
			copied = true
			resetTask?.cancel()
			resetTask = Task {
				try? await Task.sleep(for: .seconds(1.5))
				if !Task.isCancelled { copied = false }
			}
		} label: {
			Image(systemSymbol: copied ? .checkmark : .docOnDoc)
				.contentTransition(.symbolEffect(.replace))
				.frame(width: 16, height: 16)
		}
		.buttonStyle(.borderless)
		.help(String(localized: L10n.Button.copy))
		.accessibilityLabel(String(localized: copied ? L10n.Copied.confirmation : L10n.Button.copy))
		.onDisappear { resetTask?.cancel() }
	}
}

struct MacFormRow<Control: View>: View {
	let label: String
	@ViewBuilder var control: Control

	var body: some View {
		HStack(alignment: .firstTextBaseline, spacing: 12) {
			Text(label)
				.frame(width: MacMetrics.formLabelWidth, alignment: .trailing)
			control
				.frame(maxWidth: .infinity, alignment: .leading)
		}
	}
}

/// A device's symbol in a fixed 24 pt column, so names line up.
struct MacDeviceSymbol: View {
	let symbol: SFSymbol

	var body: some View {
		Image(systemSymbol: symbol)
			.font(.system(size: 15))
			.foregroundStyle(.secondary)
			.frame(width: 24)
	}
}

/// Which way a transfer went, leading its row on History and on a device page.
/// History tints a failed transfer red; a device page says Interrupted instead.
struct MacDirectionSymbol: View {
	@Environment(\.vniColors) private var colors
	let isOutgoing: Bool
	var isFailure = false

	var body: some View {
		Image(systemSymbol: isOutgoing ? .arrowUpCircle : .arrowDownCircle)
			.font(.system(size: 15))
			.foregroundStyle(isFailure ? AnyShapeStyle(colors.danger) : AnyShapeStyle(.secondary))
			.frame(width: 24)
			.accessibilityHidden(true)
	}
}

/// A name with a smaller grey line under it.
struct MacTitleSubtitle: View {
	let title: String
	var subtitle: String?

	var body: some View {
		VStack(alignment: .leading, spacing: 1) {
			Text(title).lineLimit(1).truncationMode(.middle)
			if let subtitle {
				Text(subtitle)
					.font(.caption)
					.foregroundStyle(.secondary)
					.lineLimit(1)
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

/// A thin determinate bar in the accent.
struct MacProgressBar: View {
	@Environment(\.vniColors) private var colors
	let fraction: Double

	var body: some View {
		GeometryReader { proxy in
			ZStack(alignment: .leading) {
				Capsule().fill(Color.primary.opacity(0.09))
				Capsule().fill(colors.accent)
					.frame(width: proxy.size.width * min(max(fraction, 0), 1))
			}
			.animation(Motion.progress, value: fraction)
		}
		.frame(height: 6)
		.accessibilityElement()
		.accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
	}
}

/// The large tinted area that holds a step's main choice and accepts drops.
struct MacDropZone<Content: View>: View {
	@Environment(\.vniColors) private var colors
	var isTargeted = false
	@ViewBuilder var content: Content

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
		VStack(spacing: 6) { content }
			.multilineTextAlignment(.center)
			.frame(maxWidth: .infinity)
			.padding(.horizontal, 28)
			.padding(.vertical, 24)
			.background(isTargeted ? colors.accentFill : Color(nsColor: .controlBackgroundColor), in: shape)
			// Dashed, the usual mark of a place files can be dropped.
			.overlay(
				shape.strokeBorder(
					isTargeted ? colors.accent : Color.primary.opacity(0.25),
					style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.5, dash: [6, 4])
				)
			)
	}
}

/// A drop zone's symbol and title.
struct MacZoneHeading: View {
	@Environment(\.vniColors) private var colors
	let symbol: SFSymbol
	let title: String
	var message: String?

	var body: some View {
		Image(systemSymbol: symbol)
			.font(.system(size: 30, weight: .light))
			.foregroundStyle(colors.accent)
			.padding(.bottom, 4)
		Text(title).font(.system(size: 17, weight: .semibold))
		if let message {
			Text(message)
				.font(.caption)
				.foregroundStyle(.secondary)
				.frame(maxWidth: 300)
				.fixedSize(horizontal: false, vertical: true)
		}
	}
}

/// A centred "nothing here yet" block inside a group: a tinted symbol, a title
/// and one line about how this list fills.
struct MacEmptyBlock: View {
	@Environment(\.vniColors) private var colors
	let symbol: SFSymbol
	let title: String
	let message: String

	var body: some View {
		VStack(spacing: 3) {
			Image(systemSymbol: symbol)
				.font(.system(size: 16))
				.foregroundStyle(colors.accent)
				.frame(width: 40, height: 40)
				.background(colors.accentFill, in: Circle())
				.padding(.bottom, 6)
			Text(title).fontWeight(.semibold)
			Text(message)
				.font(.caption)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)
		}
		.multilineTextAlignment(.center)
		.frame(maxWidth: .infinity)
		.padding(.horizontal, 28)
		.padding(.vertical, 16)
		.macCard()
	}
}

/// An error shown where it happened, with what to do next.
struct MacInlineError: View {
	@Environment(\.vniColors) private var colors
	let title: String
	let message: String

	var body: some View {
		HStack(alignment: .firstTextBaseline, spacing: 10) {
			Image(systemSymbol: .exclamationmarkTriangleFill)
				.foregroundStyle(colors.warning)
			VStack(alignment: .leading, spacing: 2) {
				Text(title).fontWeight(.semibold)
				Text(message)
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.padding(.horizontal, 12)
		.padding(.vertical, 10)
		.background(colors.warningFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
	}
}

/// The bottom bar of a step: a leading button, then Cancel and the default button.
struct MacFooter<Leading: View, Trailing: View>: View {
	@ViewBuilder var leading: Leading
	@ViewBuilder var trailing: Trailing

	var body: some View {
		HStack(spacing: 8) {
			leading
			Spacer(minLength: 12)
			trailing
		}
		.padding(.horizontal, MacMetrics.margin)
		.padding(.top, 12)
		.padding(.bottom, MacMetrics.margin)
	}
}

extension MacFooter where Leading == EmptyView {
	init(@ViewBuilder trailing: () -> Trailing) {
		self.leading = EmptyView()
		self.trailing = trailing()
	}
}
#endif
