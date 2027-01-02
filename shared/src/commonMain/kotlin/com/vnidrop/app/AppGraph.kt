package com.vnidrop.app

import com.vnidrop.app.core.CoreGateway
import com.vnidrop.app.core.CoreRepository
import com.vnidrop.app.diagnostics.DiagnosticsCoordinator
import com.vnidrop.app.diagnostics.createDiagnosticsTransport
import com.vnidrop.app.feature.approvals.ApprovalCoordinator
import com.vnidrop.app.feature.send.AppFilePreviewRepository
import com.vnidrop.app.feature.send.createPlatformPreviewStore
import com.vnidrop.app.logging.AppLogger
import com.vnidrop.app.notifications.NotificationPermission
import com.vnidrop.app.notifications.TransferNotificationCoordinator
import com.vnidrop.app.platform.AppVisibility
import com.vnidrop.app.preferences.AppPreferencesDefaults
import com.vnidrop.app.preferences.AppPreferencesRepository
import com.vnidrop.app.preferences.createAppPreferencesDataStore
import com.vnidrop.app.notifications.OngoingTransferNotificationCoordinator
import com.vnidrop.app.runtime.ProcessRetentionCoordinator
import com.vnidrop.app.runtime.SavedDeviceListenIntent
import com.vnidrop.app.ui.feedback.UiMessageController
import com.vnidrop.app.ui.theme.ThemeMode
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

class AppGraph(
	val dependencies: AppDependencies,
	private val applicationScope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate),
	val coreRepository: CoreGateway = CoreRepository(),
) {
	val visibility = AppVisibility()
	val messages = UiMessageController()
	val filePreviewRepository = AppFilePreviewRepository(
		createPlatformPreviewStore(dependencies.environment.defaultCoreDataDir),
	)
	val preferencesRepository = AppPreferencesRepository(
		dataStore = createAppPreferencesDataStore(dependencies.environment.defaultCoreDataDir),
		defaults = AppPreferencesDefaults(
			username = dependencies.environment.defaultUsername,
			receiveFolder = dependencies.fileSystemService.defaultReceiveFolder(),
			themeMode = ThemeMode.System,
			notificationsEnabled = false,
		),
		fileSystem = dependencies.fileSystemService,
	)
	val diagnostics = DiagnosticsCoordinator.create(
		appVersion = dependencies.environment.appVersion,
		platform = dependencies.environment.name,
		preferencesRepository = preferencesRepository,
		scope = applicationScope,
		transport = createDiagnosticsTransport(
			appVersion = dependencies.environment.appVersion,
			platform = dependencies.environment.name,
			installIdProvider = { preferencesRepository.ensureDiagnosticsInstallId() },
		),
	)
	private val savedDeviceListenIntent = combine(
		preferencesRepository.preferences.map { it.notificationsEnabled }.distinctUntilChanged(),
		dependencies.localNotificationService.permission,
	) { optedIn, permission ->
		SavedDeviceListenIntent(
			optedIn = optedIn,
			permissionGranted = permission == NotificationPermission.Granted,
		)
	}.distinctUntilChanged()
	val approvalCoordinator = ApprovalCoordinator(
		repository = coreRepository,
		preferencesRepository = preferencesRepository,
		notifications = dependencies.localNotificationService,
		visibility = visibility,
		messages = messages,
		scope = applicationScope,
	)
	val transferNotificationCoordinator = TransferNotificationCoordinator(
		repository = coreRepository,
		listenIntent = savedDeviceListenIntent,
		notifications = dependencies.localNotificationService,
		visibility = visibility,
		messages = messages,
		scope = applicationScope,
		topics = preferencesRepository.preferences.map { it.notificationTopics }.distinctUntilChanged(),
	)
	private val ongoingTransferNotificationCoordinator = OngoingTransferNotificationCoordinator(
		repository = coreRepository,
		notifications = dependencies.localNotificationService,
		messages = messages,
		scope = applicationScope,
	)
	private val processRetentionCoordinator = ProcessRetentionCoordinator(
		repository = coreRepository,
		keeper = dependencies.backgroundRuntimeKeeper,
		platform = dependencies.environment.uiPlatform,
		applicationScope = applicationScope,
		listenIntent = savedDeviceListenIntent,
	)

	init {
		AppLogger.initialize(dependencies.environment.defaultCoreDataDir)
		diagnostics.start()
		if (dependencies.environment.uiPlatform == UiPlatform.Android) {
			applicationScope.launch {
				try {
					preferencesRepository.reconcileReceiveFolderAccess()
				} catch (error: CancellationException) {
					throw error
				} catch (error: Exception) {
					AppLogger.error("storage", "Could not reconcile receive folder access", error)
				}
			}
		}
	}

	fun close() {
		processRetentionCoordinator.close()
		coreRepository.shutdown()
		applicationScope.cancel()
	}
}
