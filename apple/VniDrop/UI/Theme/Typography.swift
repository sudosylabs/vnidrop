import SwiftUI

/// Semantic text styles. All follow Dynamic Type (iOS) and the system text size
/// (macOS); the platform split mirrors the canvas, where macOS runs 13 pt body
/// text and iOS 17 pt.
enum VniType {
	/// Detail headers such as a transfer or device name.
	#if os(macOS)
	static let titleLarge = Font.title.weight(.semibold)
	#else
	static let titleLarge = Font.title2.weight(.bold)
	#endif
	static let bodyLarge = Font.body
	static let bodySmall = Font.footnote
	static let labelSmall = Font.caption.weight(.medium)
	/// First line of a list row.
	static let rowTitle = Font.body.weight(.semibold)
	/// Secondary line of a list row.
	#if os(macOS)
	static let rowDetail = Font.caption
	#else
	static let rowDetail = Font.footnote
	#endif
}
