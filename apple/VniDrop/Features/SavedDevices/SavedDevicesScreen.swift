import SwiftUI
import SFSafeSymbols

/// Saved devices: decisions waiting on this device, then the devices it trusts.
/// A device's details are pushed on phones and shown beside the list on wider
/// windows. Targeted transfers belong to a device and are reachable only there.
struct SavedDevicesScreen: View {
	@ObservedObject var model: SavedDevicesModel
	let windowClass: WindowClass
	var column: SplitColumn = .whole

	private var state: SavedDevicesState { model.state }
	private var showsDetailBeside: Bool { windowClass != .phone && state.selectedPeerId != nil }

	var body: some View {
		switch column {
		case .whole: wholeScreen
		case .list: listColumn
		case .detail: detailColumn
		}
	}

	private var listColumn: some View {
		Group {
			if state.isLoading && state.isEmpty {
				loadingState
			} else if state.loadFailed && state.isEmpty {
				failedState
			} else if state.isEmpty {
				emptyState
			} else {
				deviceList
			}
		}
		.navigationTitle(Text(String(localized: L10n.Nav.savedDevices)))
		#if os(macOS)
		.navigationSubtitle(listSubtitle)
		#endif
	}

	private var detailColumn: some View {
		ZStack {
			if let peerId = state.selectedPeerId {
				SavedDeviceDetail(model: model, windowClass: windowClass)
					.id(peerId)
					.transition(.opacity)
			} else {
				Color.clear
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
		.animation(.easeInOut(duration: 0.18), value: state.selectedPeerId)
	}

	/// "1 request · 3 saved": what is waiting, then how many devices are kept.
	private var listSubtitle: String {
		let requests = state.attentionCount
		let saved = state.savedDevices.count
		switch (requests, saved) {
		case (0, 0): return ""
		case (0, let saved): return L10n.Saved.devicesSavedCount(count: saved)
		case (let requests, 0): return L10n.Saved.devicesRequestCount(count: requests)
		case (let requests, let saved):
			return L10n.Format.separatedPair(
				first: L10n.Saved.devicesRequestCount(count: requests),
				second: L10n.Saved.devicesSavedCount(count: saved))
		}
	}

	private var wholeScreen: some View {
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
			.navigationTitle(Text(String(localized: L10n.Nav.savedDevices)))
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
						.tag(relationship.remoteEndpointId)
					}
					ForEach(state.pendingEligibilities) { eligibility in
						EligibilityRow(
							eligibility: eligibility,
							busy: state.busyPeerIds.contains(eligibility.peerEndpointId),
							onRemember: { model.rememberEligible(eligibility.peerEndpointId) },
							onDecline: { model.declineEligible(eligibility.peerEndpointId) }
						)
						.tag(eligibility.peerEndpointId)
					}
				} header: {
					Text(String(localized: L10n.Saved.devicesAttentionTitle))
				}
			}

			if !state.savedDevices.isEmpty {
				Section {
					ForEach(state.savedDevices) { device in
						HStack(spacing: 12) {
							Button { model.openDevice(device.endpointId) } label: {
								SavedDeviceRow(
									device: device,
									transfers: state.transfers(for: device.endpointId),
									busy: state.busyPeerIds.contains(device.endpointId)
								)
							}
							.buttonStyle(.plain)
							#if os(iOS)
							Menu { deviceMenu(device) } label: {
								Image(systemSymbol: .ellipsis)
									.font(.body.weight(.semibold))
									.frame(width: 32, height: 44)
									.contentShape(Rectangle())
							}
							.menuStyle(.button)
							.buttonStyle(.borderless)
							.accessibilityLabel(L10n.Saved.devicesMoreActions(device: device.displayName))
							#endif
						}
						.frame(minHeight: 44)
						.tag(device.endpointId)
						.contextMenu { deviceMenu(device) }
						.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 38 }
						#if os(macOS)
						.listRowSeparator(.hidden)
						#endif
					}
				} header: {
					Text(String(localized: L10n.Saved.devicesSectionSaved))
				} footer: {
					Text(String(localized: L10n.Saved.devicesEmptyApprovalNote))
						#if os(macOS)
						.font(.subheadline.weight(.regular))
						.foregroundStyle(.secondary)
						#endif
				}
			}
		}
		#if os(iOS)
		.listStyle(.insetGrouped)
		.headerProminence(.increased)
		#endif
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
				Image(systemSymbol: .macbookAndIphone)
			}
		} description: {
			Text(String(localized: L10n.Saved.devicesEmpty))
			Text(String(localized: L10n.Saved.devicesEmptyApprovalNote))
		}
		#if os(iOS)
		// The other tabs are grouped lists; without this the page turns white on switching.
		.background(Color(.systemGroupedBackground))
		#endif
	}
}

// MARK: - Rows

