import Combine
import Foundation

/// Owns the object graph and every feature model for the process lifetime. Held
/// by the `App` rather than the root view because macOS shows the same models in
/// two scenes: the main window and the standard Settings window.
@MainActor
final class AppSession: ObservableObject {
	let graph: AppGraph
	let appModel: AppModel
	let sendModel: SendModel
	let receiveModel: ReceiveModel
	let settingsModel: SettingsModel
	let savedDevicesModel: SavedDevicesModel
	/// Held so it stays alive for the app's lifetime; it has no view of its own.
	let savedDeviceNotifications: SavedDeviceNotificationCoordinator

	init(dependencies: AppDependencies) {
		let graph = AppGraph(dependencies: dependencies)
		self.graph = graph
		appModel = AppModel(
			environment: dependencies.environment,
			repository: graph.coreRepository,
			preferences: graph.preferencesRepository,
			messages: graph.messages
		)
		sendModel = SendModel(
			repository: graph.coreRepository,
			fileSystemService: dependencies.fileSystemService,
			preferences: graph.preferencesRepository,
			filePreviewRepository: graph.filePreviewRepository,
			messages: graph.messages
		)
		receiveModel = ReceiveModel(
			repository: graph.coreRepository,
			fileSystemService: dependencies.fileSystemService,
			preferences: graph.preferencesRepository,
			messages: graph.messages
		)
		settingsModel = SettingsModel(
			environment: dependencies.environment,
			deviceInfoProvider: dependencies.deviceInfoProvider,
			fileSystemService: dependencies.fileSystemService,
			repository: graph.coreRepository,
			preferences: graph.preferencesRepository,
			notifications: dependencies.notificationService,
			messages: graph.messages,
			bugReports: DiagnosticsBugReportService(
				configuration: try? BugReportConfiguration(
					endpoint: AppConfig.diagnosticsEndpoint, ingestKey: AppConfig.diagnosticsIngestKey
				),
				environment: dependencies.environment,
				preferences: graph.preferencesRepository,
				logs: CoreBugReportLogs(dataDirectory: dependencies.environment.defaultCoreDataDir)
			)
		)
		let savedDevices = SavedDevicesModel(
			repository: graph.coreRepository,
			fileSystemService: dependencies.fileSystemService,
			preferences: graph.preferencesRepository,
			messages: graph.messages
		)
		savedDevicesModel = savedDevices
		// Reads the model's snapshot rather than the core directly, so it observes
		// exactly the state the UI is showing.
		savedDeviceNotifications = SavedDeviceNotificationCoordinator(
			model: savedDevices,
			notifications: dependencies.notificationService,
			visibility: graph.visibility,
			messages: graph.messages
		)
	}

	/// Both flows are sheets on the Transfers screen, which presents one at a time:
	/// a menu command must not start one while the other is up.
	var isComposingOrReceiving: Bool {
		sendModel.state.isComposerOpen || receiveModel.state.isAcquisitionOpen
	}

	/// Starts a new transfer (File menu, Home, Dock menu) with the picker of that
	/// kind; the picked files open the Send step.
	func startSending(_ kind: ShareSourceKind) {
		guard !isComposingOrReceiving else { return }
		appModel.selectDestination(.transfers)
		#if os(macOS)
		leaveMacStep()
		#endif
		sendModel.startNewTransfer(kind)
	}

	/// Opens a saved device and its send composer (Send menu).
	func startSending(toDevice peerEndpointId: String) {
		guard !isComposingOrReceiving else { return }
		appModel.selectDestination(.savedDevices)
		savedDevicesModel.openDevice(peerEndpointId)
		savedDevicesModel.beginSend(to: peerEndpointId)
		#if os(macOS)
		savedDevicesModel.selectSendFiles()
		#endif
	}

	/// Shows the invitation chooser from anywhere (menu command, Home, Dock menu).
	func startReceiving() {
		guard !isComposingOrReceiving else { return }
		appModel.selectDestination(.transfers)
		#if os(macOS)
		leaveMacStep()
		#endif
		receiveModel.openAcquisition()
	}

	#if os(macOS)
	/// The Mac window shows one step: starting from the menu leaves the one on
	/// screen, except a receive that is still running.
	private func leaveMacStep() {
		if !receiveModel.state.isReceiving { receiveModel.closeTransferDetails() }
		sendModel.closeTransferDetails()
		savedDevicesModel.closeDevice()
	}
	#endif
}
