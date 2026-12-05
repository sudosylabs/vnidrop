import SwiftUI

/// Semantic VniDrop colours for the native Apple redesign. Surfaces, text and
/// separators come from the system (so Liquid Glass, Increase Contrast and Reduce
/// Transparency keep working); these tokens only cover the accent and the status
/// vocabulary, where colour is the third cue after the symbol and the word.
struct VniDropColors: Equatable {
	/// Accent for controls, links and selected states.
	let accent: Color
	/// Tinted background behind accent symbols and selected rows.
	let accentFill: Color
	/// Fill of prominent controls. Dark mode fills with a deeper purple than the
	/// text accent so the white label keeps its contrast.
	let accentFilled: Color
	/// Text and symbols drawn on a filled accent control.
	let onAccent: Color
	let success: Color
	let successFill: Color
	let warning: Color
	let warningFill: Color
	let danger: Color
	let dangerFill: Color
	/// Neutral tile and card fill for stopped or inactive items.
	let neutralFill: Color
}

extension VniDropColors {
	// White button text and accent text on white both pass WCAG AA. Mirrored by
	// the `AccentColor` asset (the macOS sidebar selection and other system-drawn
	// accents); keep in sync.
	static let light = VniDropColors(
		accent: .rgb(0x8B2FE0),
		accentFill: platformValue(iOS: .rgb(0xF1E8FC), macOS: .rgb(0xEFE6FB)),
		accentFilled: .rgb(0x8B2FE0),
		onAccent: .white,
		success: .rgb(0x1E7B34),
		successFill: platformValue(iOS: .rgb(0xE3F5E7), macOS: .rgb(0xE2F4E6)),
		warning: .rgb(0x8A5A00),
		warningFill: .rgb(0xFFF1CC),
		danger: platformValue(iOS: .rgb(0xD70015), macOS: .rgb(0xC4262E)),
		dangerFill: platformValue(iOS: .rgb(0xFDE7E9), macOS: .rgb(0xFCE6E7)),
		neutralFill: .rgb(0x767680, opacity: 0.12)
	)

	static let dark = VniDropColors(
		accent: .rgb(0xB57BF7),
		accentFill: platformValue(iOS: .rgb(0x2E2340), macOS: .rgb(0x3A2A55)),
		accentFilled: .rgb(0x9333EA),
		onAccent: .white,
		success: platformValue(iOS: .rgb(0x5FD37E), macOS: .rgb(0x6CD58A)),
		successFill: platformValue(iOS: .rgb(0x13301B), macOS: .rgb(0x1E3A26)),
		warning: platformValue(iOS: .rgb(0xFFD25E), macOS: .rgb(0xF5C451)),
		warningFill: platformValue(iOS: .rgb(0x3A2D0B), macOS: .rgb(0x45360F)),
		danger: platformValue(iOS: .rgb(0xFF6961), macOS: .rgb(0xFF7A7F)),
		dangerFill: platformValue(iOS: .rgb(0x3D1514), macOS: .rgb(0x4A1F22)),
		neutralFill: .rgb(0x767680, opacity: 0.24)
	)

	private static func platformValue(iOS: Color, macOS: Color) -> Color {
		#if os(macOS)
		macOS
		#else
		iOS
		#endif
	}
}

private extension Color {
	static func rgb(_ hex: UInt32, opacity: Double = 1) -> Color {
		Color(
			.sRGB,
			red: Double((hex >> 16) & 0xFF) / 255,
			green: Double((hex >> 8) & 0xFF) / 255,
			blue: Double(hex & 0xFF) / 255,
			opacity: opacity
		)
	}
}
