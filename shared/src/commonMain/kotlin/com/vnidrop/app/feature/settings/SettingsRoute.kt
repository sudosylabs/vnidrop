package com.vnidrop.app.feature.settings

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.vnidrop.app.core.rememberReceiveFolderPicker
import com.vnidrop.app.ui.state.WindowClass

@Composable
internal fun SettingsRoute(
	viewModel: SettingsViewModel,
	windowClass: WindowClass,
	devicesRow: SettingsDevicesRow? = null,
) {
	val state by viewModel.state.collectAsStateWithLifecycle()
	val folderPicker = rememberReceiveFolderPicker(viewModel::onReceiveFolderPicked, viewModel::onReceiveFolderPickFailed)
	LaunchedEffect(viewModel) {
		viewModel.effectFlow.collect { effect ->
			when (effect) {
				SettingsEffect.OpenReceiveFolderPicker -> folderPicker.pickFolder()
			}
		}
	}
	SettingsScreen(
		state = state,
		windowClass = windowClass,
		onSectionSelected = viewModel::selectSection,
		onUsernameChanged = viewModel::setUsername,
		onThemeModeChanged = viewModel::setThemeMode,
		onDynamicColorsChanged = viewModel::setDynamicColors,
		onRelayModeChanged = viewModel::setRelayMode,
		onRelayUrlChanged = viewModel::setRelayUrl,
		onAddRelayUrl = viewModel::addRelayUrl,
		onRemoveRelayUrl = viewModel::removeRelayUrl,
		onRelayTextChanged = viewModel::setRelayUrlText,
		onApplyRelaySettings = viewModel::applyRelaySettings,
		onChooseFolder = viewModel::chooseReceiveFolder,
		onResetFolder = viewModel::resetReceiveFolder,
		onNotificationsChanged = viewModel::setNotificationsEnabled,
		onOpenNotificationSettings = viewModel::openNotificationSettings,
		onNotificationTopicChanged = viewModel::setNotificationTopic,
		onBugWhatChanged = viewModel::setBugWhatHappened,
		onBugExpectedChanged = viewModel::setBugExpected,
		onBugStepsChanged = viewModel::setBugSteps,
		onBugContactChanged = viewModel::setBugContact,
		onBugIncludeLogsChanged = viewModel::setBugIncludeLogs,
		onSubmitBugReport = viewModel::submitBugReport,
		onDeleteAllTransfers = viewModel::deleteAllTransfers,
		onClearTransferCache = viewModel::clearTransferCache,
		onFreeUpSpace = viewModel::freeUpSpace,
		onRefreshStorage = viewModel::loadStorageUsage,
		devicesRow = devicesRow,
	)
}
