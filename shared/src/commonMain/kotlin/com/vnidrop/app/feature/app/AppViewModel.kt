package com.vnidrop.app.feature.app

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.vnidrop.app.AppDependencies
import com.vnidrop.app.AppGraph
import com.vnidrop.app.PlatformEnvironment
import com.vnidrop.app.core.CoreGateway
import com.vnidrop.app.logging.AppLogger
import com.vnidrop.app.core.RelayMode
import com.vnidrop.app.preferences.PreferencesRepository
import com.vnidrop.app.ui.feedback.UiMessageController
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.feedback.toUiText
import com.vnidrop.app.ui.navigation.AppDestination
import com.vnidrop.app.ui.theme.ThemeMode
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import uniffi.vnidrop.VnidropException

data class AppState(
	val destination: AppDestination = AppDestination.Transfers,
	val themeMode: ThemeMode = ThemeMode.System,
	val useDynamicColors: Boolean = false,
	/** True after the first core initialize attempt finishes (success or failure). */
	val startupSettled: Boolean = false,
	/** Why the last core initialize attempt failed, until the user retries or moves on. */
	val startupError: UiText? = null,
	/** Set when retrying cannot help, so the error page offers what can. */
	val startupRecovery: StartupRecovery? = null,
	val isResettingIdentity: Boolean = false,
)

enum class StartupRecovery {
	/** The stored identity is missing or corrupted; only a reset to a new identity continues. */
	IdentityUnrecoverable,
	/** Secure storage cannot be reached at all; reinstalling is the remedy, not retrying. */
	SecureStorageUnavailable,
	/**
	 * Only the person's own relays are allowed and the core could not start. Retry helps only
	 * once they are back, so the page also offers Network settings; the policy is not relaxed.
	 */
	StrictRelayUnreachable,
}

internal fun Throwable.startupRecovery(): StartupRecovery? = when (this) {
	is VnidropException.SecureStorageMissing, is VnidropException.SecureStorageCorrupted -> StartupRecovery.IdentityUnrecoverable
	// A locked store unlocks, so Retry stays the answer there.
	is VnidropException.SecureStorageUnavailable -> StartupRecovery.SecureStorageUnavailable
	else -> null
}

class AppGraphViewModel(dependencies: AppDependencies) : ViewModel() {
	val graph = AppGraph(dependencies)

	override fun onCleared() {
		graph.close()
		super.onCleared()
	}
}

class AppViewModel(
	private val environment: PlatformEnvironment,
	private val repository: CoreGateway,
	private val preferencesRepository: PreferencesRepository,
	private val messages: UiMessageController,
) : ViewModel() {
	private val _state = MutableStateFlow(AppState())
	val state: StateFlow<AppState> = _state.asStateFlow()

	init {
		AppLogger.info("lifecycle", "app started", mapOf("platform" to environment.name))
		startCore()
		viewModelScope.launch {
			preferencesRepository.preferences.collect { preferences ->
				_state.update { it.copy(useDynamicColors = preferences.useDynamicColors, themeMode = preferences.themeMode) }
			}
		}
	}

	fun retryStartup() {
		val current = _state.value
		if (!current.startupSettled || current.startupError == null) return
		_state.update { it.copy(startupSettled = false, startupError = null, startupRecovery = null) }
		startCore()
	}

	fun resetUnrecoverableIdentity() {
		val current = _state.value
		if (current.startupRecovery != StartupRecovery.IdentityUnrecoverable || current.isResettingIdentity) return
		_state.update { it.copy(isResettingIdentity = true) }
		viewModelScope.launch {
			val relaySettings = preferencesRepository.preferences.first().relaySettings
			repository.resetUnrecoverableIdentity(environment.defaultCoreDataDir, relaySettings).fold(
				onSuccess = {
					AppLogger.info("lifecycle", "device identity reset")
					_state.update { it.copy(isResettingIdentity = false, startupError = null, startupRecovery = null) }
				},
				onFailure = { error ->
					messages.error(error)
					_state.update { it.copy(isResettingIdentity = false) }
				},
			)
		}
	}

	fun dismissStartupError() {
		_state.update { it.copy(startupError = null) }
	}

	private fun startCore() {
		viewModelScope.launch {
			val relaySettings = preferencesRepository.preferences.first().relaySettings
			val failure = repository.initialize(environment.defaultCoreDataDir, relaySettings).exceptionOrNull()
			failure?.let(messages::error)
			val recovery = failure?.startupRecovery()
				?: StartupRecovery.StrictRelayUnreachable.takeIf { failure != null && relaySettings.mode == RelayMode.StrictCustom }
			_state.update {
				it.copy(startupSettled = true, startupError = failure?.toUiText(), startupRecovery = recovery)
			}
		}
	}

	fun selectDestination(destination: AppDestination) {
		_state.update { it.copy(destination = destination) }
	}
}
