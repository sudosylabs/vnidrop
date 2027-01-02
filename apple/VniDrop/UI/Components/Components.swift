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