private struct SavedDeviceRow: View {
	let device: SavedDeviceModel
	let transfers: [SavedDeviceTransferItem]
	let busy: Bool

	var body: some View {
		HStack(spacing: 12) {
			DeviceGlyph(symbol: device.remotePlatform.symbol, tone: needsAction ? .orange : .secondary)
			VStack(alignment: .leading, spacing: 2) {
				Text(device.displayName)
					.font(DeviceRowType.title)
					.lineLimit(1)
				if let summary {
					Text(summary)
						.font(DeviceRowType.detail)
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			if busy {
				ProgressView().controlSize(.small)
			}
		}
		.frame(minHeight: 40)
		.contentShape(Rectangle())
	}

	private var interrupted: Int { transfers.filter { $0.state == .interrupted }.count }
	private var waiting: Int { transfers.filter { $0.state == .awaitingApproval }.count }
	private var needsAction: Bool { interrupted + waiting > 0 }

	/// What needs doing with this device; when all is settled, when it last connected.
	private var summary: String? {
		switch (interrupted, waiting) {
		case (0, 0): return device.lastSeenText()
		case (let count, 0): return L10n.Saved.devicesInterruptedCount(count: count)
		case (0, let count): return L10n.Saved.devicesWaitingApprovalCount(count: count)
		case (let first, let second):
			return L10n.Format.separatedPair(
				first: L10n.Saved.devicesInterruptedCount(count: first),
				second: L10n.Saved.devicesWaitingApprovalCount(count: second))
		}
	}
}

/// A relationship awaiting consent. An incoming request gets Decline and Accept;
/// an outgoing request is informational until the peer answers.
private struct PendingRelationshipRow: View {
	let relationship: DeviceRelationshipModel
	let name: String?
	let busy: Bool
	let onAccept: () -> Void
	let onDecline: () -> Void

	private var isIncoming: Bool { relationship.state == .pendingIncoming }

	var body: some View {
		AttentionRow(
			symbol: .display,
			name: name ?? String(localized: L10n.Saved.devicesUnnamed),
			detail: String(localized: isIncoming ? L10n.Saved.devicesPendingIncoming : L10n.Saved.devicesPendingOutgoing),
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
			symbol: .display,
			name: eligibility.remoteDisplayName ?? String(localized: L10n.Saved.devicesUnnamed),
			detail: String(localized: L10n.Saved.devicesEligibilityTitle),
			busy: busy,
			action: (L10n.Saved.devicesRememberAction, onRemember),
			onDecline: onDecline
		)
	}
}

/// A decision row: what the peer wants, then its answers beneath, so both
/// stay visible without a swipe.
private struct AttentionRow: View {
	let symbol: SFSymbol
	let name: String
	let detail: String
	let busy: Bool
	let action: (title: String.LocalizationValue, run: () -> Void)?
	let onDecline: (() -> Void)?

	/// The Mac answers a request in the inspector once its row is selected, so the
	/// row only names it; phones answer in place.
	private var showsActions: Bool {
		#if os(macOS)
		false
		#else
		true
		#endif
	}

	var body: some View {
		HStack(alignment: .top, spacing: 12) {
			DeviceGlyph(symbol: symbol, tone: .secondary)
			VStack(alignment: .leading, spacing: 2) {
				Text(name).font(DeviceRowType.title).lineLimit(1)
				Text(detail).font(DeviceRowType.detail).foregroundStyle(.secondary)
				if busy {
					ProgressView().controlSize(.small).padding(.top, 10)
				} else if showsActions, action != nil || onDecline != nil {
					HStack(spacing: 10) {
						if let onDecline {
							Button(String(localized: L10n.Saved.devicesDeclineAction), action: onDecline)
								.buttonStyle(.bordered)
								.tint(.primary)
						}
						if let action {
							Button(String(localized: action.title), action: action.run)
								.prominentButtonStyle()
						}
					}
					.font(.subheadline.weight(.semibold))
					.buttonBorderShape(.capsule)
					.padding(.top, 10)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.padding(.vertical, 4)
		.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 38 }
		#if os(macOS)
		.listRowSeparator(.hidden)
		#endif
	}
}

/// The plain device symbol the canvas leads every device row with.
private struct DeviceGlyph: View {
	let symbol: SFSymbol
	let tone: Color

	var body: some View {
		Image(systemSymbol: symbol)
			.font(.title3)
			.foregroundStyle(tone)
			.frame(width: 26)
			.accessibilityHidden(true)
	}
}

/// Device rows follow the system list type on iPhone and iPad (body over
/// subheadline); the Mac keeps the denser shared row type.
private enum DeviceRowType {
	#if os(iOS)
	static let title = Font.body
	static let detail = Font.subheadline
	#else
	static let title = VniType.rowTitle
	static let detail = VniType.rowDetail
	#endif
}
