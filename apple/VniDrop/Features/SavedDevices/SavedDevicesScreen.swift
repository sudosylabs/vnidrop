import SwiftUI
import SFSafeSymbols

/// Saved devices: decisions waiting on this device, then the devices it trusts.
/// A device's details are pushed on phones and shown beside the list on wider
/// windows. Targeted transfers belong to a device and are reachable only there.
struct SavedDevicesScreen: View {
	@ObservedObject var model: SavedDevicesModel
	let windowClass: WindowClass

	private var state: SavedDevicesState { model.state }
	private var showsDetailBeside: Bool { windowClass != .phone && state.selectedPeerId != nil }

	var body: some View {
		NavigationStack {
			Group {
				if state.isLoading && state.isEmpty {
					loadingState
				} else if state.loadFailed && state.isEmpty {
					failedState
				} else if state.isEmpty {
					emptyState
				} else if showsDetailBeside {
					HStack(spacing: 0) {
						deviceList.frame(width: 340)
						Divider()
						SavedDeviceDetail(model: model, windowClass: windowClass)
							.frame(maxWidth: .infinity, maxHeight: .infinity)
					}
				} else {
					deviceList
				}
			}
			.navigationTitle(Text(String(localized: L10n.Saved.devicesListTitle)))
			.navigationDestination(isPresented: Binding(
				get: { windowClass == .phone && state.selectedPeerId != nil },
				set: { if !$0 { model.closeDevice() } }
			)) {
				SavedDeviceDetail(model: model, windowClass: windowClass)
			}
		}
		// The consent prompts are hosted at the app root, not here: they must be
		// answerable from any tab, not only while this screen is showing.
	}

	// MARK: - List

	private var deviceList: some View {
		List(selection: Binding(
			get: { state.selectedPeerId },
			set: { id in if let id { model.openDevice(id) } else { model.closeDevice() } }
		)) {
			if !state.pendingRelationships.isEmpty || !state.pendingEligibilities.isEmpty {
				Section {
					ForEach(state.pendingRelationships) { relationship in
						PendingRelationshipRow(
							relationship: relationship,
							name: hintName(relationship.remoteEndpointId),
							busy: state.busyPeerIds.contains(relationship.remoteEndpointId),
							onAccept: { model.acceptIncoming(relationship.remoteEndpointId) },
							onDecline: { model.declineIncoming(relationship.remoteEndpointId) }
						)
					}
					ForEach(state.pendingEligibilities) { eligibility in
						EligibilityRow(
							eligibility: eligibility,
							busy: state.busyPeerIds.contains(eligibility.peerEndpointId),
							onRemember: { model.rememberEligible(eligibility.peerEndpointId) },
							onDecline: { model.declineEligible(eligibility.peerEndpointId) }
						)
					}
				} header: {
					Text(String(localized: L10n.Saved.devicesAttentionTitle))
				}
			}

			if !state.savedDevices.isEmpty {
				Section {
					ForEach(state.savedDevices) { device in
						Button { model.openDevice(device.endpointId) } label: {
							SavedDeviceRow(
								device: device,
								transfers: state.transfers(for: device.endpointId),
								busy: state.busyPeerIds.contains(device.endpointId),
								showsChevron: windowClass == .phone
							)
						}
						.buttonStyle(.plain)
						.tag(device.endpointId)
						.contextMenu { deviceMenu(device) }
					}
				} header: {
					Text(String(localized: L10n.Saved.devicesListTitle))
				} footer: {
					Text(String(localized: L10n.Saved.devicesIdentityNote))
				}
			}
		}
	}

	/// The untrusted name hint from a qualifying transfer, the only name an
	/// unsaved peer has; nil when there is none.
	private func hintName(_ peerEndpointId: String) -> String? {
		state.eligibilities.first { $0.peerEndpointId == peerEndpointId }?.remoteDisplayName
	}

	@ViewBuilder
	private func deviceMenu(_ device: SavedDeviceModel) -> some View {
		Button {
			model.openDevice(device.endpointId)
			model.beginSend(to: device.endpointId)
		} label: {
			Label(String(localized: L10n.Saved.devicesSendAction), systemSymbol: .paperplane)
		}
		Button {
			model.openDevice(device.endpointId)
			model.openLabelEditor(device.endpointId)
		} label: {
			Label(String(localized: L10n.Saved.devicesLabelAction), systemSymbol: .pencil)
		}
	}

	// MARK: - Placeholder states

