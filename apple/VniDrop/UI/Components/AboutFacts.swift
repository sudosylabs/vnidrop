import Foundation

/// What VniDrop is and isn't, listed on the About page on every Apple platform.
enum AboutFacts {
	static let isItems: [String.LocalizationValue] = [
		L10n.About.isDirect, L10n.About.isEncrypted, L10n.About.isInControl, L10n.About.isNoAccount, L10n.About.isOpen,
	]
	static let isntItems: [String.LocalizationValue] = [
		L10n.About.isntCloud, L10n.About.isntPublic, L10n.About.isntSync,
	]
}
