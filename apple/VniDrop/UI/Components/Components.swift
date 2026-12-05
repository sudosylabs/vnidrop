import SFSafeSymbols
import SwiftUI

// MARK: - Status vocabulary

enum PillTone { case neutral, success, warning, destructive, brand }

extension VniDropColors {
	/// Foreground and fill for a status tone. Colour is the third cue: callers
	/// always pair it with a symbol and a word.
	func status(_ tone: PillTone) -> (foreground: Color, fill: Color) {
		switch tone {
		case .neutral: return (.secondary, neutralFill)
		case .success: return (success, successFill)
		case .warning: return (warning, warningFill)
		case .destructive: return (danger, dangerFill)
		case .brand: return (accent, accentFill)
		}
	}
}

/// Status word on a tinted chip.
struct StatusPill: View {
	@Environment(\.vniColors) private var colors
	let label: String
	var tone: PillTone = .neutral

	var body: some View {
		let style = colors.status(tone)
		Text(label)
			.font(.caption.weight(.semibold))
			.foregroundStyle(style.foreground)
			.lineLimit(1)
			.padding(.horizontal, 8).padding(.vertical, 3)
			.background(style.fill, in: shape)
	}

	private var shape: some Shape {
		#if os(macOS)
		RoundedRectangle(cornerRadius: 6)
		#else
		Capsule()
		#endif
	}
}

/// Status symbol on a tinted rounded tile, the leading element of a list row.
struct StatusTile: View {
	@Environment(\.vniColors) private var colors
	let symbol: SFSymbol
	var tone: PillTone = .brand
	var size: CGFloat = StatusTile.defaultSize

	#if os(macOS)
	static let defaultSize: CGFloat = 32
	#else
	static let defaultSize: CGFloat = 30
	#endif

	var body: some View {
		let style = colors.status(tone)
		Image(systemSymbol: symbol)
			.font(.system(size: size * 0.5, weight: .semibold))
			.foregroundStyle(style.foreground)
			.frame(width: size, height: size)
			.background(style.fill, in: RoundedRectangle(cornerRadius: size * 0.26))
			.accessibilityHidden(true)
	}
}

// MARK: - ProgressRow

struct ProgressRow: View {
	let labelKey: String.LocalizationValue
	let progress: Double?
	var detail: String? = nil
	/// Pre-resolved label; when set it overrides `labelKey`.
	var labelText: String? = nil

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack {
				label.font(.subheadline).lineLimit(1)
				Spacer()
				if let progress {
					Text(verbatim: "\(Int(progress * 100))%").font(.caption).foregroundStyle(.secondary)
				}
			}
			if let detail {
				Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
			}
			if let progress {
				ProgressView(value: progress)
			} else {
				ProgressView().progressViewStyle(.linear)
			}
		}
		.frame(maxWidth: .infinity)
	}

	@ViewBuilder
	private var label: some View {
		if let labelText {
			Text(labelText)
		} else {
			Text(String(localized: labelKey))
		}
	}
}

// MARK: - Field

/// Labeled text field using native styling. Renders cleanly both inside a `Form`
/// row and standalone (e.g. inside a sheet).
struct Field: View {
	let label: String
	@Binding var value: String
	var minLines: Int = 1
	var enabled: Bool = true

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(label).font(.subheadline).foregroundStyle(.secondary)
			Group {
				if minLines > 1 {
					TextField(label, text: $value, axis: .vertical)
						.lineLimit(minLines, reservesSpace: true)
				} else {
					TextField(label, text: $value)
				}
			}
			.textFieldStyle(.roundedBorder)
			.disabled(!enabled)
		}
	}
}

