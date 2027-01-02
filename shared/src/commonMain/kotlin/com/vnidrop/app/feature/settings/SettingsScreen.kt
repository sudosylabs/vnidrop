package com.vnidrop.app.feature.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.preferences.NotificationTopic
import com.vnidrop.app.core.RelayMode
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.theme.ThemeMode
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.*

@Composable
internal fun SettingsSection.title(): String = stringResource(when (this) {
	SettingsSection.Overview -> Res.string.settings_title
	// On Android these pages open from rows named after the group and the setting, so the title repeats them.
	SettingsSection.Preferences ->
		if (LocalUiPlatform.current == UiPlatform.Android) Res.string.settings_group_this_device else Res.string.preferences_title
	SettingsSection.Appearance ->
		if (LocalUiPlatform.current == UiPlatform.Android) Res.string.settings_theme_title else Res.string.appearance_title
	SettingsSection.Network -> Res.string.settings_network_title
	SettingsSection.Notifications -> Res.string.notifications_title
	SettingsSection.Storage -> Res.string.storage_title
	SettingsSection.About -> Res.string.about_title
	SettingsSection.BugReport -> Res.string.about_bug_report
})

@Composable
fun SettingsScreen(
	state: SettingsState,
	windowClass: WindowClass,
	modifier: Modifier = Modifier,
	onSectionSelected: (SettingsSection) -> Unit,
	onUsernameChanged: (String) -> Unit,
	onThemeModeChanged: (ThemeMode) -> Unit,
	onChooseFolder: () -> Unit,
	onResetFolder: () -> Unit,
	onNotificationsChanged: (Boolean) -> Unit,
	onOpenNotificationSettings: () -> Unit,
	onNotificationTopicChanged: (NotificationTopic, Boolean) -> Unit = { _, _ -> },
	onBugWhatChanged: (String) -> Unit,
	onBugExpectedChanged: (String) -> Unit,
	onBugStepsChanged: (String) -> Unit,
	onBugContactChanged: (String) -> Unit,
	onBugIncludeLogsChanged: (Boolean) -> Unit,
	onSubmitBugReport: () -> Unit,
	onDeleteAllTransfers: () -> Unit = {},
	onClearTransferCache: () -> Unit = {},
	onFreeUpSpace: () -> Unit = {},
	onRefreshStorage: () -> Unit = {},
	onRelayModeChanged: (RelayMode) -> Unit = {},
	onRelayUrlChanged: (Int, String) -> Unit = { _, _ -> },
	onAddRelayUrl: () -> Unit = {},
	onRemoveRelayUrl: (Int) -> Unit = {},
	onRelayTextChanged: (String) -> Unit = {},
	onApplyRelaySettings: () -> Unit = {},
	onDynamicColorsChanged: (Boolean) -> Unit = {},
	devicesRow: SettingsDevicesRow? = null,
) {
	if (windowClass == WindowClass.Desktop) {
		Row(
			modifier.fillMaxWidth(),
			horizontalArrangement = Arrangement.spacedBy(24.dp),
		) {
			Column(Modifier.widthIn(min = 280.dp, max = 340.dp)) {
				if (LocalUiPlatform.current == UiPlatform.Android) {
					AndroidSettingsOverview(state, onSectionSelected, onDynamicColorsChanged, devicesRow)
				} else {
					SettingsOverview(
						state,
						onSectionSelected,
					)
				}
			}
			Column(Modifier.weight(1f)) {
				SettingsSectionContent(
					state = state,
					windowClass = windowClass,
					section = state.selectedSection.takeUnless { it == SettingsSection.Overview }
						?: SettingsSection.Preferences,
					onBack = {},
					showBack = false,
					onSectionSelected = onSectionSelected,
					onUsernameChanged = onUsernameChanged,
					onThemeModeChanged = onThemeModeChanged,
					onChooseFolder = onChooseFolder,
					onResetFolder = onResetFolder,
					onNotificationsChanged = onNotificationsChanged,
					onOpenNotificationSettings = onOpenNotificationSettings,
					onNotificationTopicChanged = onNotificationTopicChanged,
					onBugWhatChanged = onBugWhatChanged,
					onBugExpectedChanged = onBugExpectedChanged,
					onBugStepsChanged = onBugStepsChanged,
					onBugContactChanged = onBugContactChanged,
					onBugIncludeLogsChanged = onBugIncludeLogsChanged,
					onSubmitBugReport = onSubmitBugReport,
					onDeleteAllTransfers = onDeleteAllTransfers,
					onClearTransferCache = onClearTransferCache,
					onFreeUpSpace = onFreeUpSpace,
					onRefreshStorage = onRefreshStorage,
					onRelayModeChanged = onRelayModeChanged,
					onRelayUrlChanged = onRelayUrlChanged,
					onAddRelayUrl = onAddRelayUrl,
					onRemoveRelayUrl = onRemoveRelayUrl,
					onRelayTextChanged = onRelayTextChanged,
					onApplyRelaySettings = onApplyRelaySettings,
				onDynamicColorsChanged = onDynamicColorsChanged,
				)
			}
		}
	} else {
		when (state.selectedSection) {
			SettingsSection.Overview -> if (LocalUiPlatform.current == UiPlatform.Android) {
				AndroidSettingsOverview(state, onSectionSelected, onDynamicColorsChanged, devicesRow)
			} else {
				SettingsOverview(
					state,
					onSectionSelected,
				)
			}
			else -> SettingsSectionContent(
				state = state,
				windowClass = windowClass,
				section = state.selectedSection,
				onBack = {
					onSectionSelected(
						if (state.selectedSection == SettingsSection.BugReport) {
							SettingsSection.About
						} else {
							SettingsSection.Overview
						},
					)
				},
				showBack = true,
				onSectionSelected = onSectionSelected,
				onUsernameChanged = onUsernameChanged,
				onThemeModeChanged = onThemeModeChanged,
				onChooseFolder = onChooseFolder,
				onResetFolder = onResetFolder,
				onNotificationsChanged = onNotificationsChanged,
				onOpenNotificationSettings = onOpenNotificationSettings,
				onNotificationTopicChanged = onNotificationTopicChanged,
				onBugWhatChanged = onBugWhatChanged,
				onBugExpectedChanged = onBugExpectedChanged,
				onBugStepsChanged = onBugStepsChanged,
				onBugContactChanged = onBugContactChanged,
				onBugIncludeLogsChanged = onBugIncludeLogsChanged,
				onSubmitBugReport = onSubmitBugReport,
				onDeleteAllTransfers = onDeleteAllTransfers,
				onClearTransferCache = onClearTransferCache,
				onFreeUpSpace = onFreeUpSpace,
				onRefreshStorage = onRefreshStorage,
				onRelayModeChanged = onRelayModeChanged,
				onRelayUrlChanged = onRelayUrlChanged,
				onAddRelayUrl = onAddRelayUrl,
				onRemoveRelayUrl = onRemoveRelayUrl,
				onRelayTextChanged = onRelayTextChanged,
				onApplyRelaySettings = onApplyRelaySettings,
				onDynamicColorsChanged = onDynamicColorsChanged,
			)
		}
	}
}

