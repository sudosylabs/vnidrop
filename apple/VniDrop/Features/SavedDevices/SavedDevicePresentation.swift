import SwiftUI
import SFSafeSymbols

/// Shared presentation helpers for the saved-device surfaces.

extension SavedDeviceModel {
	/// `localLabel`, else the peer's untrusted display-name hint, else a generic
	/// placeholder. Never falls back to the endpoint ID, which stays diagnostic.
	var displayName: String {
		displayNameOrNil ?? String(localized: L10n.Saved.devicesUnnamed)
	}

	/// "Last seen 3 hours ago" from the last authenticated connection; nil before any.
	func lastSeenText(now: Date = .now) -> String? {
		// The core stores Unix milliseconds.
		guard let lastAuthenticatedAt else { return nil }
		let date = Date(timeIntervalSince1970: TimeInterval(lastAuthenticatedAt) / 1000)
		let formatter = RelativeDateTimeFormatter()
		formatter.dateTimeStyle = .named
		return L10n.Saved.devicesLastSeen(time: formatter.localizedString(for: date, relativeTo: now))
	}
}

extension TargetedTransferStateModel {
	var label: String {
		switch self {
		case .preparing: return String(localized: L10n.Status.preparing)
		case .offering: return String(localized: L10n.Status.offering)
		case .awaitingApproval: return String(localized: L10n.Status.awaitingApproval)
		case .approved: return String(localized: L10n.Status.approved)
		case .connecting: return String(localized: L10n.Status.connecting)
		case .transferring: return String(localized: L10n.Status.transferring)
		case .interrupted: return String(localized: L10n.Status.interrupted)
		case .completed: return String(localized: L10n.Status.completed)
		case .declined: return String(localized: L10n.Status.declined)
		case .cancelled: return String(localized: L10n.Status.cancelled)
		case .failed: return String(localized: L10n.Status.failed)
		// Deleted transfers are filtered out of the snapshot; label it defensively
		// rather than crashing if one ever reaches the UI.
		case .deleted: return String(localized: L10n.Status.cancelled)
		}
	}

	var tone: PillTone {
		switch self {
		case .completed: return .success
		case .failed, .declined: return .destructive
		case .interrupted: return .warning
		case .transferring, .connecting, .approved: return .brand
		default: return .neutral
		}
	}
}

/// A device ID, collapsed by default: people know devices by name, and the ID is
/// only for support and troubleshooting.
struct TechnicalDetails: View {
	let endpointId: String

	var body: some View {
		DisclosureGroup(String(localized: L10n.Device.technicalDetails)) {
			#if os(iOS)
			IOSCopyableId(value: endpointId)
			#else
			VStack(alignment: .leading, spacing: 4) {
				Text(String(localized: L10n.Device.idLabel))
					.font(.footnote)
				Text(verbatim: endpointId)
					.font(.footnote.monospaced())
					.textSelection(.enabled)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.foregroundStyle(.secondary)
			#endif
		}
		#if os(iOS)
		.disclosureGroupStyle(GreyChevronDisclosureStyle())
		#endif
	}
}

#if os(iOS)
/// The whole ID, unbroken, as on the Mac: people paste and compare it rather than
/// read it out, so grouping it adds nothing and breaks a search for it.
private struct IOSCopyableId: View {
	let value: String
	@State private var copied = false

	var body: some View {
		HStack(alignment: .top, spacing: 12) {
			VStack(alignment: .leading, spacing: 4) {
				Text(String(localized: L10n.Device.idLabel))
					.font(.footnote)
					.foregroundStyle(.secondary)
				CharacterWrappedText(value: value)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			Button(action: copy) {
				Image(systemSymbol: copied ? .checkmark : .docOnDoc)
					.contentTransition(.symbolEffect(.replace))
					.foregroundStyle(copied ? AnyShapeStyle(.green) : AnyShapeStyle(.tint))
					.frame(minWidth: 44, minHeight: 44)
			}
			.buttonStyle(.plain)
			.accessibilityLabel(String(localized: L10n.Button.copy))
		}
	}

	private func copy() {
		UIPasteboard.general.string = value
		copied = true
		Task {
			try? await Task.sleep(for: .seconds(1.5))
			copied = false
		}
	}
}

/// Breaks a long ID at any character. `Text` would hyphenate it, and a hyphen
/// that is not in the ID makes two copies look different when compared.
private struct CharacterWrappedText: UIViewRepresentable {
	let value: String

	func makeUIView(context: Context) -> UILabel {
		let label = UILabel()
		label.numberOfLines = 0
		label.lineBreakMode = .byCharWrapping
		label.font = UIFont.monospacedSystemFont(
			ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize, weight: .regular)
		label.adjustsFontForContentSizeCategory = true
		label.textColor = .label
		label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		return label
	}

	func updateUIView(_ label: UILabel, context: Context) {
		label.text = value
		label.accessibilityLabel = value
	}

	func sizeThatFits(_ proposal: ProposedViewSize, uiView label: UILabel, context: Context) -> CGSize? {
		let width = proposal.width ?? UIView.layoutFittingExpandedSize.width
		let height = label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
		return CGSize(width: width, height: height)
	}
}

/// The system arrow ignores `.tint` and draws in the label colour; a grey one
/// matches the navigation arrows in the rows around it.
private struct GreyChevronDisclosureStyle: DisclosureGroupStyle {
	func makeBody(configuration: Configuration) -> some View {
		Button {
			withAnimation { configuration.isExpanded.toggle() }
		} label: {
			HStack {
				configuration.label
				Spacer()
				Image(systemSymbol: .chevronRight)
					.font(.footnote.weight(.semibold))
					.foregroundStyle(Color(.tertiaryLabel))
					.rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
			}
			.contentShape(.rect)
		}
		.buttonStyle(.plain)
		if configuration.isExpanded {
			configuration.content
		}
	}
}
#endif

/// The SF Symbol for a device, from the platform its app reported. Phones and
/// computers get their own shapes; a peer too old to say gets a generic one,
/// never a guess from its name.
extension DeviceKindModel {
	/// Peers too old to report a shape keep the icon their platform alone gave.
	/// Apple product symbols are only used for Apple devices.
	var symbol: SFSymbol {
		switch (platform, formFactor) {
		case (.ios, .tablet): return .ipad
		case (.ios, _): return .iphone
		case (.macos, .desktop): return .desktopcomputer
		case (.macos, _): return .laptopcomputer
		case (.android, _): return .smartphone
		case (.windows, .laptop), (.linux, .laptop): return .laptopcomputer
		case (.windows, _), (.linux, _): return .desktopcomputer
		case (.unknown, .phone), (.unknown, .tablet): return .smartphone
		case (.unknown, .laptop): return .laptopcomputer
		case (.unknown, .desktop): return .desktopcomputer
		case (.unknown, .unknown): return .laptopcomputerAndIphone
		}
	}
}

extension DevicePlatformModel {
	/// Product names, the same in every language; nil when the peer sent none.
	var displayName: String? {
		switch self {
		case .android: return "Android"
		case .ios: return "iOS"
		case .macos: return "macOS"
		case .linux: return "Linux"
		case .windows: return "Windows"
		case .unknown: return nil
		}
	}
}
