import SFSafeSymbols
import SwiftUI

/// Transfers split into what is running and what has finished, each in core order.
struct TransferSections: Equatable {
	let now: [Transfer]
	let earlier: [Transfer]

	init(_ transfers: [Transfer]) {
		now = transfers.filter { $0.status.isActive }
		earlier = transfers.filter { !$0.status.isActive }
	}

	var isEmpty: Bool { now.isEmpty && earlier.isEmpty }
}

extension TransferStatus {
	/// Still preparing, sharing or receiving: listed under Now.
	var isActive: Bool {
		switch self {
		case .importing, .sharing, .receiving: return true
		case .done, .failed, .cancelled, .stopped: return false
		}
	}
}

/// One transfer in either direction: its artwork, name and status, and a bar
/// while bytes move. A failure adds a red warning glyph to the status.
struct TransferRow: View {
	@Environment(\.vniColors) private var colors
	let presentation: TransferPresentation
	let thumbnail: Data?
	let glyph: TransferGlyph
	let opensDetails: Bool
	var date: Date?

	var body: some View {
		#if os(macOS)
		macBody
		#else
		phoneBody
		#endif
	}

	#if os(macOS)
	/// Mail-style: a 32 pt thumbnail, the name in bold with the percent or date
	/// trailing, the status below and a thin bar while bytes move.
	private var macBody: some View {
		HStack(spacing: 10) {
			TransferArtwork(thumbnail: thumbnail, glyph: glyph, size: 32, cornerRadius: 6)
			VStack(alignment: .leading, spacing: 0) {
				HStack(alignment: .firstTextBaseline, spacing: 8) {
					Text(presentation.title)
						.fontWeight(.semibold)
						.lineLimit(1)
					Spacer(minLength: 0)
					trailing
						.font(.subheadline.monospacedDigit())
						.foregroundStyle(.secondary)
				}
				HStack(spacing: 4) {
					if presentation.isFailure {
						Image(systemSymbol: .exclamationmarkTriangleFill)
							.imageScale(.small)
							.foregroundStyle(.orange)
					}
					Text(presentation.status)
				}
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.lineLimit(1)
				if presentation.isLive {
					bar.controlSize(.mini).padding(.top, 5)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.padding(.vertical, 6)
		.contentShape(Rectangle())
		.accessibilityElement(children: .combine)
	}

	@ViewBuilder
	private var trailing: some View {
		if let percent = presentation.percentText {
			Text(percent)
				.contentTransition(.numericText())
				.animation(.smooth, value: presentation.fraction)
		} else if let date {
			Text(TransferRow.dateLabel(date))
		}
	}
	#endif

	/// The time today, “Yesterday”, a weekday within the week, then the day and
	/// month, as Mail labels its rows.
	static func dateLabel(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
		let style = Date.FormatStyle(
			locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
		if calendar.isDate(date, inSameDayAs: now) {
			return date.formatted(style.hour().minute())
		}
		let days = calendar.dateComponents(
			[.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
		).day ?? 0
		if days == 1 {
			// Not DateFormatter's relative formatting: it measures from the real
			// clock, so a label for another `now` came out as a plain date.
			let formatter = RelativeDateTimeFormatter()
			formatter.calendar = calendar
			formatter.locale = calendar.locale ?? .current
			formatter.dateTimeStyle = .named
			formatter.formattingContext = .beginningOfSentence
			return formatter.localizedString(from: DateComponents(day: -1))
		}
		if days > 1 && days < 7 {
			return date.formatted(style.weekday(.abbreviated))
		}
		return date.formatted(style.day().month(.abbreviated))
	}

	private var phoneBody: some View {
		HStack(spacing: 12) {
			TransferArtwork(thumbnail: thumbnail, glyph: glyph, size: 40, cornerRadius: 7)
			VStack(alignment: .leading, spacing: 2) {
				Text(presentation.title)
					.font(.body)
					.lineLimit(1)
				statusLine
				if presentation.isLive {
					bar.padding(.top, 5)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			if opensDetails {
				Image(systemSymbol: .chevronForward)
					.font(.footnote.weight(.semibold))
					.foregroundStyle(.tertiary)
			}
		}
		.padding(.vertical, 2)
		.contentShape(Rectangle())
		.accessibilityElement(children: .combine)
	}

	@ViewBuilder
	private var statusLine: some View {
		HStack(spacing: 4) {
			if presentation.isFailure {
				Image(systemSymbol: .exclamationmarkTriangle)
					.imageScale(.small)
			}
			Text(presentation.statusWithPercent)
				.contentTransition(.numericText())
				.animation(.smooth, value: presentation.fraction)
		}
		.font(.subheadline)
		.foregroundStyle(presentation.isFailure ? AnyShapeStyle(colors.danger) : AnyShapeStyle(.secondary))
		.lineLimit(1)
	}

	@ViewBuilder
	private var bar: some View {
		if let value = presentation.fraction {
			ProgressView(value: value)
				.animation(.smooth, value: value)
		} else {
			ProgressView().progressViewStyle(.linear)
		}
	}
}

private extension View {
	/// Asks before a share started from a list or menu stops, as the details do.
	func stopSharingConfirmation(target: Binding<Transfer?>, model: SendModel) -> some View {
		confirmationDialog(
			String(localized: L10n.Send.stopSharingTitle),
			isPresented: Binding(get: { target.wrappedValue != nil }, set: { if !$0 { target.wrappedValue = nil } }),
			titleVisibility: .visible,
			presenting: target.wrappedValue
		) { transfer in
			Button(String(localized: L10n.Send.stopSharing), role: .destructive) {
				model.stopSharing(transferId: transfer.transferId)
			}
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
		} message: { _ in
			Text(String(localized: L10n.Send.stopSharingDescription))
		}
	}
}
