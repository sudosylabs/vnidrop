#if os(macOS)
import SFSafeSymbols
import SwiftUI

// Every Mac sheet is built from this one layout, so titles and buttons sit in
// the same place everywhere: an optional icon and a centred title and message
// on top, the sheet's own content, then its buttons side by side at equal
// width along the bottom, as macOS 26 alerts lay them out.

/// A sheet's frame: header, content, and the button row.
struct MacSheet<Icon: View, Content: View, Actions: View>: View {
	let title: String
	var message: String?
	var width: CGFloat = 420
	@ViewBuilder let icon: Icon
	@ViewBuilder let content: Content
	@ViewBuilder let actions: Actions

	var body: some View {
		VStack(spacing: 0) {
			VStack(spacing: 6) {
				icon
					.padding(.bottom, 6)
				Text(title)
					.font(.system(size: 15, weight: .semibold))
					.multilineTextAlignment(.center)
					.fixedSize(horizontal: false, vertical: true)
				if let message {
					Text(message)
						.font(.callout)
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
						.fixedSize(horizontal: false, vertical: true)
				}
			}
			.frame(maxWidth: .infinity)
			.padding(.horizontal, 24)
			.padding(.top, 24)
			.padding(.bottom, 16)

			content
				.frame(maxWidth: .infinity)

			HStack(spacing: 10) {
				actions
			}
			.buttonSizing(.flexible)
			.controlSize(.large)
			.padding(.horizontal, 20)
			.padding(.top, 16)
			.padding(.bottom, 20)
		}
		.frame(width: width)
	}
}

extension MacSheet where Icon == EmptyView {
	init(
		title: String,
		message: String? = nil,
		width: CGFloat = 420,
		@ViewBuilder content: () -> Content,
		@ViewBuilder actions: () -> Actions
	) {
		self.title = title
		self.message = message
		self.width = width
		self.icon = EmptyView()
		self.content = content()
		self.actions = actions()
	}
}

/// The header icon most sheets use: a symbol in the accent colour.
struct MacSheetSymbol: View {
	let symbol: SFSymbol

	var body: some View {
		Image(systemSymbol: symbol)
			.font(.system(size: 30, weight: .regular))
			.foregroundStyle(.tint)
			.frame(height: 36)
			.accessibilityHidden(true)
	}
}
#endif
