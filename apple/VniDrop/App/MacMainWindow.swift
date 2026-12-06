#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI

/// The Mac window: a source-list sidebar, one full-width list, and the selected
/// item's details in an inspector the person shows and hides (⌥⌘I). Selecting
/// something opens the inspector; clearing the selection closes it again.
struct MacMainWindow: View {
	let session: AppSession
	@ObservedObject var appModel: AppModel
	@ObservedObject var sendModel: SendModel
	@ObservedObject var receiveModel: ReceiveModel
	@ObservedObject var savedDevicesModel: SavedDevicesModel

	@State private var showsInspector = false

	var body: some View {
		NavigationSplitView {
			sidebar
		} detail: {
			content
				.inspector(isPresented: $showsInspector) {
					inspector
						.inspectorColumnWidth(min: 300, ideal: 340, max: 460)
				}
				.toolbar { toolbar }
		}
		.onChange(of: selectionKey) { old, new in
			if new != nil {
				showsInspector = true
			} else if old != nil {
				showsInspector = false
			}
		}
	}

	// MARK: Sidebar

	private enum SidebarItem: Hashable {
		case transfers
		case devices
		case device(String)
	}

	private var sidebar: some View {
		List(selection: sidebarBinding) {
			Label(String(localized: L10n.Linux.transfers), systemSymbol: .arrowUpArrowDown)
				.badge(sendModel.coreState.transfers.filter { $0.status.isActive }.count)
				.tag(SidebarItem.transfers)
			Label(String(localized: L10n.Nav.savedDevices), systemSymbol: .macbookAndIphone)
				.badge(savedDevicesModel.state.attentionCount)
				.tag(SidebarItem.devices)
			if !savedDevicesModel.state.savedDevices.isEmpty {
				Section(String(localized: L10n.Saved.devicesListTitle)) {
					ForEach(savedDevicesModel.state.savedDevices) { device in
						Label(device.displayName, systemSymbol: .laptopcomputer)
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
		.navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
	}

	private var sidebarBinding: Binding<SidebarItem?> {
		Binding(
			get: {
				switch appModel.destination {
				case .transfers, .settings:
					return .transfers
				case .savedDevices:
					let state = savedDevicesModel.state
					if let id = state.selectedPeerId, state.savedDevices.contains(where: { $0.endpointId == id }) {
						return .device(id)
					}
					return .devices
				}
			},
			set: { item in
				// Deferred: the list writes its selection during a view update.
				Task { @MainActor in
					switch item {
					case .transfers:
						appModel.selectDestination(.transfers)
					case .devices:
						appModel.selectDestination(.savedDevices)
						savedDevicesModel.closeDevice()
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

	/// What the inspector shows; nil when nothing is selected on the current page.
	private var selectionKey: String? {
		switch appModel.destination {
		case .transfers, .settings:
			if let id = sendModel.state.selectedTransferId { return "send-\(id)" }
			return receiveModel.state.selectedTransferId.map { "receive-\($0)" }
		case .savedDevices:
			return savedDevicesModel.state.selectedPeerId.map { "device-\($0)" }
		}
	}

	@ViewBuilder
	private var content: some View {
		switch appModel.destination {
		case .transfers, .settings:
			transfersScreen(column: .list)
		case .savedDevices:
			SavedDevicesScreen(model: savedDevicesModel, windowClass: .desktop, column: .list)
		}
	}

	@ViewBuilder
	private var inspector: some View {
		if selectionKey == nil {
			ContentUnavailableView {
				Text(String(localized: L10n.Macos.inspectorEmptyTitle))
			} description: {
				Text(String(localized: appModel.destination == .savedDevices
					? L10n.Macos.inspectorEmptyDevice
					: L10n.Macos.inspectorEmptyTransfer))
			}
		} else {
			switch appModel.destination {
			case .transfers, .settings:
				transfersScreen(column: .detail)
			case .savedDevices:
				SavedDevicesScreen(model: savedDevicesModel, windowClass: .desktop, column: .detail)
			}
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
			onShowDetails: { showsInspector = true }
		)
	}

	// MARK: Toolbar

	@ToolbarContentBuilder
	private var toolbar: some ToolbarContent {
		ToolbarItem(placement: .primaryAction) {
			Button(action: session.startReceiving) {
				Label(String(localized: L10n.Button.receive), systemSymbol: .arrowDownToLine)
					.labelStyle(.titleAndIcon)
			}
			.help(String(localized: L10n.Button.openInvitationEllipsis))
		}
		ToolbarItem(placement: .primaryAction) {
			Button { session.startSending(.files) } label: {
				Label(String(localized: L10n.Nav.send), systemSymbol: .arrowUpToLine)
					.labelStyle(.titleAndIcon)
			}
			.glassProminentButtonStyle()
			.help(String(localized: L10n.Button.sendFilesEllipsis))
		}
		ToolbarSpacer(.fixed, placement: .primaryAction)
		ToolbarItem(placement: .primaryAction) {
			Button { showsInspector.toggle() } label: {
				Label(String(localized: L10n.Macos.inspector), systemSymbol: .sidebarRight)
			}
			.help(String(localized: L10n.Macos.inspector))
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
