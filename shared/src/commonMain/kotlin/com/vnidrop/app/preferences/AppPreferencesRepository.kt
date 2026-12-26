package com.vnidrop.app.preferences

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.preferencesOf
import androidx.datastore.preferences.core.stringPreferencesKey
import com.vnidrop.app.core.FileSystemService
import com.vnidrop.app.core.ReceiveFolder
import com.vnidrop.app.core.ReceiveFolderKind
import com.vnidrop.app.core.RelayMode
import com.vnidrop.app.core.RelaySettings
import com.vnidrop.app.ui.theme.ThemeMode
import com.vnidrop.app.util.randomUuidString
import kotlin.concurrent.atomics.AtomicReference
import kotlin.concurrent.atomics.ExperimentalAtomicApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okio.Path.Companion.toPath

data class AppPreferences(
	val username: String,
	val receiveFolder: ReceiveFolder,
	val themeMode: ThemeMode,
	val notificationsEnabled: Boolean,
	/** Stable anonymous install id for bug-report correlation; never an account or advertising id. */
	val diagnosticsInstallId: String = "",
	val relaySettings: RelaySettings = RelaySettings(),
	val useDynamicColors: Boolean = false,
	val notificationTopics: NotificationTopics = NotificationTopics(),
)

/** Which kinds of notification are shown while notifications are on; all by default. */
data class NotificationTopics(
	/** Receivers and devices waiting for this device's approval. */
	val requests: Boolean = true,
	/** Transfers that saved devices send directly. */
	val devices: Boolean = true,
	/** Completed and failed deliveries. */
	val finished: Boolean = true,
)

enum class NotificationTopic { Requests, Devices, Finished }

class AppPreferencesDefaults(
	val username: String,
	val receiveFolder: ReceiveFolder,
	val themeMode: ThemeMode,
	val notificationsEnabled: Boolean = false,
)

interface PreferencesRepository {
	val preferences: Flow<AppPreferences>
	suspend fun setUsername(username: String)
	suspend fun setReceiveFolder(folder: ReceiveFolder)
	suspend fun resetReceiveFolder()
	suspend fun setDynamicColors(enabled: Boolean)
	suspend fun setThemeMode(mode: ThemeMode)
	suspend fun setNotificationsEnabled(enabled: Boolean)
	suspend fun setNotificationTopic(topic: NotificationTopic, enabled: Boolean)
	suspend fun setRelaySettings(settings: RelaySettings)
	/** Ensures a durable install id exists and returns it. */
	suspend fun ensureDiagnosticsInstallId(): String
}