@Composable
private fun SettingsSectionContent(
	state: SettingsState,
	windowClass: WindowClass,
	section: SettingsSection,
	onBack: () -> Unit,
	showBack: Boolean,
	onSectionSelected: (SettingsSection) -> Unit,
	onUsernameChanged: (String) -> Unit,
	onThemeModeChanged: (ThemeMode) -> Unit,
	onChooseFolder: () -> Unit,
	onResetFolder: () -> Unit,
	onNotificationsChanged: (Boolean) -> Unit,
	onOpenNotificationSettings: () -> Unit,
	onNotificationTopicChanged: (NotificationTopic, Boolean) -> Unit = { _, _ -> },
	onBugWhatChanged: (String) -> Unit,
	onBugExpectedChanged: (String) -> Unit,
	onBugStepsChanged: (String) -> Unit,
	onBugContactChanged: (String) -> Unit,
	onBugIncludeLogsChanged: (Boolean) -> Unit,
	onSubmitBugReport: () -> Unit,
	onDeleteAllTransfers: () -> Unit,
	onClearTransferCache: () -> Unit,
	onFreeUpSpace: () -> Unit,
	onRefreshStorage: () -> Unit,
	onRelayModeChanged: (RelayMode) -> Unit,
	onRelayUrlChanged: (Int, String) -> Unit,
	onAddRelayUrl: () -> Unit,
	onRemoveRelayUrl: (Int) -> Unit,
	onRelayTextChanged: (String) -> Unit,
	onApplyRelaySettings: () -> Unit,
	onDynamicColorsChanged: (Boolean) -> Unit,
) {
	when (section) {
		SettingsSection.Overview -> Unit
		SettingsSection.Preferences -> PreferencesSettings(state, onUsernameChanged, onChooseFolder, onResetFolder, onBack, showBack)
		SettingsSection.Appearance -> AppearanceSettings(state.themeMode, onThemeModeChanged, onBack, showBack)
		SettingsSection.Network -> NetworkSettings(
			state = state,
			onModeChanged = onRelayModeChanged,
			onUrlChanged = onRelayUrlChanged,
			onAddUrl = onAddRelayUrl,
			onRemoveUrl = onRemoveRelayUrl,
			onApply = onApplyRelaySettings,
			onTextChanged = onRelayTextChanged,
			onBack = onBack,
			showBack = showBack,
		)
		SettingsSection.Notifications -> NotificationSettings(state, onNotificationsChanged, onOpenNotificationSettings, onBack, showBack, onNotificationTopicChanged)
		SettingsSection.Storage -> StorageSettings(
			state,
			windowClass,
			onDeleteAllTransfers,
			onClearTransferCache,
			onFreeUpSpace,
			onRefreshStorage,
			onBack,
			showBack,
		)
		SettingsSection.About -> if (LocalUiPlatform.current == UiPlatform.Android) {
			AndroidAboutSettings(state, onReportBug = { onSectionSelected(SettingsSection.BugReport) })
		} else AboutSettings(
			state = state,
			onReportBug = { onSectionSelected(SettingsSection.BugReport) },
			onBack = onBack,
			showBack = showBack,
		)
		SettingsSection.BugReport -> BugReportSettings(
			state = state,
			onWhatChanged = onBugWhatChanged,
			onExpectedChanged = onBugExpectedChanged,
			onStepsChanged = onBugStepsChanged,
			onContactChanged = onBugContactChanged,
			onIncludeLogsChanged = onBugIncludeLogsChanged,
			onSubmit = onSubmitBugReport,
			onBack = onBack,
			showBack = showBack,
		)
	}
}
