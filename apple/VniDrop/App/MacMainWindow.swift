#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI

/// The Mac window, built from Finder's parts: a source-list sidebar (Transfers,
/// then each device), a Finder-style transfers table, and an optional 300 pt
/// inspector for the selected transfer (⌥⌘I). A device opens as a page in place
/// of the table, without the inspector.
struct MacMainWindow: View {
	let session: AppSession
	@ObservedObject var appModel: AppModel
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	@ObservedObject var savedDevicesModel: SavedDevicesModel

	@State private var showsInspector = false
	@State private var searchText = ""

	var body: some View {
		NavigationSplitView {
			sidebar
		} detail: {
			content
				.inspector(isPresented: inspectorBinding) {
					inspector
						.inspectorColumnWidth(300)
				}
				.toolbar { toolbar }
		}
		.onChange(of: transferSelectionKey) { old, new in
			if new != nil {
				showsInspector = true
			} else if old != nil {
				showsInspector = false
			}
		}
	}

	private var showsTransfers: Bool {
		switch appModel.destination {
		case .transfers, .settings: true
		case .savedDevices: false
		}
	}

	/// Device pages fill the window; only the transfers table has an inspector.
	private var inspectorBinding: Binding<Bool> {
		Binding(get: { showsTransfers && showsInspector }, set: { showsInspector = $0 })
	}

	// MARK: Sidebar

	private enum SidebarItem: Hashable {
		case transfers
		case device(String)
	}

	private var devices: SavedDevicesState { savedDevicesModel.state }

	private var sidebar: some View {
		List(selection: sidebarBinding) {
			Label(String(localized: L10n.Linux.transfers), systemSymbol: .arrowUpArrowDown)
				.badge(sendModel.coreState.transfers.filter { $0.status.isActive }.count)
				.tag(SidebarItem.transfers)
			if !devices.pendingRelationships.isEmpty || !devices.pendingEligibilities.isEmpty || !devices.savedDevices.isEmpty {
				Section(String(localized: L10n.Nav.savedDevices)) {
					ForEach(devices.pendingRelationships) { relationship in
						let name = devices.eligibilities.first { $0.peerEndpointId == relationship.remoteEndpointId }?
							.remoteDisplayName
						requestRow(name: name, id: relationship.remoteEndpointId,
							showsTag: relationship.state == .pendingIncoming)
					}
					ForEach(devices.pendingEligibilities) { eligibility in
						requestRow(name: eligibility.remoteDisplayName, id: eligibility.peerEndpointId, showsTag: true)
					}
					ForEach(devices.savedDevices) { device in
						Label(device.displayName, systemSymbol: DeviceSymbol.forName(device.displayNameOrNil))
							.lineLimit(1)
							.tag(SidebarItem.device(device.endpointId))
							.contextMenu {
								Button(String(localized: L10n.Saved.devicesSendAction)) {
									session.startSending(toDevice: device.endpointId)
								}
							}
					}
				}
			}
		}
		.navigationSplitViewColumnWidth(min: 180, ideal: 212, max: 280)
	}

	private func requestRow(name: String?, id: String, showsTag: Bool) -> some View {
		Label(name ?? String(localized: L10n.Saved.devicesUnnamed), systemSymbol: DeviceSymbol.forName(name))
			.lineLimit(1)
			.badge(showsTag ? Text(String(localized: L10n.Macos.sidebarRequest)).foregroundStyle(.orange) : nil)
			.tag(SidebarItem.device(id))
	}

	private var sidebarBinding: Binding<SidebarItem?> {
		Binding(
			get: {
				switch appModel.destination {
				case .transfers, .settings:
					return .transfers
				case .savedDevices:
					return devices.selectedPeerId.map { .device($0) }
				}
			},
			set: { item in
				// Deferred: the list writes its selection during a view update.
				Task { @MainActor in
					switch item {
					case .transfers:
						appModel.selectDestination(.transfers)
					case .device(let id):
						appModel.selectDestination(.savedDevices)
						savedDevicesModel.openDevice(id)
					case nil:
						break
					}
				}
			}
		)
	}

	// MARK: Content and inspector

	/// The selected transfer, whose details the inspector shows; nil when none is.
	private var transferSelectionKey: String? {
		if let id = sendModel.state.selectedTransferId { return "send-\(id)" }
		return receiveModel.state.selectedTransferId.map { "receive-\($0)" }
	}

	@ViewBuilder
	private var content: some View {
		if showsTransfers {
			transfersScreen(column: .list)
				.searchable(text: $searchText, placement: .toolbar)
		} else if devices.selectedPeerId != nil {
			SavedDevicesScreen(model: savedDevicesModel, windowClass: .desktop, column: .detail)
		} else {
			SavedDevicesScreen(model: savedDevicesModel, windowClass: .desktop, column: .list)
		}
	}

	@ViewBuilder
	private var inspector: some View {
		if transferSelectionKey == nil {
			ContentUnavailableView {
				Text(String(localized: L10n.Macos.inspectorEmptyTitle))
			} description: {
				Text(String(localized: L10n.Macos.inspectorEmptyTransfer))
			}
		} else {
			transfersScreen(column: .detail)
		}
	}

