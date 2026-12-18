import SwiftUI
import SFSafeSymbols

/// One decision in Home's Needs Attention group: who is asking, then both answers beneath
/// the name, so neither needs a swipe or a menu.
struct HomeAttentionRow: View {
	@ObservedObject var model: SavedDevicesModel
	let item: AttentionItem

	private var busy: Bool { model.state.busyPeerIds.contains(item.peerEndpointId) }

	private var detail: String.LocalizationValue {
		switch item.kind {
		case .incomingRequest: L10n.Saved.devicesPendingIncoming
		case .readyToRemember: L10n.Saved.devicesEligibilityTitle
		case .retryOutgoing: L10n.Saved.devicesPendingOutgoing
		}
	}

	private var acceptTitle: String.LocalizationValue {
		switch item.kind {
		case .incomingRequest: L10n.Saved.devicesAcceptPairingAction
		case .readyToRemember: L10n.Saved.devicesRememberAction
		case .retryOutgoing: L10n.Button.retry
		}
	}

	var body: some View {
		HStack(alignment: .top, spacing: 12) {
			#if os(iOS)
			// The Saved Devices glyph, so both groups share one icon column.
			PhoneDeviceGlyph(symbol: model.state.pendingKind(for: item.peerEndpointId).symbol)
				.accessibilityHidden(true)
			#else
			Image(systemSymbol: model.state.pendingKind(for: item.peerEndpointId).symbol)
				.font(.title3)
				.foregroundStyle(.secondary)
				.frame(width: 26)
				.accessibilityHidden(true)
			#endif
			VStack(alignment: .leading, spacing: 2) {
				Text(item.name ?? String(localized: L10n.Saved.devicesUnnamed)).lineLimit(1)
				Text(String(localized: detail))
					.font(.subheadline)
					.foregroundStyle(.secondary)
				if busy {
					ProgressView().controlSize(.small).padding(.top, 8)
				} else {
					HStack(spacing: 10) {
						if item.kind != .retryOutgoing {
							Button(String(localized: L10n.Saved.devicesDeclineAction), action: decline)
								.buttonStyle(.bordered)
						}
						Button(String(localized: acceptTitle), action: accept)
							.buttonStyle(.borderedProminent)
					}
					#if os(macOS)
					.controlSize(.small)
					#endif
					.padding(.top, 8)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.padding(.vertical, 2)
	}

	private func accept() {
		switch item.kind {
		case .incomingRequest: model.acceptIncoming(item.peerEndpointId)
		case .readyToRemember, .retryOutgoing: model.rememberEligible(item.peerEndpointId)
		}
	}

	private func decline() {
		switch item.kind {
		case .incomingRequest: model.declineIncoming(item.peerEndpointId)
		case .readyToRemember: model.declineEligible(item.peerEndpointId)
		case .retryOutgoing: break
		}
	}
}
