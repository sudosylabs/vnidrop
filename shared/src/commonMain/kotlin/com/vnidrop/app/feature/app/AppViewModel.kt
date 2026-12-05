package com.vnidrop.app.feature.app

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.vnidrop.app.AppDependencies
import com.vnidrop.app.AppGraph
import com.vnidrop.app.PlatformEnvironment
import com.vnidrop.app.core.CoreGateway
import com.vnidrop.app.logging.AppLogger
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

data class AppState(
	val destination: AppDestination = AppDestination.Transfers,
	val themeMode: ThemeMode = ThemeMode.System,
	val useDynamicColors: Boolean = false,
	/** True after the first core initialize attempt finishes (success or failure). */
	val startupSettled: Boolean = false,
	/** Why the last core initialize attempt failed, until the user retries or moves on. */
	val startupError: UiText? = null,
)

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
		_state.update { it.copy(startupSettled = false, startupError = null) }
		startCore()
	}

	fun dismissStartupError() {
		_state.update { it.copy(startupError = null) }
	}

	private fun startCore() {
		viewModelScope.launch {
			val relaySettings = preferencesRepository.preferences.first().relaySettings
			val failure = repository.initialize(environment.defaultCoreDataDir, relaySettings).exceptionOrNull()
			failure?.let(messages::error)
			_state.update { it.copy(startupSettled = true, startupError = failure?.toUiText()) }
		}
	}

	fun selectDestination(destination: AppDestination) {
		_state.update { it.copy(destination = destination) }
	}
}
