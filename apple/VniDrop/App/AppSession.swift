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

	/// Both flows are sheets on the Transfers screen, which presents one at a time.
	/// A menu command can fire while either is up: reopening the composer would
	/// discard the files already picked, and a second sheet would not present.
	var isComposingOrReceiving: Bool {
		sendModel.state.isComposerOpen || receiveModel.state.isAcquisitionOpen
	}

	/// Shows the composer from anywhere (menu command, toolbar, empty state).
	func startSending() {
		guard !isComposingOrReceiving else { return }
		appModel.selectDestination(.transfers)
		sendModel.openComposer()
	}

	/// Shows the invitation chooser from anywhere (menu command, toolbar, empty state).
	func startReceiving() {
		guard !isComposingOrReceiving else { return }
		appModel.selectDestination(.transfers)
		receiveModel.openAcquisition()
	}
}