	private func transfersScreen(column: SplitColumn) -> some View {
		TransfersScreen(
			sendModel: sendModel,
			receiveModel: receiveModel,
			windowClass: .desktop,
			savedDevicesModel: savedDevicesModel,
			onSend: { session.startSending($0) },
			onSendToDevice: { session.startSending(toDevice: $0) },
			onReceive: session.startReceiving,
			column: column,
			onShowDetails: { showsInspector = true },
			showsAllColumns: !inspectorBinding.wrappedValue,
			searchText: searchText
		)
	}

	// MARK: Toolbar

	/// Icon-only glass groups as in Finder: Receive and Send together, then the
	/// inspector toggle. Titles stay in tooltips and the menus.
	@ToolbarContentBuilder
	private var toolbar: some ToolbarContent {
		ToolbarItemGroup(placement: .primaryAction) {
			Button(action: session.startReceiving) {
				Label(String(localized: L10n.Button.receive), systemSymbol: .trayAndArrowDown)
			}
			.help(String(localized: L10n.Button.openInvitationEllipsis))
			Button { session.startSending(.files) } label: {
				Label(String(localized: L10n.Nav.send), systemSymbol: .squareAndArrowUp)
			}
			.help(String(localized: L10n.Button.sendFilesEllipsis))
		}
		if showsTransfers {
			ToolbarSpacer(.fixed, placement: .primaryAction)
			ToolbarItem(placement: .primaryAction) {
				Button { showsInspector.toggle() } label: {
					Label(String(localized: L10n.Macos.inspector), systemSymbol: .sidebarRight)
				}
				.help(String(localized: L10n.Macos.inspector))
			}
		}
	}
}

/// The selected transfer's commands for the Transfer menu, published by the
/// transfer list; a nil action is a command that does not apply to it.
struct TransferMenuActions {
	var showDetails: (() -> Void)?
	var showInvitation: (() -> Void)?
	var showInFinder: (() -> Void)?
	var stopSharing: (() -> Void)?
	var delete: (() -> Void)?
}

private struct TransferMenuActionsKey: FocusedValueKey {
	typealias Value = TransferMenuActions
}

extension FocusedValues {
	var transferMenuActions: TransferMenuActions? {
		get { self[TransferMenuActionsKey.self] }
		set { self[TransferMenuActionsKey.self] = newValue }
	}
}

/// The menu bar's commands. Every toolbar and context-menu action is here too, so
/// it is reachable from the keyboard and by accessibility.
struct MacCommands: Commands {
	let session: AppSession
	@FocusedValue(\.transferMenuActions) private var transfer

	var body: some Commands {
		CommandGroup(replacing: .newItem) {
			Button(String(localized: L10n.Button.sendFilesEllipsis)) { session.startSending(.files) }
				.keyboardShortcut("n")
			Button(String(localized: L10n.Button.sendFolderEllipsis)) { session.startSending(.folder) }
				.keyboardShortcut("n", modifiers: [.command, .shift])
			Button(String(localized: L10n.Button.openInvitationEllipsis), action: session.startReceiving)
				.keyboardShortcut("o")
		}
		SidebarCommands()
		InspectorCommands()
		CommandGroup(before: .sidebar) {
			Button(String(localized: L10n.Linux.transfers)) {
				session.appModel.selectDestination(.transfers)
			}
			.keyboardShortcut("1")
			Button(String(localized: L10n.Nav.savedDevices)) {
				session.appModel.selectDestination(.savedDevices)
			}
			.keyboardShortcut("2")
			Divider()
		}
		CommandMenu(String(localized: L10n.Macos.menuTransfer)) {
			Button(String(localized: L10n.Macos.showDetails)) { transfer?.showDetails?() }
				.disabled(transfer?.showDetails == nil)
			Button(String(localized: L10n.Macos.showInvitation)) { transfer?.showInvitation?() }
				.disabled(transfer?.showInvitation == nil)
			Button(String(localized: L10n.Apple.showInFinder)) { transfer?.showInFinder?() }
				.keyboardShortcut("r")
				.disabled(transfer?.showInFinder == nil)
			Divider()
			Button(String(localized: L10n.Send.stopSharing)) { transfer?.stopSharing?() }
				.disabled(transfer?.stopSharing == nil)
			Button(String(localized: L10n.Button.deleteTransfer)) { transfer?.delete?() }
				.keyboardShortcut(.delete)
				.disabled(transfer?.delete == nil)
		}
	}
}

/// The Dock icon's menu: the two ways to start, as in the File menu.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
	var sendFiles: (() -> Void)?
	var openInvitation: (() -> Void)?

	func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
		let menu = NSMenu()
		let send = NSMenuItem(
			title: String(localized: L10n.Button.sendFilesEllipsis),
			action: #selector(dockSendFiles), keyEquivalent: ""
		)
		send.target = self
		let open = NSMenuItem(
			title: String(localized: L10n.Button.openInvitationEllipsis),
			action: #selector(dockOpenInvitation), keyEquivalent: ""
		)
		open.target = self
		menu.addItem(send)
		menu.addItem(open)
		return menu
	}

	@objc private func dockSendFiles() { sendFiles?() }
	@objc private func dockOpenInvitation() { openInvitation?() }
}
#endif