class AppPreferencesRepository(
	private val dataStore: DataStore<Preferences>,
	private val defaults: AppPreferencesDefaults,
	private val fileSystem: FileSystemService? = null,
) : PreferencesRepository {
	private val receiveFolderUpdates = Mutex()
	override val preferences: Flow<AppPreferences> = dataStore.data
		.catch {
			emit(preferencesOf(PreferenceKeys.RelayMode to RelayMode.StrictCustom.name))
		}
		.map { prefs ->
			val storedRelayMode = prefs[PreferenceKeys.RelayMode]
			val parsedRelayMode = storedRelayMode?.let(::relayModeOrNull)
			val relayMode = when (storedRelayMode) {
				null -> RelayMode.Automatic
				else -> parsedRelayMode ?: RelayMode.StrictCustom
			}
			val relayUrls = if (storedRelayMode != null && parsedRelayMode == null) {
				emptyList()
			} else {
				prefs[PreferenceKeys.RelayUrls]
					.orEmpty()
					.lineSequence()
					.map(String::trim)
					.filter(String::isNotEmpty)
					.distinct()
					.toList()
			}
			AppPreferences(
				username = prefs[PreferenceKeys.Username]?.takeIf { it.isNotBlank() } ?: defaults.username,
				receiveFolder = resolveReceiveFolder(prefs, defaults.receiveFolder),
				useDynamicColors = prefs[PreferenceKeys.DynamicColors] ?: false,
				themeMode = prefs[PreferenceKeys.ThemeMode]?.let { themeModeOrNull(it) } ?: defaults.themeMode,
				notificationsEnabled = prefs[PreferenceKeys.NotificationsEnabled] ?: defaults.notificationsEnabled,
				diagnosticsInstallId = prefs[PreferenceKeys.DiagnosticsInstallId].orEmpty(),
				notificationTopics = NotificationTopics(
					requests = prefs[PreferenceKeys.NotifyRequests] ?: true,
					devices = prefs[PreferenceKeys.NotifyDevices] ?: true,
					finished = prefs[PreferenceKeys.NotifyFinished] ?: true,
				),
				relaySettings = RelaySettings(
					mode = relayMode,
					relayUrls = relayUrls,
				),
			)
		}

	override suspend fun setUsername(username: String) {
		dataStore.edit { prefs ->
			prefs[PreferenceKeys.Username] = username.trim()
		}
	}

	override suspend fun setReceiveFolder(folder: ReceiveFolder) {
		receiveFolderUpdates.withLock {
			val save: suspend () -> Unit = {
				dataStore.edit { prefs ->
					prefs[PreferenceKeys.ReceiveFolderKind] = folder.kind.name
					prefs[PreferenceKeys.ReceiveFolderValue] = folder.value
					prefs[PreferenceKeys.ReceiveFolderDisplayName] = folder.displayName
				}
			}
			if (fileSystem != null) fileSystem.commitReceiveFolderAccess(folder, save) else save()
		}
	}

	internal suspend fun reconcileReceiveFolderAccess() = receiveFolderUpdates.withLock {
		fileSystem?.reconcileReceiveFolderAccess(resolveReceiveFolder(dataStore.data.first(), defaults.receiveFolder))
	}

	override suspend fun resetReceiveFolder() {
		setReceiveFolder(defaults.receiveFolder)
	}

	override suspend fun setDynamicColors(enabled: Boolean) {
		dataStore.edit { it[PreferenceKeys.DynamicColors] = enabled }
	}

	override suspend fun setThemeMode(mode: ThemeMode) {
		dataStore.edit { prefs ->
			prefs[PreferenceKeys.ThemeMode] = mode.name
		}
	}

	override suspend fun setNotificationsEnabled(enabled: Boolean) {
		dataStore.edit { prefs ->
			prefs[PreferenceKeys.NotificationsEnabled] = enabled
		}
	}

	override suspend fun setNotificationTopic(topic: NotificationTopic, enabled: Boolean) {
		dataStore.edit { prefs ->
			prefs[
				when (topic) {
					NotificationTopic.Requests -> PreferenceKeys.NotifyRequests
					NotificationTopic.Devices -> PreferenceKeys.NotifyDevices
					NotificationTopic.Finished -> PreferenceKeys.NotifyFinished
				},
			] = enabled
		}
	}

	override suspend fun setRelaySettings(settings: RelaySettings) {
		dataStore.edit { prefs ->
			prefs[PreferenceKeys.RelayMode] = settings.mode.name
			prefs[PreferenceKeys.RelayUrls] = settings.relayUrls.joinToString("\n")
		}
	}

	override suspend fun ensureDiagnosticsInstallId(): String {
		val existing = preferences.first().diagnosticsInstallId
		if (existing.isNotBlank()) return existing
		val created = randomUuidString()
		dataStore.edit { prefs ->
			if (prefs[PreferenceKeys.DiagnosticsInstallId].isNullOrBlank()) {
				prefs[PreferenceKeys.DiagnosticsInstallId] = created
			}
		}
		return preferences.first().diagnosticsInstallId.ifBlank { created }
	}
}

