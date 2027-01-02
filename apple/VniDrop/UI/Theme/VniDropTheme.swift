#if os(iOS)
import UIKit
#else
import AppKit
#endif
import SwiftUI

/// User-facing theme selection, mirrors `ThemeMode` in the Compose theme.
enum ThemeMode: String, CaseIterable, Codable, Sendable {
	case system
	case light
	case dark

	/// SwiftUI color-scheme override (`nil` follows the system).
	var preferredColorScheme: ColorScheme? {
		switch self {
		case .system: return nil
		case .light: return .light
		case .dark: return .dark
		}
	}
}

func resolveDarkTheme(_ mode: ThemeMode, systemDark: Bool) -> Bool {
	switch mode {
	case .system: return systemDark
	case .light: return false
	case .dark: return true
	}
}

private struct VniDropColorsKey: EnvironmentKey {
	static let defaultValue = VniDropColors.light
}

extension EnvironmentValues {
	/// Semantic VniDrop tokens for the active theme. Read with
	/// `@Environment(\.vniColors) private var colors`.
	var vniColors: VniDropColors {
		get { self[VniDropColorsKey.self] }
		set { self[VniDropColorsKey.self] = newValue }
	}
}

/// Provides the semantic token set matching the resolved light/dark theme to the
/// whole subtree. Apply once near the app root.
struct VniDropTheme: ViewModifier {
	let isDark: Bool

	func body(content: Content) -> some View {
		let colors: VniDropColors = isDark ? .dark : .light
		content
			.environment(\.vniColors, colors)
			.tint(colors.accent)
	}
}

#if os(iOS)
extension ThemeMode {
	/// Window-level style override (`.unspecified` follows the system).
	var userInterfaceStyle: UIUserInterfaceStyle {
		switch self {
		case .system: return .unspecified
		case .light: return .light
		case .dark: return .dark
		}
	}
}

/// Sets the hosting window's `overrideUserInterfaceStyle`. Unlike
/// `preferredColorScheme`, which an already-presented sheet ignores until it is
/// dismissed, UIKit applies the window override to every presented controller at once.
struct WindowInterfaceStyle: UIViewRepresentable {
	let style: UIUserInterfaceStyle

	func makeUIView(context: Context) -> StyleApplyingView { StyleApplyingView() }

	func updateUIView(_ view: StyleApplyingView, context: Context) {
		view.style = style
	}

	final class StyleApplyingView: UIView {
		var style: UIUserInterfaceStyle = .unspecified {
			didSet { window?.overrideUserInterfaceStyle = style }
		}

		override func didMoveToWindow() {
			super.didMoveToWindow()
			window?.overrideUserInterfaceStyle = style
		}
	}
}
#endif

/// Applies the user's theme choice to a scene's root: the colour-scheme override
/// plus the matching VniDrop tokens and tint. Each scene (the main window and the
/// macOS Settings window) applies it once.
struct AppTheme: ViewModifier {
	let mode: ThemeMode

	#if os(iOS)
	@Environment(\.colorScheme) private var colorScheme

	func body(content: Content) -> some View {
		// The window override drives `colorScheme`, so it is already resolved here.
		content
			.modifier(VniDropTheme(isDark: colorScheme == .dark))
			.background(WindowInterfaceStyle(style: mode.userInterfaceStyle))
	}
	#else
	func body(content: Content) -> some View {
		content
			.modifier(VniDropTheme(isDark: resolveDarkTheme(mode, systemDark: systemDark)))
			.preferredColorScheme(mode.preferredColorScheme)
	}

	private var systemDark: Bool {
		NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
	}
	#endif
}

extension View {
	func appTheme(_ mode: ThemeMode) -> some View {
		modifier(AppTheme(mode: mode))
	}
}
