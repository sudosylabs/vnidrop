import SwiftUI

/// `.borderedProminent` on the filled accent. The dark text accent is a light
/// purple that a white label would fail contrast on, so fills use their own token.
///
/// Apply `.disabled` outside this modifier (after it in the chain), so the label
/// can follow it; see `ProminentLabelModifier`.
struct ProminentButtonModifier: ViewModifier {
	@Environment(\.vniColors) private var colors

	func body(content: Content) -> some View {
		content.buttonStyle(.borderedProminent).tint(colors.accentFilled).modifier(ProminentLabelModifier())
	}
}

/// `.glassProminent` on the filled accent, for the one primary action of a bar or sheet.
struct GlassProminentButtonModifier: ViewModifier {
	@Environment(\.vniColors) private var colors

	func body(content: Content) -> some View {
		content.buttonStyle(.glassProminent).tint(colors.accentFilled).modifier(ProminentLabelModifier())
	}
}

/// Forces the label white, because the system tints it toward the fill, but only
/// while the button really has the accent fill. A disabled button keeps the system's
/// dimmed label, and macOS replaces the fill with light grey while the window is
/// inactive, where a white label would disappear.
private struct ProminentLabelModifier: ViewModifier {
	@Environment(\.vniColors) private var colors
	@Environment(\.isEnabled) private var isEnabled
	#if os(macOS)
	@Environment(\.appearsActive) private var appearsActive
	#else
	private let appearsActive = true
	#endif

	func body(content: Content) -> some View {
		// One view for every state: switching branches as the window gains or loses
		// focus would rebuild the button.
		content.foregroundColor(isEnabled && appearsActive ? colors.onAccent : nil)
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