/**
 * Returns the process-wide DataStore for [appDataDir]. DataStore allows only one active
 * instance per file, and its own scope outlives `AppGraph.close()`, so an Android relaunch
 * in the same process must reuse it instead of opening a second one.
 */
@OptIn(ExperimentalAtomicApi::class)
fun createAppPreferencesDataStore(appDataDir: String): DataStore<Preferences> {
	val path = "$appDataDir/$AppPreferencesFileName"
	while (true) {
		val current = appPreferencesDataStores.load()
		current[path]?.let { return it }
		// A DataStore opens its file lazily, so a candidate that loses this race is never used.
		val created = PreferenceDataStoreFactory.createWithPath(produceFile = { path.toPath() })
		if (appPreferencesDataStores.compareAndSet(current, current + (path to created))) return created
	}
}

@OptIn(ExperimentalAtomicApi::class)
private val appPreferencesDataStores = AtomicReference(emptyMap<String, DataStore<Preferences>>())

private object PreferenceKeys {
	val Username = stringPreferencesKey("username")
	val ReceiveFolderKind = stringPreferencesKey("receive_folder_kind")
	val ReceiveFolderValue = stringPreferencesKey("receive_folder_value")
	val ReceiveFolderDisplayName = stringPreferencesKey("receive_folder_display_name")
	val DynamicColors = booleanPreferencesKey("dynamic_colors")
	val ThemeMode = stringPreferencesKey("theme_mode")
	val NotificationsEnabled = booleanPreferencesKey("notifications_enabled")
	val NotifyRequests = booleanPreferencesKey("notify_requests")
	val NotifyDevices = booleanPreferencesKey("notify_devices")
	val NotifyFinished = booleanPreferencesKey("notify_finished")
	val DiagnosticsInstallId = stringPreferencesKey("diagnostics_install_id")
	val RelayMode = stringPreferencesKey("relay_mode")
	val RelayUrls = stringPreferencesKey("relay_urls")
}

private fun resolveReceiveFolder(prefs: Preferences, defaults: ReceiveFolder): ReceiveFolder {
	val kind = prefs[PreferenceKeys.ReceiveFolderKind]?.let { receiveFolderKindOrNull(it) }
		?: defaults.kind
	val value = prefs[PreferenceKeys.ReceiveFolderValue]?.takeIf { it.isNotBlank() }
		?: defaults.value
	val displayName = prefs[PreferenceKeys.ReceiveFolderDisplayName]?.takeIf { it.isNotBlank() }
		?: defaults.displayName
	// Older Android builds defaulted to app-private "Downloads" paths that are
	// invisible in the system Downloads UI. Promote those back to the shared
	// public Downloads default so receive matches desktop expectations.
	if (kind == ReceiveFolderKind.FileSystemPath && isLegacyAndroidAppDownloadsPath(value)) {
		return defaults
	}
	return ReceiveFolder(kind = kind, value = value, displayName = displayName)
}

private fun isLegacyAndroidAppDownloadsPath(path: String): Boolean {
	// Typical: /storage/emulated/0/Android/data/<pkg>/files/Download[s]
	val normalized = path.replace('\\', '/')
	return normalized.contains("/Android/data/") &&
		(normalized.endsWith("/files/Download") ||
			normalized.endsWith("/files/Downloads") ||
			normalized.contains("/files/Download/") ||
			normalized.contains("/files/Downloads/"))
}

private fun receiveFolderKindOrNull(raw: String): ReceiveFolderKind? =
	runCatching { ReceiveFolderKind.valueOf(raw) }.getOrNull()

private fun themeModeOrNull(raw: String): ThemeMode? =
	runCatching { ThemeMode.valueOf(raw) }.getOrNull()

private fun relayModeOrNull(raw: String): RelayMode? =
	if (raw == "Custom") RelayMode.StrictCustom
	else runCatching { RelayMode.valueOf(raw) }.getOrNull()

private const val AppPreferencesFileName = "app_preferences.preferences_pb"
