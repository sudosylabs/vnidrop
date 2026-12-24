import SwiftUI

/// `.borderedProminent` on the filled accent. The dark text accent is a light
/// purple that a white label would fail contrast on, so fills use their own token.
///
/// Apply `.disabled` outside this modifier (after it in the chain): the label
/// colour is only forced while the button is enabled, so a disabled button keeps
/// the system's dimmed label.
struct ProminentButtonModifier: ViewModifier {
	@Environment(\.vniColors) private var colors
	@Environment(\.isEnabled) private var isEnabled

	func body(content: Content) -> some View {
		if isEnabled {
			content.buttonStyle(.borderedProminent).tint(colors.accentFilled).foregroundStyle(colors.onAccent)
		} else {
			content.buttonStyle(.borderedProminent).tint(colors.accentFilled)
		}
	}
}

/// `.glassProminent` on the filled accent, for the one primary action of a bar or sheet.
/// The glass style tints the label toward the fill, so it is forced white like
/// `ProminentButtonModifier`, and likewise only while enabled.
struct GlassProminentButtonModifier: ViewModifier {
	@Environment(\.vniColors) private var colors
	@Environment(\.isEnabled) private var isEnabled

	func body(content: Content) -> some View {
		if isEnabled {
			content.buttonStyle(.glassProminent).tint(colors.accentFilled).foregroundStyle(colors.onAccent)
		} else {
			content.buttonStyle(.glassProminent).tint(colors.accentFilled)
		}
	}
}

extension View {
	/// The primary action style; see `ProminentButtonModifier`.
	func prominentButtonStyle() -> some View {
		modifier(ProminentButtonModifier())
	}

	/// The primary action of a toolbar or sheet; see `GlassProminentButtonModifier`.
	func glassProminentButtonStyle() -> some View {
		modifier(GlassProminentButtonModifier())
	}
}
