package com.vnidrop.app.preferences

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import com.vnidrop.app.core.ReceiveFolder
import com.vnidrop.app.core.ReceiveFolderKind
import com.vnidrop.app.core.RelayMode
import com.vnidrop.app.core.RelaySettings
import com.vnidrop.app.ui.theme.ThemeMode
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.runBlocking

class AppPreferencesRepositoryTest {
	@Test
	fun systemColorsDefaultOffAndOptInPersistsWithoutChangingThemeMode() = runBlocking {
		val repository = repositoryForTest()
		val original = repository.preferences.first()
		assertEquals(false, original.useDynamicColors)
		repository.setDynamicColors(true)
		assertEquals(original.copy(useDynamicColors = true), repository.preferences.first())
		repository.setThemeMode(ThemeMode.Dark)
		assertEquals(original.copy(useDynamicColors = true, themeMode = ThemeMode.Dark), repository.preferences.first())
		repository.setDynamicColors(false)
		assertEquals(original.copy(themeMode = ThemeMode.Dark), repository.preferences.first())
	}

	@Test
	fun notificationTopicsDefaultOnAndEachPersistsAlone() = runBlocking {
		val repository = repositoryForTest()
		assertEquals(NotificationTopics(), repository.preferences.first().notificationTopics)
		repository.setNotificationTopic(NotificationTopic.Devices, false)
		assertEquals(NotificationTopics(devices = false), repository.preferences.first().notificationTopics)
		repository.setNotificationTopic(NotificationTopic.Finished, false)
		repository.setNotificationTopic(NotificationTopic.Devices, true)
		assertEquals(NotificationTopics(finished = false), repository.preferences.first().notificationTopics)
	}

	@Test
	fun preferencesUseDefaultsWhenNothingIsStored() = runBlocking {
		val repository = repositoryForTest()

		val preferences = repository.preferences.first()

		assertEquals("Device Name", preferences.username)
		assertEquals(defaultFolder, preferences.receiveFolder)
		assertEquals(ThemeMode.System, preferences.themeMode)
		assertEquals(RelaySettings(), preferences.relaySettings)
	}

	@Test
	fun customRelaySettingsArePersisted() = runBlocking {
		val repository = repositoryForTest()
		val custom = RelaySettings(
			mode = RelayMode.StrictCustom,
			relayUrls = listOf("https://relay.example.com", "https://backup.example.com:443"),
		)

		repository.setRelaySettings(custom)

		assertEquals(custom, repository.preferences.first().relaySettings)
	}

	@Test
	fun secondRepositoryOnSameDirectoryReadsAndWritesAfterFirstWasUsed() = runBlocking {
		val directory = Files.createTempDirectory("vnidrop-preferences-test").toString()
		val first = repositoryForTest(directory = directory)
		first.setUsername("First")
		assertEquals("First", first.preferences.first().username)

		val second = repositoryForTest(directory = directory)
		assertEquals("First", second.preferences.first().username)
		second.setUsername("Second")

		assertEquals("Second", second.preferences.first().username)
		assertEquals("Second", first.preferences.first().username)
	}

	@Test
	fun legacyCustomRelayModeMigratesToStrictCustom() = runBlocking {
		val directory = Files.createTempDirectory("vnidrop-preferences-test").toString()
		val dataStore = createAppPreferencesDataStore(directory)
		dataStore.edit { preferences ->
			preferences[stringPreferencesKey("relay_mode")] = "Custom"
			preferences[stringPreferencesKey("relay_urls")] = "https://relay.example.com"
		}
		val repository = AppPreferencesRepository(
			dataStore = dataStore,
			defaults = AppPreferencesDefaults(
				username = "Device Name",
				receiveFolder = defaultFolder,
				themeMode = ThemeMode.System,
			),
		)

		assertEquals(
			RelaySettings(RelayMode.StrictCustom, listOf("https://relay.example.com")),
			repository.preferences.first().relaySettings,
		)
	}

