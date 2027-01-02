package com.vnidrop.app.feature

import com.vnidrop.app.DeviceInfo
import com.vnidrop.app.PlatformEnvironment
import com.vnidrop.app.core.CoreState
import kotlinx.coroutines.flow.update
import com.vnidrop.app.feature.app.startupRecovery
import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.TransferIdentityModel
import com.vnidrop.app.core.SenderProgressModel
import com.vnidrop.app.core.CoreStatus
import com.vnidrop.app.core.CoreSignal
import com.vnidrop.app.core.CoreStorageUsageModel
import com.vnidrop.app.core.ReceiveFolder
import com.vnidrop.app.core.ReceiveFolderKind
import com.vnidrop.app.core.ReceivedArtifactModel
import com.vnidrop.app.core.ReceiverDeliveryStatus
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.RelayMode
import com.vnidrop.app.core.RelaySettings
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.diagnostics.BugReportService
import com.vnidrop.app.diagnostics.DiagnosticsTransport
import com.vnidrop.app.diagnostics.NoOpDiagnosticsTransport
import com.vnidrop.app.diagnostics.RecordingDiagnosticsTransport
import com.vnidrop.app.feature.app.AppViewModel
import com.vnidrop.app.feature.receive.ReceiveHistoryDeleteTarget
import com.vnidrop.app.feature.receive.ReceiveViewModel
import com.vnidrop.app.feature.send.SendViewModel
import com.vnidrop.app.feature.settings.SettingsSection
import com.vnidrop.app.feature.settings.RelaySettingsApplyError
import com.vnidrop.app.feature.settings.SettingsState
import com.vnidrop.app.feature.settings.RelaySettingsInputError
import com.vnidrop.app.feature.settings.SettingsViewModel
import com.vnidrop.app.notifications.NotificationPermission
import com.vnidrop.app.preferences.AppPreferences
import com.vnidrop.app.preferences.PreferencesRepository
import com.vnidrop.app.support.FakeCoreGateway
import com.vnidrop.app.support.FakeFileSystemService
import com.vnidrop.app.support.FakeFilePreviewRepository
import com.vnidrop.app.support.FakeNotificationService
import com.vnidrop.app.support.FakePreferencesRepository
import com.vnidrop.app.ui.feedback.UiMessageController
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.navigation.AppDestination
import com.vnidrop.app.ui.theme.ThemeMode
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import uniffi.vnidrop.VnidropException
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.receive_completed
import vnidrop.shared.generated.resources.error_permission
import vnidrop.shared.generated.resources.error_destination_exists
import vnidrop.shared.generated.resources.notifications_enable_action
import vnidrop.shared.generated.resources.notifications_sharing_prompt
import vnidrop.shared.generated.resources.receive_open_files_failed

@OptIn(ExperimentalCoroutinesApi::class)
class ViewModelsTest {
	@AfterTest
	fun resetDispatcher() {
		Dispatchers.resetMain()
	}