	private var loadingState: some View {
		VStack(spacing: 12) {
			ProgressView()
			Text(String(localized: L10n.Saved.devicesLoading))
				.font(.subheadline)
				.foregroundStyle(.secondary)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	private var failedState: some View {
		ContentUnavailableView {
			Label(String(localized: L10n.Saved.devicesLoadFailed), systemSymbol: .exclamationmarkTriangleFill)
		} actions: {
			Button(String(localized: L10n.Button.retry), action: model.retry)
				.prominentButtonStyle()
		}
	}

	/// First-use state: the only place that explains what a saved device is.
	private var emptyState: some View {
		ContentUnavailableView {
			Label {
				Text(String(localized: L10n.Saved.devicesEmptyTitle))
			} icon: {
				Image(systemSymbol: .macbookAndIphone).foregroundStyle(.tint)
			}
		} description: {
			Text(String(localized: L10n.Saved.devicesEmpty))
			Text(String(localized: L10n.Saved.devicesEmptyApprovalNote))
		}
	}
}

// MARK: - Rows

private struct SavedDeviceRow: View {
	let device: SavedDeviceModel
	let transfers: [SavedDeviceTransferItem]
	let busy: Bool
	let showsChevron: Bool

	var body: some View {
		HStack(spacing: 12) {
			StatusTile(symbol: .macbookAndIphone, tone: needsAction ? .warning : .neutral)
			VStack(alignment: .leading, spacing: 2) {
				Text(device.displayName)
					.font(VniType.rowTitle)
					.lineLimit(1)
				Text(summary)
					.font(VniType.rowDetail)
					.foregroundStyle(.secondary)
					.lineLimit(1)
					.truncationMode(.middle)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			if busy {
				ProgressView().controlSize(.small)
			}
			if showsChevron {
				Image(systemSymbol: .chevronForward)
					.font(.footnote.weight(.semibold))
					.foregroundStyle(.tertiary)
			}
		}
		.contentShape(Rectangle())
	}

	private var interrupted: Int { transfers.filter { $0.state == .interrupted }.count }
	private var waiting: Int { transfers.filter { $0.state == .awaitingApproval }.count }
	private var needsAction: Bool { interrupted + waiting > 0 }

	/// What needs doing with this device, else its ID: the name alone cannot be
	/// trusted to tell two installations apart.
	private var summary: String {
		switch (interrupted, waiting) {
		case (0, 0): return L10n.Device.idShort(deviceId: device.endpointId)
		case (let count, 0): return L10n.Saved.devicesInterruptedCount(count: count)
		case (0, let count): return L10n.Saved.devicesWaitingApprovalCount(count: count)
		case (let first, let second):
			return L10n.Format.separatedPair(
				first: L10n.Saved.devicesInterruptedCount(count: first),
				second: L10n.Saved.devicesWaitingApprovalCount(count: second))
		}
	}
}

/// A relationship awaiting consent. An incoming request gets Accept (Decline by
/// swipe or menu); an outgoing request is informational until the peer answers.
private struct PendingRelationshipRow: View {
	let relationship: DeviceRelationshipModel
	let name: String?
	let busy: Bool
	let onAccept: () -> Void
	let onDecline: () -> Void

	private var isIncoming: Bool { relationship.state == .pendingIncoming }

	var body: some View {
		AttentionRow(
			symbol: .personBadgeClock,
			name: name ?? String(localized: L10n.Saved.devicesUnnamed),
			detail: String(localized: isIncoming ? L10n.Saved.devicesPendingIncoming : L10n.Saved.devicesPendingOutgoing),
			endpointId: relationship.remoteEndpointId,
			busy: busy,
			action: isIncoming ? (L10n.Saved.devicesAcceptPairingAction, onAccept) : nil,
			onDecline: isIncoming ? onDecline : nil
		)
	}
}

/// A peer we completed a transfer with and may ask to pair. Naming it uses the
/// peer's untrusted hint — the only name available before the device is saved.
private struct EligibilityRow: View {
	let eligibility: PairingEligibilityModel
	let busy: Bool
	let onRemember: () -> Void
	let onDecline: () -> Void

	var body: some View {
		AttentionRow(
			symbol: .checkmarkSeal,
			name: eligibility.remoteDisplayName ?? String(localized: L10n.Saved.devicesUnnamed),
			detail: String(localized: L10n.Saved.devicesEligibilityTitle),
			endpointId: eligibility.peerEndpointId,
			busy: busy,
			action: (L10n.Saved.devicesRememberAction, onRemember),
			onDecline: onDecline
		)
	}
}

private struct AttentionRow: View {
	let symbol: SFSymbol
	let name: String
	let detail: String
	let endpointId: String
	let busy: Bool
	let action: (title: String.LocalizationValue, run: () -> Void)?
	let onDecline: (() -> Void)?

	var body: some View {
		HStack(spacing: 12) {
			StatusTile(symbol: symbol, tone: action == nil ? .neutral : .brand)
			VStack(alignment: .leading, spacing: 2) {
				Text(name).font(VniType.rowTitle).lineLimit(1)
				Text(detail).font(VniType.rowDetail).foregroundStyle(.secondary).lineLimit(1)
				EndpointIdLabel(endpointId: endpointId)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			if busy {
				ProgressView().controlSize(.small)
			} else if let action {
				Button(String(localized: action.title), action: action.run)
					.prominentButtonStyle()
					.controlSize(.small)
			}
		}
		.swipeActions(edge: .trailing) { declineButton }
		.contextMenu { declineButton }
		.disabled(busy)
	}

	@ViewBuilder
	private var declineButton: some View {
		if let onDecline {
			Button(String(localized: L10n.Saved.devicesDeclineAction), role: .destructive, action: onDecline)
		}
	}
}
