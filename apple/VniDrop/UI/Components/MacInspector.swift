#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI

// The Mac inspector's parts, modelled on Finder's preview pane: a hero (icon,
// name, facts), a row of round quick actions, then flat sections split by
// hairlines. Every inspector page is built from these, so sizes cannot drift.

/// The inspector page: hero and actions on top, sections below, scrolling as one.
struct MacInspectorPage<Accessory: View, Content: View>: View {
	/// The same artwork the transfer list shows, so the two always match.
	let thumbnail: Data?
	let glyph: TransferGlyph
	let title: String
	let subtitle: String
	let actions: [MacQuickAction]
	/// A control that belongs to the transfer as a whole, under the subtitle.
	@ViewBuilder let accessory: Accessory
	@ViewBuilder let content: Content

	var body: some View {
		ScrollView {
			VStack(spacing: 0) {
				VStack(spacing: 0) {
					TransferArtwork(thumbnail: thumbnail, glyph: glyph, size: 64, cornerRadius: 14)
					Text(title)
						.font(.system(size: 15, weight: .semibold))
						.multilineTextAlignment(.center)
						.lineLimit(2)
						.padding(.top, 8)
					Text(subtitle)
						.font(.caption)
						.foregroundStyle(.secondary)
						.padding(.top, 2)
					accessory
						.padding(.top, 6)
				}
				.frame(maxWidth: .infinity)
				.padding(.horizontal, 16)
				.padding(.top, 22)
				.padding(.bottom, 12)
				if !actions.isEmpty {
					HStack(alignment: .top, spacing: 22) {
						ForEach(actions) { MacQuickActionButton(action: $0) }
					}
					.padding(.horizontal, 16)
					.padding(.bottom, 16)
				}
				content
			}
		}
		.scrollBounceBehavior(.basedOnSize)
	}
}

extension MacInspectorPage where Accessory == EmptyView {
	init(
		thumbnail: Data?,
		glyph: TransferGlyph,
		title: String,
		subtitle: String,
		actions: [MacQuickAction],
		@ViewBuilder content: () -> Content
	) {
		self.init(
			thumbnail: thumbnail, glyph: glyph, title: title, subtitle: subtitle,
			actions: actions, accessory: { EmptyView() }, content: content)
	}
}

struct MacQuickAction: Identifiable {
	let title: String
	let symbol: SFSymbol
	var isDestructive = false
	var isEnabled = true
	let run: () -> Void

	var id: String { title }
}

/// A 32 pt round button with its name in 11 pt beneath, like the buttons under
/// a file in Finder's preview pane.
private struct MacQuickActionButton: View {
	let action: MacQuickAction

	var body: some View {
		Button(action: action.run) {
			VStack(spacing: 4) {
				Image(systemSymbol: action.symbol)
					.font(.system(size: 14, weight: .medium))
					.foregroundStyle(action.isDestructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
					.frame(width: 32, height: 32)
					.background(.fill.secondary, in: Circle())
					.overlay(Circle().strokeBorder(.separator, lineWidth: 0.5))
				Text(action.title)
					.font(.caption)
					.foregroundStyle(.secondary)
					.lineLimit(1)
			}
			.frame(minWidth: 44)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.disabled(!action.isEnabled)
		.opacity(action.isEnabled ? 1 : 0.4)
		.accessibilityLabel(action.title)
	}
}

/// A flat section under a hairline: a 13 pt semibold title with an optional
/// note on the right, then its rows.
struct MacInspectorSection<Content: View>: View {
	let title: String?
	var aside: String?
	@ViewBuilder let content: Content

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			if let title {
				HStack(alignment: .firstTextBaseline) {
					Text(title).fontWeight(.semibold)
					Spacer(minLength: 8)
					if let aside {
						Text(aside).font(.caption).foregroundStyle(.secondary)
					}
				}
				.padding(.bottom, 4)
			}
			content
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(.horizontal, 16)
		.padding(.vertical, title == nil ? 12 : 10)
		.overlay(alignment: .top) { Divider() }
	}
}

/// A 28 pt row: an optional leading icon, a label, and a trailing value or controls.
struct MacInspectorRow<Leading: View, Trailing: View>: View {
	let label: String
	@ViewBuilder let leading: Leading
	@ViewBuilder let trailing: Trailing

	var body: some View {
		HStack(spacing: 8) {
			leading
			Text(label)
				.lineLimit(1)
				.truncationMode(.middle)
				.frame(maxWidth: .infinity, alignment: .leading)
			trailing
				.foregroundStyle(.secondary)
				.lineLimit(1)
		}
		.frame(minHeight: 28)
	}
}

/// A fact: the label in secondary text on the left, its value on the right.
struct MacInspectorFact<Value: View>: View {
	let label: String
	@ViewBuilder let value: Value

	var body: some View {
		HStack(spacing: 12) {
			Text(label).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
			Spacer(minLength: 0)
			value.lineLimit(1).fixedSize(horizontal: true, vertical: false)
		}
		.frame(minHeight: 26)
	}
}

/// The status block under the actions: what is happening and the percent, a
/// bar while bytes move, and the amounts below.
struct MacInspectorStatus<Title: View>: View {
	@ViewBuilder let title: Title
	var percent: String?
	var fraction: Double?
	var detail: String?

	var body: some View {
		MacInspectorSection(title: nil) {
			VStack(alignment: .leading, spacing: 6) {
				HStack(alignment: .firstTextBaseline) {
					title
					Spacer(minLength: 8)
					if let percent {
						Text(percent)
							.monospacedDigit()
							.foregroundStyle(.secondary)
							.contentTransition(.numericText())
					}
				}
				if let fraction {
					ProgressView(value: fraction)
						.animation(.smooth, value: fraction)
				}
				if let detail {
					Text(detail)
						.font(.caption)
						.monospacedDigit()
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
			}
		}
	}
}
#endif
