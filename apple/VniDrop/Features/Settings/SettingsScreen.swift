import SwiftUI
import SFSafeSymbols

func relayModeLabel(_ mode: RelayPreferenceMode) -> String {
	switch mode {
	case .automatic: return String(localized: L10n.Relay.modeAutomatic)
	case .strictCustom: return String(localized: L10n.Relay.modeCustom)
	case .customWithDirectFallback: return String(localized: L10n.Relay.modeCustomDirectFallback)
	case .localOnly: return String(localized: L10n.Relay.modeLocalOnly)
	}
}

func relayModeDescription(_ mode: RelayPreferenceMode) -> String.LocalizationValue {
	switch mode {
	case .automatic: return L10n.Relay.modeAutomaticDescription
	case .strictCustom: return L10n.Relay.modeCustomDescription
	case .customWithDirectFallback: return L10n.Relay.modeCustomDirectFallbackDescription
	case .localOnly: return L10n.Relay.modeLocalOnlyDescription
	}
}

func relayModeFooter(_ mode: RelayPreferenceMode) -> String {
	let description = String(localized: relayModeDescription(mode))
	switch mode {
	case .localOnly:
		return description
	case .automatic, .strictCustom, .customWithDirectFallback:
		return description + " " + String(localized: L10n.Relay.privacyFollowUp)
	}
}

func themeModeLabel(_ mode: ThemeMode) -> String {
	switch mode {
	case .system: return String(localized: L10n.Appearance.systemMode)
	case .light: return String(localized: L10n.Appearance.lightMode)
	case .dark: return String(localized: L10n.Appearance.darkMode)
	}
}
