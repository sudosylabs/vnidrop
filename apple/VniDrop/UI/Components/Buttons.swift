import SwiftUI

/// Native SwiftUI button styles. The accent comes from the app-wide `.tint`.

/// `.borderedProminent` with the accent's own label colour. The dark accent is a
/// light purple, so the system's white label would fail contrast there.
///
/// Apply `.disabled` outside this modifier (after it in the chain): the label
/// colour is only forced while the button is enabled, so a disabled button keeps
/// the system's dimmed label.
struct ProminentButtonModifier: ViewModifier {
	@Environment(\.vniColors) private var colors
	@Environment(\.isEnabled) private var isEnabled

	func body(content: Content) -> some View {
		if isEnabled {
			content.buttonStyle(.borderedProminent).foregroundStyle(colors.onAccent)
		} else {
			content.buttonStyle(.borderedProminent)
		}
	}
}

extension View {
	/// The primary action style; see `ProminentButtonModifier`.
	func prominentButtonStyle() -> some View {
		modifier(ProminentButtonModifier())
	}
}

/// Full-width filled button. Apply `.fixedSize()` at the call site to shrink it
/// to its content.
struct PrimaryButton: View {
	let title: String
	let action: () -> Void
	var enabled: Bool = true

	var body: some View {
		Button(action: action) {
			Text(title).frame(maxWidth: .infinity).frame(minHeight: 22)
		}
		.prominentButtonStyle()
		.controlSize(.large)
		.disabled(!enabled)
	}
}

/// Full-width bordered (secondary) button.
struct SecondaryButton: View {
	let title: String
	let action: () -> Void
	var enabled: Bool = true

	var body: some View {
		Button(action: action) {
			Text(title).frame(maxWidth: .infinity).frame(minHeight: 22)
		}
		.buttonStyle(.bordered)
		.controlSize(.large)
		.disabled(!enabled)
	}
}

/// Borderless tinted text button.
struct QuietButton: View {
	let title: String
	let action: () -> Void
	var enabled: Bool = true

	var body: some View {
		Button(title, action: action)
			.buttonStyle(.borderless)
			.disabled(!enabled)
	}
}