	@Test
	fun unknownStoredRelayModeFailsClosedAndCanBeReset() = runBlocking {
		val directory = Files.createTempDirectory("vnidrop-preferences-test").toString()
		val dataStore = createAppPreferencesDataStore(directory)
		dataStore.edit { preferences ->
			preferences[stringPreferencesKey("relay_mode")] = "FUTURE_MODE"
			preferences[stringPreferencesKey("relay_urls")] = "https://relay.example.com"
		}
		val repository = AppPreferencesRepository(
			dataStore = dataStore,
			defaults = AppPreferencesDefaults(
				username = "Device Name",
				receiveFolder = defaultFolder,
				themeMode = ThemeMode.System,
			),
		)

		assertEquals(RelaySettings(RelayMode.StrictCustom), repository.preferences.first().relaySettings)

		repository.setRelaySettings(RelaySettings())
		assertEquals(RelaySettings(), repository.preferences.first().relaySettings)
	}

	@Test
	fun unreadablePreferencesFailClosedInsteadOfUsingPublicRelays() = runBlocking {
		val dataStore = object : DataStore<Preferences> {
			override val data = flow<Preferences> {
				throw IllegalStateException("corrupt preferences")
			}

			override suspend fun updateData(
				transform: suspend (t: Preferences) -> Preferences,
			): Preferences = error("not used")
		}
		val repository = AppPreferencesRepository(
			dataStore = dataStore,
			defaults = AppPreferencesDefaults(
				username = "Device Name",
				receiveFolder = defaultFolder,
				themeMode = ThemeMode.System,
			),
		)

		assertEquals(RelaySettings(RelayMode.StrictCustom), repository.preferences.first().relaySettings)
	}

	@Test
	fun themeModeIsPersisted() = runBlocking {
		val repository = repositoryForTest()

		repository.setThemeMode(ThemeMode.Dark)

		assertEquals(ThemeMode.Dark, repository.preferences.first().themeMode)
	}

	@Test
	fun notificationOptInIsDisabledByDefaultAndPersisted() = runBlocking {
		val repository = repositoryForTest()

		assertEquals(false, repository.preferences.first().notificationsEnabled)
		repository.setNotificationsEnabled(true)
		assertEquals(true, repository.preferences.first().notificationsEnabled)
	}

	@Test
	fun legacyAndroidAppDownloadsPathIsPromotedToDefault() = runBlocking {
		val publicDefault = ReceiveFolder(
			kind = ReceiveFolderKind.AndroidPublicDownloads,
			value = "media-store:downloads",
			displayName = "Downloads",
		)
		val repository = repositoryForTest(default = publicDefault)
		repository.setReceiveFolder(
			ReceiveFolder(
				kind = ReceiveFolderKind.FileSystemPath,
				value = "/storage/emulated/0/Android/data/com.vnidrop.app/files/Downloads",
				displayName = "App downloads",
			),
		)

		assertEquals(publicDefault, repository.preferences.first().receiveFolder)
	}

	@Test
	fun customFileSystemFolderIsNotPromotedAway() = runBlocking {
		val repository = repositoryForTest()
		val custom = ReceiveFolder(
			kind = ReceiveFolderKind.FileSystemPath,
			value = "/tmp/custom-receive",
			displayName = "Custom",
		)
		repository.setReceiveFolder(custom)
		assertEquals(custom, repository.preferences.first().receiveFolder)
	}

	private fun repositoryForTest(
		default: ReceiveFolder = defaultFolder,
		directory: String = Files.createTempDirectory("vnidrop-preferences-test").toString(),
	): AppPreferencesRepository {
		return AppPreferencesRepository(
			dataStore = createAppPreferencesDataStore(directory),
			defaults = AppPreferencesDefaults(
				username = "Device Name",
				receiveFolder = default,
				themeMode = ThemeMode.System,
			),
		)
	}

	private companion object {
		val defaultFolder = ReceiveFolder(
			kind = ReceiveFolderKind.FileSystemPath,
			value = "/tmp/Downloads",
			displayName = "Downloads",
		)
	}
}
