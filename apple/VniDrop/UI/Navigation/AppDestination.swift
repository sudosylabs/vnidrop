import Foundation
import SFSafeSymbols

/// Top-level places. Send and Receive are actions on Transfers, so the screen
/// people return to shows what is running.
enum AppDestination: String, CaseIterable, Identifiable {
	case transfers
	case savedDevices
	case settings

	var id: String { rawValue }

	/// Places shown in the iOS tab bar / iPad sidebar, or the macOS window sidebar.
	/// Settings on macOS is the standard Settings scene (⌘,), not a sidebar item.
	static var navigationCases: [AppDestination] {
		#if os(macOS)
		[.transfers, .savedDevices]
		#else
		allCases
		#endif
	}

	var labelKey: String.LocalizationValue {
		switch self {
		case .transfers: return L10n.Linux.transfers
		case .savedDevices: return L10n.Nav.savedDevices
		case .settings: return L10n.Nav.settings
		}
	}

	var systemSymbol: SFSymbol {
		switch self {
		case .transfers: return .arrowUpArrowDown
		case .savedDevices: return .macbookAndIphone
		case .settings: return .gearshape
		}
	}
}

/// Which part of a list-and-details screen to draw. The macOS window gives the
/// list and the details their own split-view columns; elsewhere one view draws both.
enum SplitColumn {
	case whole
	case list
	case detail
}