	@Test
	fun appViewModelInitializesCoreAndOwnsNavigation() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway()
		val viewModel = AppViewModel(environment(), core, preferences(), UiMessageController())
		advanceUntilIdle()
		assertTrue(core.state.value.isInitialized)
		assertTrue(viewModel.state.value.startupSettled)
		assertEquals(listOf(RelaySettings()), core.initializedRelaySettings)
		viewModel.selectDestination(AppDestination.Settings)
		assertEquals(AppDestination.Settings, viewModel.state.value.destination)
	}

	@Test
	fun appViewModelKeepsStartupFailureUntilRetrySucceeds() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply { initializeHandler = { Result.failure(IllegalStateException("socket")) } }
		val viewModel = AppViewModel(environment(), core, preferences(), UiMessageController())
		advanceUntilIdle()
		assertTrue(viewModel.state.value.startupSettled)
		assertNotNull(viewModel.state.value.startupError)

		core.initializeHandler = { Result.success(Unit) }
		viewModel.retryStartup()
		assertFalse(viewModel.state.value.startupSettled)
		advanceUntilIdle()

		assertEquals(null, viewModel.state.value.startupError)
		assertTrue(core.state.value.isInitialized)
		assertEquals(2, core.initializedRelaySettings.size)
	}

	@Test
	fun anUnreachableStrictRelayOffersNetworkSettingsAndAnotherModeStartsTheCore() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val strict = RelaySettings(RelayMode.StrictCustom, listOf("https://relay.invalid"))
		val core = FakeCoreGateway().apply {
			initializeHandler = { Result.failure(IllegalStateException("no relay reachable")) }
		}
		val preferences = preferences().apply { setRelaySettings(strict) }
		val app = AppViewModel(environment(), core, preferences, UiMessageController())
		advanceUntilIdle()
		assertEquals(com.vnidrop.app.feature.app.StartupRecovery.StrictRelayUnreachable, app.state.value.startupRecovery)

		core.initializeHandler = { Result.success(Unit) }
		val settings = settingsViewModel(preferences = preferences, repository = core)
		advanceUntilIdle()
		settings.setRelayMode(RelayMode.LocalOnly)
		settings.applyRelaySettings()
		advanceUntilIdle()

		assertTrue(core.state.value.isInitialized)
		assertEquals(RelayMode.LocalOnly, preferences.preferences.first().relaySettings.mode)
	}

	@Test
	fun otherStartupFailuresDoNotOfferNetworkSettings() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			initializeHandler = { Result.failure(IllegalStateException("port in use")) }
		}
		val app = AppViewModel(environment(), core, preferences(), UiMessageController())
		advanceUntilIdle()
		assertEquals(null, app.state.value.startupRecovery)
	}

	@Test
	fun aMissingIdentityOffersAResetThatStartsTheCore() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			initializeHandler = { Result.failure(uniffi.vnidrop.VnidropException.SecureStorageMissing("identity key gone")) }
			resetIdentityResult = Result.failure(IllegalStateException("disk full"))
		}
		val viewModel = AppViewModel(environment(), core, preferences(), UiMessageController())
		advanceUntilIdle()
		assertEquals(com.vnidrop.app.feature.app.StartupRecovery.IdentityUnrecoverable, viewModel.state.value.startupRecovery)

		viewModel.resetUnrecoverableIdentity()
		advanceUntilIdle()
		assertEquals(1, core.resetIdentityCount)
		assertEquals(com.vnidrop.app.feature.app.StartupRecovery.IdentityUnrecoverable, viewModel.state.value.startupRecovery, "a failed reset keeps the way forward")
		assertFalse(viewModel.state.value.isResettingIdentity)

		core.resetIdentityResult = Result.success(Unit)
		viewModel.resetUnrecoverableIdentity()
		advanceUntilIdle()
		assertEquals(null, viewModel.state.value.startupError)
		assertEquals(null, viewModel.state.value.startupRecovery)
		assertTrue(core.state.value.isInitialized)
	}

	@Test
	fun startupFailuresAreSortedByWhatCanFixThem() {
		assertEquals(com.vnidrop.app.feature.app.StartupRecovery.IdentityUnrecoverable, uniffi.vnidrop.VnidropException.SecureStorageCorrupted("bad").startupRecovery())
		assertEquals(com.vnidrop.app.feature.app.StartupRecovery.SecureStorageUnavailable, uniffi.vnidrop.VnidropException.SecureStorageUnavailable("none").startupRecovery())
		assertEquals(null, uniffi.vnidrop.VnidropException.SecureStorageLocked("locked").startupRecovery(), "a locked store unlocks, so Retry applies")
		assertEquals(null, IllegalStateException("socket").startupRecovery())
	}

	@Test
	fun appViewModelInitializesCoreWithSavedRelaySettings() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val custom = RelaySettings(RelayMode.StrictCustom, listOf("https://relay.example.com"))
		val preferences = preferences().apply {
			mutablePreferences.value = mutablePreferences.value.copy(relaySettings = custom)
		}
		val core = FakeCoreGateway()

		AppViewModel(environment(), core, preferences, UiMessageController())
		advanceUntilIdle()

		assertEquals(listOf(custom), core.initializedRelaySettings)
	}

	@Test
	fun settingsEnablesNotificationsOnlyAfterPermission() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val preferences = preferences()
		val notifications = FakeNotificationService(NotificationPermission.Granted)
		val viewModel = settingsViewModel(preferences, notifications)
		advanceUntilIdle()
		viewModel.setNotificationsEnabled(true)
		advanceUntilIdle()
		assertTrue(preferences.mutablePreferences.value.notificationsEnabled)
		viewModel.setNotificationsEnabled(false)
		advanceUntilIdle()
		assertFalse(preferences.mutablePreferences.value.notificationsEnabled)
		assertEquals(1, notifications.cancelAllCount)
	}

	@Test
	fun settingsOffersContextualNotificationEnableAfterShareCreated() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val preferences = preferences()
		val messages = UiMessageController()
		val viewModel = settingsViewModel(
			preferences = preferences,
			notifications = FakeNotificationService(NotificationPermission.Granted),
			messages = messages,
		)
		advanceUntilIdle()
		val nextMessage = async { messages.messages.first() }

		viewModel.promptForBackgroundNotifications()
		val prompt = nextMessage.await()

		assertEquals(UiText.Resource(Res.string.notifications_sharing_prompt), prompt.text)
		assertEquals(UiText.Resource(Res.string.notifications_enable_action), prompt.actionLabel)
		assertNotNull(prompt.onAction).invoke()
		advanceUntilIdle()
		assertTrue(preferences.mutablePreferences.value.notificationsEnabled)
	}

	@Test
	fun contextualNotificationEnableOpensSettingsWhenPermissionWasDenied() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val notifications = FakeNotificationService(NotificationPermission.Denied)
		val viewModel = settingsViewModel(notifications = notifications)
		advanceUntilIdle()

		viewModel.enableNotificationsFromContext()
		advanceUntilIdle()

		assertEquals(1, notifications.openSettingsCount)
	}

	@Test
	fun settingsUsernameDraftIsNotOverwrittenByPersistedEcho() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val preferences = preferences()
		val viewModel = settingsViewModel(preferences)
		advanceUntilIdle()

		viewModel.setUsername("Ada ")
		// Immediate local state must keep the trailing space so multi-word names can be typed.
		assertEquals("Ada ", viewModel.state.value.username)
		assertEquals("Receiver", preferences.mutablePreferences.value.username)

		testScheduler.advanceTimeBy(400)
		advanceUntilIdle()
		assertEquals("Ada", preferences.mutablePreferences.value.username)
		assertEquals("Ada ", viewModel.state.value.username)

		preferences.setThemeMode(ThemeMode.Dark)
		advanceUntilIdle()
		assertEquals("Ada ", viewModel.state.value.username)
	}

	@Test
	fun settingsClearsTransferCacheExplicitly() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			clearTransferCacheResult = Result.success(3_700_000_000UL)
		}
		val viewModel = settingsViewModel(repository = core)
		advanceUntilIdle()

		viewModel.clearTransferCache()
		advanceUntilIdle()

		assertEquals(1, core.clearTransferCacheCount)
		assertFalse(viewModel.state.value.isClearingTransferCache)
	}

	@Test
	fun settingsDoesNotClearTransferCacheDuringActiveNetworkWork() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(status = CoreStatus("endpoint", 1UL, 0UL))
		}
		val viewModel = settingsViewModel(repository = core)
		advanceUntilIdle()

		viewModel.clearTransferCache()
		advanceUntilIdle()

		assertEquals(0, core.clearTransferCacheCount)
	}

	@Test
	fun settingsFreesOnlyPlatformOwnedTemporaryStorage() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val fileSystem = FakeFileSystemService(folder).apply {
			reclaimedTemporaryBytes = 12_000UL
		}
		val viewModel = settingsViewModel(fileSystem = fileSystem)
		advanceUntilIdle()

		viewModel.freeUpSpace()
		advanceUntilIdle()

		assertEquals(1, fileSystem.reclaimTemporaryStorageCount)
		assertFalse(viewModel.state.value.isCleaningStorage)
	}

	@Test
	fun settingsRetriesStorageAfterCoreFinishesStarting() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			storageUsageResult = Result.failure(IllegalStateException("not initialized"))
		}
		val viewModel = settingsViewModel(repository = core)
		advanceUntilIdle()

		viewModel.selectSection(SettingsSection.Storage)
		advanceUntilIdle()
		assertTrue(viewModel.state.value.storageLoadFailed)

		core.storageUsageResult = Result.success(CoreStorageUsageModel(25UL, 10UL, 5UL, 0UL, 0UL))
		core.mutableState.value = core.mutableState.value.copy(isInitialized = true)
		advanceUntilIdle()

		assertFalse(viewModel.state.value.storageLoadFailed)
		assertEquals(25UL, viewModel.state.value.storage?.transferCacheBytes)
	}

	@Test
	fun settingsDeleteAllTransfersImmediatelyClearsUnusedCache() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(
				isInitialized = true,
				transfers = listOf(receivedTransfer(41UL, TransferStatus.Done)),
			)
		}
		val viewModel = settingsViewModel(repository = core)
		advanceUntilIdle()

		viewModel.deleteAllTransfers()
		advanceUntilIdle()

		assertEquals(1, core.terminalHistoryClearCount)
		assertTrue(core.deletedTransfers.isEmpty())
		assertEquals(1, core.clearTransferCacheCount)
		assertFalse(viewModel.state.value.isDeletingTransfers)

		core.historyCacheReclaimable = false
		viewModel.deleteAllTransfers()
		advanceUntilIdle()
		assertEquals(2, core.terminalHistoryClearCount)
		assertEquals(1, core.clearTransferCacheCount)
	}

	@Test
	fun settingsAppliesNormalizedCustomRelaysAndPersistsThem() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val preferences = preferences()
		val core = FakeCoreGateway()
		val viewModel = settingsViewModel(preferences = preferences, repository = core)
		advanceUntilIdle()

		viewModel.setRelayMode(RelayMode.StrictCustom)
		viewModel.setRelayUrl(0, " HTTPS://Relay.Example.com/ ")
		viewModel.addRelayUrl()
		viewModel.setRelayUrl(1, "https://backup.example.com:443")
		viewModel.applyRelaySettings()
		advanceUntilIdle()

		val expected = RelaySettings(
			RelayMode.StrictCustom,
			listOf("https://relay.example.com", "https://backup.example.com"),
		)
		assertEquals(expected, preferences.mutablePreferences.value.relaySettings)
		assertEquals(listOf(expected), core.initializedRelaySettings)
		assertEquals(expected, viewModel.state.value.savedRelaySettings)
		assertFalse(viewModel.state.value.hasRelaySettingsChanges)
	}

	@Test
	fun relayApplyShowsOnlyWhenThereIsSomethingToApply() {
		val saved = SettingsState()
		assertFalse(saved.showsRelayApply)
		assertTrue(saved.copy(relayMode = RelayMode.LocalOnly).showsRelayApply)
		assertTrue(saved.copy(isApplyingRelaySettings = true).showsRelayApply)
		assertTrue(saved.copy(relayApplyError = RelaySettingsApplyError.ActiveTransfers).showsRelayApply)
	}

	@Test
	fun settingsRejectsInvalidRelayUrlWithoutEnteringLoadingState() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway()
		val viewModel = settingsViewModel(repository = core)
		advanceUntilIdle()

		viewModel.setRelayMode(RelayMode.StrictCustom)
		viewModel.setRelayUrl(0, "relay.example.com")
		viewModel.applyRelaySettings()

		assertFalse(viewModel.state.value.isApplyingRelaySettings)
		assertEquals(RelaySettingsInputError.HttpsRequired(1), viewModel.state.value.relayInputError)
		assertEquals(emptyList(), core.initializedRelaySettings)
	}

	@Test
	fun settingsEditsCustomRelaysAsIndividualRows() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val viewModel = settingsViewModel()
		advanceUntilIdle()

		viewModel.setRelayMode(RelayMode.StrictCustom)
		viewModel.setRelayUrl(0, "https://first.example.com")
		viewModel.addRelayUrl()
		viewModel.setRelayUrl(1, "https://second.example.com")
		viewModel.removeRelayUrl(0)

		assertEquals(listOf("https://second.example.com"), viewModel.state.value.relayUrls)
	}

	@Test
	fun settingsAppliesCustomFallbackAndLocalOnlyWhileRetainingRelayDrafts() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val preferences = preferences()
		val core = FakeCoreGateway()
		val viewModel = settingsViewModel(preferences = preferences, repository = core)
		advanceUntilIdle()

		viewModel.setRelayMode(RelayMode.CustomWithDirectFallback)
		viewModel.setRelayUrl(0, "https://relay.example.com")
		viewModel.applyRelaySettings()
		advanceUntilIdle()
		viewModel.setRelayMode(RelayMode.LocalOnly)
		viewModel.applyRelaySettings()
		advanceUntilIdle()

		val fallback = RelaySettings(
			RelayMode.CustomWithDirectFallback,
			listOf("https://relay.example.com"),
		)
		val localOnly = RelaySettings(
			RelayMode.LocalOnly,
			listOf("https://relay.example.com"),
		)
		assertEquals(listOf(fallback, localOnly), core.initializedRelaySettings)
		assertEquals(localOnly, preferences.mutablePreferences.value.relaySettings)
		assertFalse(viewModel.state.value.hasRelaySettingsChanges)
	}

	@Test
	fun settingsIgnoresDuplicateApplyBeforeRestartBegins() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway()
		val viewModel = settingsViewModel(repository = core)
		advanceUntilIdle()

		viewModel.setRelayMode(RelayMode.StrictCustom)
		viewModel.setRelayUrl(0, "https://relay.example.com")
		viewModel.applyRelaySettings()
		viewModel.applyRelaySettings()
		assertTrue(viewModel.state.value.isApplyingRelaySettings)
		advanceUntilIdle()

		assertEquals(1, core.initializedRelaySettings.size)
	}

	@Test
	fun settingsDoesNotRestartNetworkWhileTransfersAreActive() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(status = CoreStatus("endpoint", 0UL, 1UL))
		}
		val viewModel = settingsViewModel(repository = core)
		advanceUntilIdle()
		assertEquals("endpoint", viewModel.state.value.endpointId)

		viewModel.setRelayMode(RelayMode.StrictCustom)
		viewModel.setRelayUrl(0, "https://relay.example.com")
		viewModel.applyRelaySettings()
		advanceUntilIdle()

		assertEquals(emptyList(), core.initializedRelaySettings)
		assertEquals(RelaySettingsApplyError.ActiveTransfers, viewModel.state.value.relayApplyError)
	}

	@Test
	fun settingsRestoresPreviousNetworkConfigurationWhenApplyFails() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			initializeHandler = { settings ->
				if (settings.mode == RelayMode.StrictCustom) Result.failure(IllegalStateException("unreachable"))
				else Result.success(Unit)
			}
		}
		val preferences = preferences()
		val viewModel = settingsViewModel(preferences = preferences, repository = core)
		advanceUntilIdle()

		viewModel.setRelayMode(RelayMode.StrictCustom)
		viewModel.setRelayUrl(0, "https://relay.example.com")
		viewModel.applyRelaySettings()
		advanceUntilIdle()

		assertEquals(
			listOf(
				RelaySettings(RelayMode.StrictCustom, listOf("https://relay.example.com")),
				RelaySettings(),
			),
			core.initializedRelaySettings,
		)
		assertEquals(RelaySettings(), preferences.mutablePreferences.value.relaySettings)
		assertEquals(RelaySettingsApplyError.ApplyFailed, viewModel.state.value.relayApplyError)
	}

	@Test
	fun settingsKeepsNotificationsDisabledWhenPermissionIsDenied() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val preferences = preferences()
		val viewModel = settingsViewModel(preferences, FakeNotificationService(NotificationPermission.Denied))
		advanceUntilIdle()
		viewModel.setNotificationsEnabled(true)
		advanceUntilIdle()
		assertFalse(preferences.mutablePreferences.value.notificationsEnabled)
	}

	@Test
	fun settingsCompletesNotificationOptInAfterSystemSettingsGrant() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val preferences = preferences()
		val notifications = FakeNotificationService(NotificationPermission.Denied)
		val viewModel = settingsViewModel(preferences, notifications)
		advanceUntilIdle()

		viewModel.openNotificationSettings()
		advanceUntilIdle()
		assertEquals(1, notifications.openSettingsCount)

		notifications.mutablePermission.value = NotificationPermission.Granted
		viewModel.refreshNotificationPermission()
		advanceUntilIdle()

		assertTrue(preferences.mutablePreferences.value.notificationsEnabled)
		assertEquals(NotificationPermission.Granted, viewModel.state.value.notificationPermission)
	}

	@Test
	fun settingsReportsUnsupportedNotificationPlatforms() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val preferences = preferences()
		val viewModel = settingsViewModel(preferences, FakeNotificationService(NotificationPermission.Unsupported))
		advanceUntilIdle()
		viewModel.setNotificationsEnabled(true)
		advanceUntilIdle()
		assertFalse(preferences.mutablePreferences.value.notificationsEnabled)
		assertEquals(NotificationPermission.Unsupported, viewModel.state.value.notificationPermission)
	}

	@Test
	fun settingsSubmitsBugReportAndClearsForm() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val preferences = preferences()
		val viewModel = settingsViewModel(preferences)
		advanceUntilIdle()
		viewModel.setBugWhatHappened("Transfer stuck")
		viewModel.setBugExpected("It should finish")
		viewModel.submitBugReport()
		advanceUntilIdle()
		assertEquals("", viewModel.state.value.bugWhatHappened)
		assertEquals("", viewModel.state.value.bugExpected)
	}

	@Test
	fun settingsAsksForLogConsentAgainOnEveryReport() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val transport = RecordingDiagnosticsTransport()
		val viewModel = settingsViewModel(transport = transport)
		advanceUntilIdle()
		assertFalse(viewModel.state.value.bugIncludeLogs, "logs start excluded")
		viewModel.setBugWhatHappened("Transfer stuck")
		viewModel.setBugExpected("It should finish")
		viewModel.setBugIncludeLogs(true)
		viewModel.submitBugReport()
		advanceUntilIdle()
		assertFalse(viewModel.state.value.bugIncludeLogs, "consent does not carry over to the next report")

		viewModel.setBugWhatHappened("Second problem")
		viewModel.setBugExpected("It should work")
		viewModel.submitBugReport()
		advanceUntilIdle()
		assertEquals(listOf(true, false), transport.bugReports.map { it.includeLogs })
		assertEquals("", transport.bugReports.last().logs)
	}

	@Test
	fun settingsFlagsMissingBugReportFieldsUntilASubmitSucceeds() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val viewModel = settingsViewModel()
		advanceUntilIdle()
		viewModel.setBugWhatHappened("Transfer stuck")
		viewModel.submitBugReport()
		advanceUntilIdle()
		assertTrue(viewModel.state.value.bugValidationShown)

		viewModel.setBugExpected("It should finish")
		viewModel.submitBugReport()
		advanceUntilIdle()
		assertFalse(viewModel.state.value.bugValidationShown)
	}

	@Test
	fun settingsKeepsBugReportWhenDeliveryIsUnavailable() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val viewModel = settingsViewModel(transport = NoOpDiagnosticsTransport())
		advanceUntilIdle()
		viewModel.selectSection(SettingsSection.BugReport)
		viewModel.setBugWhatHappened("Transfer stuck")
		viewModel.setBugExpected("It should finish")

		viewModel.submitBugReport()
		advanceUntilIdle()

		assertEquals("Transfer stuck", viewModel.state.value.bugWhatHappened)
		assertEquals("It should finish", viewModel.state.value.bugExpected)
		assertEquals(SettingsSection.BugReport, viewModel.state.value.selectedSection)
		assertFalse(viewModel.state.value.isSubmittingBugReport)
	}

	@Test
	fun settingsUsesDefaultReceiveFolderWhenPlatformDoesNotSupportCustomFolders() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val appDocuments = ReceiveFolder(ReceiveFolderKind.FileSystemPath, "/app/Documents", "Documents")
		val externalFolder = ReceiveFolder(ReceiveFolderKind.AndroidTreeUri, "content://external", "External")
		val preferences = preferences().apply {
			mutablePreferences.value = mutablePreferences.value.copy(receiveFolder = externalFolder)
		}
		val fileSystem = FakeFileSystemService(appDocuments).apply { supportsCustomFolders = false }
		val viewModel = settingsViewModel(preferences = preferences, fileSystem = fileSystem)

		advanceUntilIdle()

		assertFalse(viewModel.state.value.supportsCustomReceiveFolders)
		assertEquals(appDocuments, viewModel.state.value.receiveFolder)
		assertEquals(com.vnidrop.app.core.FolderAccessStatus.Writable, viewModel.state.value.folderAccessStatus)
		viewModel.chooseReceiveFolder()
		assertEquals(null, withTimeoutOrNull(1) { viewModel.effectFlow.first() })
	}

	@Test
	fun sendViewModelIgnoresAnOlderReceiverListAfterReopeningTheSameTransfer() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val first = ReceiverRequestModel(
			id = "previous", transferId = 1UL, remoteEndpointId = "peer", transferName = "Photos",
			receiverName = "Receiver", receiverDeviceName = null, appVersion = "1.0",
			status = ReceiverDeliveryStatus.Accepted, reason = null, requestedAt = 1L,
			respondedAt = 2L, completedAt = null,
		)
		val current = first.copy(id = "latest", status = ReceiverDeliveryStatus.Completed, completedAt = 3L)
		val delayed = CompletableDeferred<List<ReceiverRequestModel>>()
		var firstTransferRequests = 0
		val core = FakeCoreGateway().apply {
			receiverRequestsHandler = { id ->
				val requests = when {
					id != 1UL -> emptyList()
					firstTransferRequests++ == 0 -> withContext(NonCancellable) { delayed.await() }
					else -> listOf(current)
				}
				Result.success(requests)
			}
		}
		val viewModel = SendViewModel(core, FakeFilePreviewRepository(), UiMessageController())
		viewModel.openTransfer(1UL)
		advanceUntilIdle()
		viewModel.openTransfer(2UL)
		advanceUntilIdle()
		viewModel.openTransfer(1UL)
		advanceUntilIdle()
		assertEquals(listOf(current), viewModel.state.value.receiverHistory)

		delayed.complete(listOf(first))
		advanceUntilIdle()
		assertEquals(listOf(current), viewModel.state.value.receiverHistory)
		assertFalse(viewModel.state.value.isLoadingReceivers)
	}

	@Test
	fun sendViewModelTracksReceiverCompletionForCatalogProgress() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val accepted = ReceiverRequestModel(
			id = "request-7",
			transferId = 7UL,
			remoteEndpointId = "peer-a",
			transferName = "Photo",
			receiverName = "Receiver",
			receiverDeviceName = null,
			appVersion = "1.0",
			status = ReceiverDeliveryStatus.Accepted,
			reason = null,
			requestedAt = 1L,
			respondedAt = 2L,
			completedAt = null,
		)
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(isInitialized = true, transfers = listOf(sentTransfer(7UL)))
			requests[7UL] = listOf(accepted)
		}
		val viewModel = SendViewModel(core, FakeFilePreviewRepository(), UiMessageController())
		advanceUntilIdle()
		assertEquals(ReceiverDeliveryStatus.Accepted, viewModel.state.value.receiversByTransfer.getValue(7UL).single().status)

		core.requests[7UL] = listOf(accepted.copy(status = ReceiverDeliveryStatus.Completed, completedAt = 3L))
		core.mutableSignals.emit(CoreSignal.ReceiverHistoryChanged(7UL))
		advanceUntilIdle()

		assertEquals(ReceiverDeliveryStatus.Completed, viewModel.state.value.receiversByTransfer.getValue(7UL).single().status)
	}

	@Test
	fun sendViewModelReadsSenderSamplesWhenAProviderRequestMovesOrEnds() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val sample = SenderProgressModel(TransferIdentityModel.Invitation(7UL), "key-a", 1UL, 40UL)
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(isInitialized = true, transfers = listOf(sentTransfer(7UL)))
			senderProgress = listOf(sample)
		}
		val viewModel = SendViewModel(core, FakeFilePreviewRepository(), UiMessageController())
		advanceUntilIdle()
		assertEquals(0, core.senderProgressReads, "no provider activity, no read")

		fun providerEvent(id: String, phase: String, direction: String?) = CoreEventModel(
			id = id, revision = 1UL, timestamp = 1L, scope = "transfer", transferId = 7UL,
			direction = direction, phase = phase, kind = "progress", dataJson = "{}",
		)
		core.mutableState.update { it.copy(events = listOf(providerEvent("e1", "transfer", "send")) + it.events) }
		advanceUntilIdle()
		assertEquals(listOf(sample), viewModel.coreState.value.senderProgress)

		// The request leaves the core's list after its last transfer event; the obligation event clears it.
		core.senderProgress = emptyList()
		core.mutableState.update { it.copy(events = listOf(providerEvent("e2", "runtime_obligation", null)) + it.events) }
		advanceUntilIdle()
		assertEquals(emptyList(), viewModel.coreState.value.senderProgress)
		assertEquals(2, core.senderProgressReads)
	}

	@Test
	fun sendViewModelChangesWhoCanReceiveATransfer() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(isInitialized = true, transfers = listOf(sentTransfer(7UL)))
		}
		val viewModel = SendViewModel(core, FakeFilePreviewRepository(), UiMessageController())
		advanceUntilIdle()

		viewModel.setAccessPolicy(7UL, ShareAccessPolicy.AnyoneWithTransfer)
		advanceUntilIdle()

		assertEquals(listOf(7UL to ShareAccessPolicy.AnyoneWithTransfer), core.accessPolicyChanges)
		assertEquals(ShareAccessPolicy.AnyoneWithTransfer, viewModel.coreState.value.transfers.single().accessPolicy)
	}

	@Test
	fun sendViewModelStopsSharingOnlyAfterConfirmation() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(isInitialized = true, transfers = listOf(sentTransfer(7UL)))
		}
		val viewModel = SendViewModel(
			core,
			FakeFilePreviewRepository(),
			UiMessageController(),
		)
		advanceUntilIdle()

		viewModel.requestStopSharing(7UL)
		advanceUntilIdle()
		assertEquals(7UL, viewModel.state.value.stopTargetTransferId)
		assertEquals(emptyList<ULong>(), core.cancelledTransfers)

		viewModel.dismissStopSharing()
		viewModel.confirmStopSharing()
		advanceUntilIdle()
		assertEquals(emptyList<ULong>(), core.cancelledTransfers)

		viewModel.requestStopSharing(7UL)
		viewModel.confirmStopSharing()
		advanceUntilIdle()

		assertEquals(null, viewModel.state.value.stopTargetTransferId)
		assertEquals(listOf(7UL), core.cancelledTransfers)
	}

	@Test
	fun sendMenuOpensAndCloses() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val viewModel = SendViewModel(FakeCoreGateway(), FakeFilePreviewRepository(), UiMessageController())

		viewModel.openSendMenu()
		assertTrue(viewModel.state.value.isSendMenuOpen)
		viewModel.closeSendMenu()
		assertFalse(viewModel.state.value.isSendMenuOpen)
	}

	@Test
	fun sendDeletionRemovesCoreTransferAndOwnedPreview() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(isInitialized = true, transfers = listOf(
				com.vnidrop.app.core.Transfer(
					localId = "send-7", transferId = 7UL,
					direction = com.vnidrop.app.core.TransferDirection.Send,
					status = com.vnidrop.app.core.TransferStatus.Sharing,
					peerId = null, transferName = "Photo", contentHash = "hash",
					fileCount = 1UL, totalSize = 42UL, ticket = "ticket",
					accessPolicy = ShareAccessPolicy.RequireApproval, createdAt = 1, updatedAt = 1,
				),
			))
		}
		val previews = FakeFilePreviewRepository()
		previews.save(7UL, byteArrayOf(1, 2, 3))
		val viewModel = SendViewModel(core, previews, UiMessageController())
		advanceUntilIdle()
		viewModel.openTransfer(7UL)
		viewModel.requestDeleteTransfer()
		viewModel.confirmDeleteTransfer()
		advanceUntilIdle()

		assertEquals(listOf(7UL), core.deletedTransfers)
		assertFalse(7UL in previews.previews.value)
		assertEquals(null, viewModel.state.value.selectedTransferId)
		assertFalse(viewModel.state.value.isDeleteConfirmationOpen)
	}

	@Test
	fun receiveViewModelBuildsStateFromPreferences() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("ticket"))
		advanceUntilIdle()
		assertTrue(viewModel.state.value.canReceive(coreInitialized = true))
		assertEquals("Receiver", viewModel.state.value.receiverName)
	}

	@Test
	fun receiveViewModelOpensOnlyTheFilesOfTheChosenReceivedTransfer() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val mine = ReceivedArtifactModel("a", "receive-21", "content://media/1", uniffi.vnidrop.ReceivedLocatorKind.ANDROID_MEDIA_STORE, 27UL)
		val other = ReceivedArtifactModel("b", "receive-22", "content://media/2", uniffi.vnidrop.ReceivedLocatorKind.ANDROID_MEDIA_STORE, 9UL)
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(
				isInitialized = true,
				transfers = listOf(receivedTransfer(21UL, TransferStatus.Done), receivedTransfer(22UL, TransferStatus.Done)),
			)
			receivedArtifactsResult = Result.success(listOf(other, mine))
		}
		val files = FakeFileSystemService(folder).apply { canOpenFiles = true }
		val viewModel = ReceiveViewModel(core, files, preferences(), UiMessageController())
		advanceUntilIdle()

		viewModel.openReceivedTransfer(21UL)
		advanceUntilIdle()

		assertEquals(listOf(listOf(mine)), files.openedArtifacts)
	}

	@Test
	fun receiveViewModelDeletesOneTerminalHistoryItem() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(isInitialized = true, transfers = listOf(receivedTransfer(21UL, TransferStatus.Done)))
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()

		viewModel.requestDeleteHistoryItem(21UL)
		viewModel.confirmHistoryDelete()
		advanceUntilIdle()

		assertEquals(listOf(21UL), core.deletedTransfers)
		assertEquals(null, viewModel.state.value.historyDeleteTarget)
	}

	@Test
	fun receiveViewModelClearHistoryUsesAtomicCoreOperationAndKeepsActiveReceive() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			clearReceiveHistoryResult = Result.success(2UL)
			mutableState.value = CoreState(
				isInitialized = true,
				transfers = listOf(
					receivedTransfer(21UL, TransferStatus.Done),
					receivedTransfer(22UL, TransferStatus.Failed),
					receivedTransfer(23UL, TransferStatus.Receiving),
				),
			)
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()

		viewModel.requestClearHistory()
		assertEquals(ReceiveHistoryDeleteTarget.All, viewModel.state.value.historyDeleteTarget)
		viewModel.confirmHistoryDelete()
		advanceUntilIdle()

		assertEquals(1, core.clearReceiveHistoryCount)
		assertEquals(listOf(23UL), core.state.value.transfers.map(Transfer::transferId))
	}

	@Test
	fun receiveViewModelKeepsDeleteConfirmationAfterFailure() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			deleteResult = Result.failure(IllegalStateException("database busy"))
			mutableState.value = CoreState(isInitialized = true, transfers = listOf(receivedTransfer(21UL, TransferStatus.Done)))
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()

		viewModel.requestDeleteHistoryItem(21UL)
		viewModel.confirmHistoryDelete()
		advanceUntilIdle()

		assertEquals(ReceiveHistoryDeleteTarget.Transfer(21UL), viewModel.state.value.historyDeleteTarget)
		assertFalse(viewModel.state.value.isDeletingHistory)
	}

	@Test
	fun receiveViewModelCompletesSuccessfulReceiveAndResetsAcquisition() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
		}
		val messages = UiMessageController()
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), messages)
		advanceUntilIdle()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("ticket-abc"))
		advanceUntilIdle()

		viewModel.receive()
		advanceUntilIdle()

		assertEquals(1, core.receiveCount)
		assertEquals("ticket-abc", core.lastReceiveTicket)
		assertEquals("Receiver", core.lastReceiveReceiverName)
		assertEquals("", viewModel.state.value.ticket)
		assertFalse(viewModel.state.value.isReceiving)
		assertTrue(viewModel.state.value.isAcquisitionOpen)
		assertEquals(
			com.vnidrop.app.feature.receive.ReceiveOutcome.Received("Photo", 1UL, 42UL, folder, canRevealFolder = false),
			viewModel.state.value.outcome,
		)
		assertEquals(null, withTimeoutOrNull(1_000) { messages.messages.first() })

		viewModel.dismissAcquisition()
		assertFalse(viewModel.state.value.isAcquisitionOpen)
		assertEquals(null, viewModel.state.value.outcome)
	}

	@Test
	fun aRenamedDeviceReceivesUnderItsNewName() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
		}
		val preferences = preferences()
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences, UiMessageController())
		advanceUntilIdle()
		preferences.mutablePreferences.update { it.copy(username = "Site laptop") }
		advanceUntilIdle()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("ticket"))
		advanceUntilIdle()
		viewModel.receive()
		advanceUntilIdle()
		assertEquals("Site laptop", core.lastReceiveReceiverName)

		viewModel.setReceiverName("Front desk")
		preferences.mutablePreferences.update { it.copy(username = "Market stall") }
		advanceUntilIdle()
		assertEquals("Front desk", viewModel.state.value.receiverName, "a name typed for this receive stays")
	}

	@Test
	fun aHiddenFailedReceiveDoesNotHoldBackTheNextInvitation() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
			receiveSuspend = true
			receiveResult = Result.failure(IllegalStateException("network lost"))
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("first"))
		advanceUntilIdle()
		assertFalse(viewModel.state.value.acceptsExternalInvitation, "an undecided draft on screen queues the next one")

		viewModel.receive()
		testScheduler.runCurrent()
		viewModel.hideAcquisition()
		assertFalse(viewModel.state.value.acceptsExternalInvitation, "a receive in flight queues the next one")
		core.completeSuspendedReceive()
		advanceUntilIdle()
		assertTrue(viewModel.state.value.acceptsExternalInvitation, "nothing on screen is left to dismiss")

		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("second"))
		advanceUntilIdle()
		assertEquals("second", viewModel.state.value.ticket)
		assertTrue(viewModel.state.value.isAcquisitionOpen)
		assertEquals(null, viewModel.state.value.lastReceiveError, "the old failure does not follow the new invitation")
	}

	@Test
	fun receiveViewModelHiddenReceiveReportsCompletionAsSnackbar() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
			receiveSuspend = true
		}
		val messages = UiMessageController()
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), messages)
		advanceUntilIdle()
		viewModel.hideAcquisition()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("ticket"))
		advanceUntilIdle()
		assertTrue(viewModel.state.value.isAcquisitionOpen, "hide does nothing before a receive starts")

		viewModel.receive()
		testScheduler.runCurrent()
		viewModel.hideAcquisition()
		assertFalse(viewModel.state.value.isAcquisitionOpen)
		assertTrue(viewModel.state.value.isReceiving)
		core.completeSuspendedReceive()
		advanceUntilIdle()

		assertFalse(viewModel.state.value.isAcquisitionOpen)
		assertEquals(null, viewModel.state.value.outcome)
		assertEquals(UiText.Resource(Res.string.receive_completed), messages.messages.first().text)
	}

	@Test
	fun receiveViewModelRequestsLegacyDownloadsAccessBeforeStarting() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
		}
		val fileSystem = FakeFileSystemService(folder).apply { storagePermissionNeeded = true }
		val viewModel = ReceiveViewModel(core, fileSystem, preferences(), UiMessageController())
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("ticket"))
		advanceUntilIdle()

		assertTrue(viewModel.state.value.canReceive(coreInitialized = true))
		viewModel.receive()
		advanceUntilIdle()

		assertEquals(1, fileSystem.storagePermissionRequests)
		assertEquals(0, core.receiveCount)
		assertEquals("ticket", viewModel.state.value.ticket)
		assertTrue(viewModel.state.value.canReceive(coreInitialized = true))

		fileSystem.storagePermissionGrantedOnRequest = true
		viewModel.receive()
		advanceUntilIdle()

		assertEquals(2, fileSystem.storagePermissionRequests)
		assertEquals(1, core.receiveCount)
		assertEquals("ticket", core.lastReceiveTicket)
	}

	@Test
	fun receiveViewModelOffersCompletedFolderInFilesWhenPlatformSupportsIt() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
		}
		val fileSystem = FakeFileSystemService(folder).apply { canRevealFolder = true }
		val messages = UiMessageController()
		val viewModel = ReceiveViewModel(core, fileSystem, preferences(), messages)
		advanceUntilIdle()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("ticket"))
		advanceUntilIdle()

		viewModel.receive()
		advanceUntilIdle()
		val received = viewModel.state.value.outcome as com.vnidrop.app.feature.receive.ReceiveOutcome.Received
		assertTrue(received.canRevealFolder)

		viewModel.revealReceivedFolder()
		advanceUntilIdle()
		assertEquals(listOf(folder), fileSystem.revealedFolders)
	}

	@Test
	fun receiveViewModelUsesPlatformEffectiveFolderInsteadOfPersistedExternalFolder() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val internalFolder = ReceiveFolder(ReceiveFolderKind.FileSystemPath, "/app/Documents", "Documents")
		val fileSystem = FakeFileSystemService(folder).apply { effectiveFolder = internalFolder }
		val viewModel = ReceiveViewModel(FakeCoreGateway(), fileSystem, preferences(), UiMessageController())

		advanceUntilIdle()

		assertEquals(internalFolder, viewModel.state.value.receiveFolder)
	}

	@Test
	fun receiveViewModelOnlyProbesWhenTheEffectiveFolderChanges() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val preferences = preferences()
		val fileSystem = FakeFileSystemService(folder)
		val viewModel = ReceiveViewModel(FakeCoreGateway(), fileSystem, preferences, UiMessageController())
		advanceUntilIdle()

		preferences.mutablePreferences.value = preferences.mutablePreferences.value.copy(notificationsEnabled = true)
		advanceUntilIdle()
		assertEquals(listOf(folder), fileSystem.validatedFolders)

		val newFolder = folder.copy(value = "/alternate/Downloads")
		preferences.mutablePreferences.value = preferences.mutablePreferences.value.copy(receiveFolder = newFolder)
		advanceUntilIdle()
		assertEquals(listOf(folder, newFolder), fileSystem.validatedFolders)
		assertEquals(newFolder, viewModel.state.value.receiveFolder)
	}

	@Test
	fun receiveViewModelReportsWhenCompletedFolderCannotOpen() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
		}
		val fileSystem = FakeFileSystemService(folder).apply {
			canRevealFolder = true
			revealFolderResult = Result.failure(IllegalStateException("Files unavailable"))
		}
		val messages = UiMessageController()
		val viewModel = ReceiveViewModel(core, fileSystem, preferences(), messages)
		advanceUntilIdle()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("ticket"))
		advanceUntilIdle()
		viewModel.receive()
		advanceUntilIdle()

		viewModel.revealReceivedFolder()
		advanceUntilIdle()

		assertEquals(
			UiText.Resource(Res.string.receive_open_files_failed),
			messages.messages.first().text,
		)
	}

	@Test
	fun receiveViewModelKeepsReviewStateWhenReceiveFails() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
			receiveResult = Result.failure(IllegalStateException("sender refused"))
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.QrCode, Result.success("ticket-xyz"))
		advanceUntilIdle()

		viewModel.receive()
		advanceUntilIdle()

		assertEquals(1, core.receiveCount)
		assertTrue(viewModel.state.value.isAcquisitionOpen)
		assertEquals("ticket-xyz", viewModel.state.value.ticket)
		assertFalse(viewModel.state.value.isReceiving)
		assertTrue(viewModel.state.value.inspection != null)
		assertEquals(
			UiText.Resource(Res.string.error_permission),
			viewModel.state.value.lastReceiveError,
		)
		assertEquals(
			com.vnidrop.app.feature.receive.ReceiveOutcome.DownloadFailed(UiText.Resource(Res.string.error_permission), canRetry = true),
			viewModel.state.value.outcome,
		)

		viewModel.retryReceive()
		advanceUntilIdle()
		assertEquals(2, core.receiveCount)
		assertEquals("ticket-xyz", core.lastReceiveTicket)
	}

	@Test
	fun receiveViewModelDoesNotOfferBlindRetryForDestinationCollision() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
			receiveResult = Result.failure(VnidropException.DestinationExists("target exists"))
		}
		val messages = UiMessageController()
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), messages)
		advanceUntilIdle()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.QrCode, Result.success("ticket"))
		advanceUntilIdle()

		viewModel.receive()
		advanceUntilIdle()

		assertEquals(
			com.vnidrop.app.feature.receive.ReceiveOutcome.DownloadFailed(UiText.Resource(Res.string.error_destination_exists), canRetry = false),
			viewModel.state.value.outcome,
		)
		assertEquals(null, withTimeoutOrNull(1_000) { messages.messages.first() })
		viewModel.retryReceive()
		advanceUntilIdle()
		assertEquals(1, core.receiveCount)
	}

	@Test
	fun receiveViewModelHiddenFailureKeepsSnackbarWithoutBlindRetry() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
			receiveResult = Result.failure(VnidropException.DestinationExists("target exists"))
			receiveSuspend = true
		}
		val messages = UiMessageController()
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), messages)
		advanceUntilIdle()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.QrCode, Result.success("ticket"))
		advanceUntilIdle()
		viewModel.receive()
		testScheduler.runCurrent()
		viewModel.hideAcquisition()
		core.completeSuspendedReceive()
		advanceUntilIdle()

		val message = messages.messages.first()
		assertEquals(UiText.Resource(Res.string.error_destination_exists), message.text)
		assertEquals(null, message.actionLabel)
		assertEquals(null, viewModel.state.value.outcome)
	}

	@Test
	fun receiveViewModelCancelUsesActiveTransferId() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(
				isInitialized = true,
				transfers = listOf(receivedTransfer(33UL, TransferStatus.Receiving)),
			)
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()
		viewModel.cancelActiveReceive()
		advanceUntilIdle()
		assertEquals(listOf(33UL), core.cancelledTransfers)
	}

	@Test
	fun receiveViewModelQueuesCancelForTheInspectedInvitation() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
			receiveSuspend = true
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()
		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.QrCode, Result.success("ticket"))
		advanceUntilIdle()
		viewModel.receive()
		advanceUntilIdle()
		core.mutableSignals.emit(CoreSignal.TransfersChanged(88UL))
		advanceUntilIdle()
		viewModel.cancelActiveReceive()
		advanceUntilIdle()
		assertTrue(core.cancelledTransfers.isEmpty())
		core.mutableSignals.emit(CoreSignal.TransfersChanged(1UL, receiveStarted = true))
		advanceUntilIdle()
		assertEquals(listOf(1UL), core.cancelledTransfers)
		core.completeSuspendedReceive()
		advanceUntilIdle()
	}

	@Test
	fun receiveViewModelClearsTicketWhenInspectionFailsButKeepsAcquisitionOpen() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.failure(IllegalArgumentException("invalid ticket"))
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()

		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("bad-ticket"))
		advanceUntilIdle()

		assertTrue(viewModel.state.value.isAcquisitionOpen)
		assertEquals("", viewModel.state.value.ticket)
		assertEquals(null, viewModel.state.value.inspection)
		assertFalse(viewModel.state.value.isInspecting)
		val unusable = viewModel.state.value.outcome as com.vnidrop.app.feature.receive.ReceiveOutcome.InvitationUnusable
		assertEquals(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, unusable.method)

		viewModel.clearOutcome()
		assertTrue(viewModel.state.value.isAcquisitionOpen)
		assertEquals(null, viewModel.state.value.outcome)
	}

	@Test
	fun receiveViewModelIgnoresDeleteForActiveReceive() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = CoreState(
				isInitialized = true,
				transfers = listOf(receivedTransfer(21UL, TransferStatus.Receiving)),
			)
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()

		viewModel.requestDeleteHistoryItem(21UL)
		assertEquals(null, viewModel.state.value.historyDeleteTarget)
	}

	@Test
	fun receiveViewModelDismissResetsIdleAcquisitionButNotWhileReceiving() = runTest {
		Dispatchers.setMain(StandardTestDispatcher(testScheduler))
		val core = FakeCoreGateway().apply {
			mutableState.value = mutableState.value.copy(isInitialized = true)
			inspectionResult = Result.success(sampleTicketInspection())
			// Keep receive suspended so dismiss can be asserted mid-transfer.
			receiveResult = Result.success(Unit)
			receiveSuspend = true
		}
		val viewModel = ReceiveViewModel(core, FakeFileSystemService(folder), preferences(), UiMessageController())
		advanceUntilIdle()

		viewModel.openAcquisition()
		viewModel.dismissAcquisition()
		assertFalse(viewModel.state.value.isAcquisitionOpen)

		viewModel.onInvitationResult(com.vnidrop.app.feature.receive.ReceiveMethod.InvitationFile, Result.success("ticket"))
		advanceUntilIdle()
		viewModel.receive()
		// Start receive but do not finish the suspended core call yet.
		testScheduler.runCurrent()
		assertTrue(viewModel.state.value.isReceiving)
		viewModel.dismissAcquisition()
		assertTrue(viewModel.state.value.isAcquisitionOpen)
		assertEquals("ticket", viewModel.state.value.ticket)

		core.completeSuspendedReceive()
		advanceUntilIdle()
		assertTrue(viewModel.state.value.outcome is com.vnidrop.app.feature.receive.ReceiveOutcome.Received)
		viewModel.dismissAcquisition()
		assertFalse(viewModel.state.value.isAcquisitionOpen)
	}

	private fun preferences() = FakePreferencesRepository(
		AppPreferences(
			username = "Receiver",
			receiveFolder = folder,
			themeMode = ThemeMode.System,
			notificationsEnabled = false,
			diagnosticsInstallId = "test-install",
		),
	)

	private fun environment() = PlatformEnvironment("Test", "1.0", "/tmp/vnidrop")

	private fun settingsViewModel(
		preferences: PreferencesRepository = preferences(),
		notifications: FakeNotificationService = FakeNotificationService(),
		transport: DiagnosticsTransport = RecordingDiagnosticsTransport(),
		fileSystem: FakeFileSystemService = FakeFileSystemService(folder),
		repository: FakeCoreGateway = FakeCoreGateway(),
		messages: UiMessageController = UiMessageController(),
	) = SettingsViewModel(
		environment(),
		{ DeviceInfo("Device", "Model", "OS", "Wi-Fi", "80%") },
		fileSystem,
		repository,
		preferences,
		notifications,
		messages,
		BugReportService(
			preferencesRepository = preferences,
			transport = transport,
			appVersion = "1.0",
			platform = "Test",
			logReader = { "sample log line" },
		),
	)

	private fun receivedTransfer(id: ULong, status: TransferStatus) = Transfer(
		localId = "receive-$id",
		transferId = id,
		direction = TransferDirection.Receive,
		status = status,
		peerId = null,
		transferName = "Received $id",
		contentHash = "hash-$id",
		fileCount = 1UL,
		totalSize = 42UL,
		ticket = null,
		accessPolicy = ShareAccessPolicy.RequireApproval,
		createdAt = 1L,
		updatedAt = 1L,
	)

	private fun sentTransfer(id: ULong) = Transfer(
		localId = "send-$id",
		transferId = id,
		direction = TransferDirection.Send,
		status = TransferStatus.Sharing,
		peerId = null,
		transferName = "Sent $id",
		contentHash = "hash-$id",
		fileCount = 1UL,
		totalSize = 42UL,
		ticket = "ticket-$id",
		accessPolicy = ShareAccessPolicy.RequireApproval,
		createdAt = 1L,
		updatedAt = 1L,
	)

	private fun sampleTicketInspection() = com.vnidrop.app.core.TicketInspectionModel(
		kind = "vnidrop",
		metadata = com.vnidrop.app.core.TransferMetadataModel(1UL, "Photo", null, "hash", 1UL, 42UL),
	)

	private companion object {
		val folder = ReceiveFolder(ReceiveFolderKind.FileSystemPath, "/tmp", "Downloads")
	}
}
