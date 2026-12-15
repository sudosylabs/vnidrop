package com.vnidrop.app.feature.settings

import com.vnidrop.app.ui.components.androidFilledButtonColors
import com.vnidrop.app.ui.components.AndroidListRow
import com.vnidrop.app.ui.components.AndroidAvatar
import androidx.compose.ui.platform.testTag
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.vnidrop.app.core.RelayMode
import com.vnidrop.app.core.usesCustomRelayUrls
import com.vnidrop.app.notifications.NotificationPermission
import com.vnidrop.app.ui.components.SegmentGap
import com.vnidrop.app.ui.components.SegmentHeader
import com.vnidrop.app.ui.components.segmentContainerColor
import com.vnidrop.app.ui.components.segmentShape
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.theme.supportsDynamicColors
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.device_name_title
import vnidrop.shared.generated.resources.settings_theme_title
import vnidrop.shared.generated.resources.settings_group_connection
import vnidrop.shared.generated.resources.settings_group_this_device
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.about_bug_report
import vnidrop.shared.generated.resources.about_title
import vnidrop.shared.generated.resources.about_version_license
import vnidrop.shared.generated.resources.android_notifications_permission_hint
import vnidrop.shared.generated.resources.appearance_dynamic_colors
import vnidrop.shared.generated.resources.nav_saved_devices
import vnidrop.shared.generated.resources.settings_group_appearance_alerts
import vnidrop.shared.generated.resources.bug_report_contact_hint
import vnidrop.shared.generated.resources.bug_report_contact_label
import vnidrop.shared.generated.resources.bug_report_description
import vnidrop.shared.generated.resources.bug_report_expected_hint
import vnidrop.shared.generated.resources.bug_report_expected_label
import vnidrop.shared.generated.resources.bug_report_include_logs
import vnidrop.shared.generated.resources.bug_report_include_logs_description
import vnidrop.shared.generated.resources.bug_report_missing_expected
import vnidrop.shared.generated.resources.bug_report_missing_what
import vnidrop.shared.generated.resources.bug_report_steps_hint
import vnidrop.shared.generated.resources.bug_report_steps_label
import vnidrop.shared.generated.resources.bug_report_submit
import vnidrop.shared.generated.resources.bug_report_submitting
import vnidrop.shared.generated.resources.bug_report_what_hint
import vnidrop.shared.generated.resources.bug_report_what_label
import vnidrop.shared.generated.resources.button_clear
import vnidrop.shared.generated.resources.button_copy
import vnidrop.shared.generated.resources.device_id_label
import vnidrop.shared.generated.resources.field_save_to
import vnidrop.shared.generated.resources.android_system_colors_description
import vnidrop.shared.generated.resources.value_unavailable
import vnidrop.shared.generated.resources.button_delete
import vnidrop.shared.generated.resources.button_open_settings
import vnidrop.shared.generated.resources.format_separated_pair
import vnidrop.shared.generated.resources.linux_about
import vnidrop.shared.generated.resources.network_this_device_id
import vnidrop.shared.generated.resources.notifications_allowed
import vnidrop.shared.generated.resources.notifications_description
import vnidrop.shared.generated.resources.notifications_local_title
import vnidrop.shared.generated.resources.notifications_permission_denied
import vnidrop.shared.generated.resources.notifications_title
import vnidrop.shared.generated.resources.notifications_topic_deliveries
import vnidrop.shared.generated.resources.notifications_topic_offers
import vnidrop.shared.generated.resources.notifications_topic_requests
import vnidrop.shared.generated.resources.notifications_topics_title
import vnidrop.shared.generated.resources.notifications_unsupported
import vnidrop.shared.generated.resources.relay_add_url
import vnidrop.shared.generated.resources.relay_apply
import vnidrop.shared.generated.resources.relay_apply_restart_description
import vnidrop.shared.generated.resources.relay_applying
import vnidrop.shared.generated.resources.relay_custom_urls_help
import vnidrop.shared.generated.resources.relay_custom_urls_label
import vnidrop.shared.generated.resources.relay_mode_automatic
import vnidrop.shared.generated.resources.relay_mode_automatic_description
import vnidrop.shared.generated.resources.relay_mode_custom
import vnidrop.shared.generated.resources.relay_mode_custom_description
import vnidrop.shared.generated.resources.relay_mode_custom_direct_fallback
import vnidrop.shared.generated.resources.relay_mode_custom_direct_fallback_description
import vnidrop.shared.generated.resources.relay_mode_local_only
import vnidrop.shared.generated.resources.relay_mode_local_only_description
import vnidrop.shared.generated.resources.relay_policy_title
import vnidrop.shared.generated.resources.relay_privacy_description
import vnidrop.shared.generated.resources.relay_remove_url
import vnidrop.shared.generated.resources.relay_strict_warning
import vnidrop.shared.generated.resources.settings_display_name_description
import vnidrop.shared.generated.resources.settings_network_title
import vnidrop.shared.generated.resources.storage_calculating
import vnidrop.shared.generated.resources.storage_clear_transfer_cache
import vnidrop.shared.generated.resources.storage_clear_transfer_cache_description
import vnidrop.shared.generated.resources.storage_delete_transfers
import vnidrop.shared.generated.resources.storage_delete_transfers_caption
import vnidrop.shared.generated.resources.storage_footer
import vnidrop.shared.generated.resources.storage_free_up_action
import vnidrop.shared.generated.resources.storage_free_up_space
import vnidrop.shared.generated.resources.storage_free_up_space_caption
import vnidrop.shared.generated.resources.storage_received_files
import vnidrop.shared.generated.resources.storage_refresh
import vnidrop.shared.generated.resources.storage_temporary
import vnidrop.shared.generated.resources.storage_title
import vnidrop.shared.generated.resources.storage_total_on_device
import vnidrop.shared.generated.resources.storage_transfer_data
import vnidrop.shared.generated.resources.storage_unavailable
import vnidrop.shared.generated.resources.storage_usage_accessibility
import vnidrop.shared.generated.resources.storage_usage_header
import vnidrop.shared.generated.resources.windows_off

private val CardShape = RoundedCornerShape(20.dp)

/** The Devices row on Android, which opens the saved devices outside Settings. */
class SettingsDevicesRow(val summary: String?, val onClick: () -> Unit)

@Composable
internal fun AndroidSettingsOverview(
	state: SettingsState,
	onSectionSelected: (SettingsSection) -> Unit,
	onDynamicColorsChanged: (Boolean) -> Unit,
	devicesRow: SettingsDevicesRow? = null,
) {
	val thisDevice = listOf<@Composable () -> Unit>(
		{
			OverviewRow(
				AppIcon.Edit,
				stringResource(Res.string.device_name_title),
				state.username.ifBlank { stringResource(Res.string.settings_display_name_description) },
			) { onSectionSelected(SettingsSection.Preferences) }
		},
		{
			val clipboard = LocalClipboardManager.current
			val endpointId = state.endpointId?.takeIf(String::isNotBlank)
			AndroidListRow(
				stringResource(Res.string.device_id_label),
				subtitle = if (endpointId == null) stringResource(Res.string.value_unavailable) else null,
				leading = { AndroidAvatar(AppIcon.Lock) },
				trailing = {
					if (endpointId != null) IconButton(onClick = { clipboard.setText(AnnotatedString(endpointId)) }) {
						PlatformIcon(AppIcon.Copy, stringResource(Res.string.button_copy), tint = MaterialTheme.colorScheme.onSurfaceVariant)
					}
				},
				subtitleContent = endpointId?.let { id ->
					{
						Text(
							id,
							style = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace),
							color = MaterialTheme.colorScheme.onSurfaceVariant,
							modifier = Modifier.testTag("settings-device-id"),
						)
					}
				},
			)
		},
		{
			OverviewRow(
				AppIcon.Folder,
				stringResource(Res.string.field_save_to),
				state.receiveFolder?.let { folder -> folder.displayName.ifBlank { folder.value } },
			) { onSectionSelected(SettingsSection.Preferences) }
		},
	)
	val appearance = buildList<@Composable () -> Unit> {
		add {
			OverviewRow(AppIcon.Sun, stringResource(Res.string.settings_theme_title), themeModeLabel(state.themeMode)) {
				onSectionSelected(SettingsSection.Appearance)
			}
		}
		if (supportsDynamicColors()) {
			add {
				SwitchRow(
					icon = AppIcon.Image,
					title = stringResource(Res.string.appearance_dynamic_colors),
					description = stringResource(Res.string.android_system_colors_description),
					checked = state.useDynamicColors,
					onCheckedChange = onDynamicColorsChanged,
				)
			}
		}
		add {
			OverviewRow(AppIcon.Bell, stringResource(Res.string.notifications_title), notificationStatus(state)) {
				onSectionSelected(SettingsSection.Notifications)
			}
		}
	}
	val connection = buildList<@Composable () -> Unit> {
		if (devicesRow != null) add {
			OverviewRow(AppIcon.People, stringResource(Res.string.nav_saved_devices), devicesRow.summary, devicesRow.onClick)
		}
		add {
			OverviewRow(AppIcon.Wifi, stringResource(Res.string.settings_network_title), relayModeLabel(state.savedRelaySettings.mode)) {
				onSectionSelected(SettingsSection.Network)
			}
		}
		add {
			OverviewRow(
				AppIcon.Save,
				stringResource(Res.string.storage_title),
				// Usage is only measured on the Storage page; the row repeats the last result.
				state.storage?.let { stringResource(Res.string.storage_total_on_device, formatBytes(it.deviceImpactBytes)) },
			) { onSectionSelected(SettingsSection.Storage) }
		}
	}
	val about = listOf<@Composable () -> Unit>(
		{
			OverviewRow(
				AppIcon.Info,
				stringResource(Res.string.linux_about),
				state.appVersion.takeIf(String::isNotBlank)?.let { stringResource(Res.string.about_version_license, it, LicenseName) },
			) { onSectionSelected(SettingsSection.About) }
		},
		{
			OverviewRow(AppIcon.Warning, stringResource(Res.string.about_bug_report), null) {
				onSectionSelected(SettingsSection.BugReport)
			}
		},
	)
	Column(Modifier.fillMaxWidth().padding(bottom = 16.dp)) {
		SegmentHeader(stringResource(Res.string.settings_group_this_device))
		SegmentedRows(thisDevice)
		SegmentHeader(stringResource(Res.string.settings_group_appearance_alerts))
		SegmentedRows(appearance)
		SegmentHeader(stringResource(Res.string.settings_group_connection))
		SegmentedRows(connection)
		SegmentHeader(stringResource(Res.string.about_title))
		SegmentedRows(about)
	}
}

@Composable
private fun SegmentedRows(rows: List<@Composable () -> Unit>) {
	Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(SegmentGap)) {
		rows.forEachIndexed { index, row ->
			Surface(Modifier.fillMaxWidth(), shape = segmentShape(index, rows.size), color = segmentContainerColor) { row() }
		}
	}
}

@Composable
internal fun AndroidNotificationSettings(
	state: SettingsState,
	onEnabledChanged: (Boolean) -> Unit,
	onOpenSettings: () -> Unit,
) {
	val scheme = MaterialTheme.colorScheme
	Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
		Text(stringResource(Res.string.notifications_description), color = scheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
		SettingsCard {
			SwitchRow(
				icon = AppIcon.Bell,
				title = stringResource(Res.string.notifications_local_title),
				description = null,
				checked = state.notificationsEnabled,
				enabled = state.notificationPermission != NotificationPermission.Unsupported,
				onCheckedChange = onEnabledChanged,
			)
		}
		when (state.notificationPermission) {
			NotificationPermission.Denied -> SettingsCard(color = scheme.errorContainer) {
				Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
					Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
						PlatformIcon(AppIcon.Bell, contentDescription = null, tint = scheme.onErrorContainer)
						Text(stringResource(Res.string.notifications_permission_denied), color = scheme.onErrorContainer, modifier = Modifier.weight(1f))
					}
					Button(colors = androidFilledButtonColors(), onClick = onOpenSettings, modifier = Modifier.align(Alignment.End)) { Text(stringResource(Res.string.button_open_settings)) }
				}
			}
			NotificationPermission.Unsupported -> Text(
				stringResource(Res.string.notifications_unsupported),
				color = scheme.onSurfaceVariant,
				style = MaterialTheme.typography.bodySmall,
			)
			NotificationPermission.NotDetermined, NotificationPermission.Granted -> Unit
		}
		Text(stringResource(Res.string.notifications_topics_title), style = MaterialTheme.typography.labelLarge)
		Column {
			NotificationTopic(AppIcon.ShieldCheck, Res.string.notifications_topic_requests)
			NotificationTopic(AppIcon.Download, Res.string.notifications_topic_offers)
			NotificationTopic(AppIcon.Check, Res.string.notifications_topic_deliveries)
		}
		Text(stringResource(Res.string.android_notifications_permission_hint), color = scheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
	}
}

@Composable
internal fun AndroidNetworkSettings(
	state: SettingsState,
	onModeChanged: (RelayMode) -> Unit,
	onUrlChanged: (Int, String) -> Unit,
	onAddUrl: () -> Unit,
	onRemoveUrl: (Int) -> Unit,
	onApply: () -> Unit,
) {
	val scheme = MaterialTheme.colorScheme
	val editable = !state.isApplyingRelaySettings
	val policy = stringResource(Res.string.relay_policy_title)
	Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
		SettingsCard(Modifier.semantics { contentDescription = policy }) {
			Column(Modifier.selectableGroup().padding(vertical = 4.dp)) {
				RelayModeOption(RelayMode.Automatic, Res.string.relay_mode_automatic, Res.string.relay_mode_automatic_description, state.relayMode, editable, onModeChanged)
				RelayModeOption(RelayMode.StrictCustom, Res.string.relay_mode_custom, Res.string.relay_mode_custom_description, state.relayMode, editable, onModeChanged)
				RelayModeOption(
					RelayMode.CustomWithDirectFallback,
					Res.string.relay_mode_custom_direct_fallback,
					Res.string.relay_mode_custom_direct_fallback_description,
					state.relayMode,
					editable,
					onModeChanged,
				)
				RelayModeOption(RelayMode.LocalOnly, Res.string.relay_mode_local_only, Res.string.relay_mode_local_only_description, state.relayMode, editable, onModeChanged)
			}
		}
		if (state.relayMode.usesCustomRelayUrls) {
			Text(stringResource(Res.string.relay_custom_urls_label), style = MaterialTheme.typography.labelLarge, modifier = Modifier.padding(top = 4.dp))
			state.relayUrls.forEachIndexed { index, url ->
				val error = relayUrlErrorText(state.relayInputError, index)
				OutlinedTextField(
					value = url,
					onValueChange = { onUrlChanged(index, it) },
					modifier = Modifier.fillMaxWidth(),
					enabled = editable,
					singleLine = true,
					isError = error != null,
					textStyle = MaterialTheme.typography.bodyMedium.copy(fontFamily = FontFamily.Monospace),
					placeholder = { Text(RelayUrlPlaceholder, fontFamily = FontFamily.Monospace) },
					supportingText = error?.let { { Text(it) } },
					trailingIcon = {
						IconButton(onClick = { onRemoveUrl(index) }, enabled = editable) {
							PlatformIcon(AppIcon.Delete, contentDescription = stringResource(Res.string.relay_remove_url))
						}
					},
				)
			}
			TextButton(onClick = onAddUrl, enabled = state.relayUrls.size < MaximumRelayUrls && editable) {
				PlatformIcon(AppIcon.Add, contentDescription = null, modifier = Modifier.size(18.dp))
				Spacer(Modifier.width(8.dp))
				Text(stringResource(Res.string.relay_add_url))
			}
			NoteText(stringResource(Res.string.relay_custom_urls_help))
			if (state.relayMode == RelayMode.StrictCustom) NoteText(stringResource(Res.string.relay_strict_warning))
		}
		relayGlobalErrorText(state)?.let { error ->
			Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
				PlatformIcon(AppIcon.Info, contentDescription = null, tint = scheme.error, modifier = Modifier.size(16.dp))
				Text(error, color = scheme.error, style = MaterialTheme.typography.bodySmall)
			}
		}
		NoteText(stringResource(Res.string.relay_privacy_description))
		state.endpointId?.takeIf(String::isNotBlank)?.let { endpointId ->
			val clipboard = LocalClipboardManager.current
			Row(verticalAlignment = Alignment.CenterVertically) {
				Text(
					stringResource(Res.string.network_this_device_id) + " ",
					color = scheme.onSurfaceVariant,
					style = MaterialTheme.typography.bodySmall,
				)
				Text(shortDeviceId(endpointId), fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(1f))
				TextButton(onClick = { clipboard.setText(AnnotatedString(endpointId)) }) { Text(stringResource(Res.string.button_copy)) }
			}
		}
		if (state.showsRelayApply) {
			NoteText(stringResource(Res.string.relay_apply_restart_description), Modifier.padding(top = 8.dp))
			Button(
				colors = androidFilledButtonColors(),
				onClick = onApply,
				modifier = Modifier.fillMaxWidth().height(56.dp),
				enabled = state.hasRelaySettingsChanges && editable && !state.hasActiveNetworkWork,
			) {
				Text(stringResource(if (state.isApplyingRelaySettings) Res.string.relay_applying else Res.string.relay_apply), fontSize = 16.sp)
			}
		}
	}
}

@Composable
internal fun AndroidStorageSettings(
	state: SettingsState,
	onFreeUpSpace: () -> Unit,
	onRequestClearTransferCache: () -> Unit,
	onRequestDeleteAllTransfers: () -> Unit,
	onRefreshStorage: () -> Unit,
) {
	val scheme = MaterialTheme.colorScheme
	val busy = state.isCleaningStorage || state.isDeletingTransfers || state.isClearingTransferCache
	Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
		SettingsCard {
			Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
				Row(verticalAlignment = Alignment.CenterVertically) {
					Text(stringResource(Res.string.storage_usage_header), color = scheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(1f))
					if (state.isCalculatingStorage) {
						CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
					} else {
						IconButton(onClick = onRefreshStorage, enabled = !busy, modifier = Modifier.size(32.dp)) {
							PlatformIcon(AppIcon.Sync, stringResource(Res.string.storage_refresh), modifier = Modifier.size(20.dp))
						}
					}
				}
				val storage = state.storage
				when {
					storage != null -> StorageUsage(storage)
					state.storageLoadFailed && !state.isCalculatingStorage -> Text(stringResource(Res.string.storage_unavailable), color = scheme.onSurfaceVariant)
					else -> Text(stringResource(Res.string.storage_calculating), color = scheme.onSurfaceVariant)
				}
			}
		}
		SettingsCard {
			Column(Modifier.padding(vertical = 4.dp)) {
				StorageAction(
					title = stringResource(Res.string.storage_free_up_space),
					caption = stringResource(Res.string.storage_free_up_space_caption),
				) {
					FilledTonalButton(
						onClick = onFreeUpSpace,
						enabled = !busy && !state.isCalculatingStorage && !state.hasActiveNetworkWork,
					) { ActionLabel(Res.string.storage_free_up_action, state.isCleaningStorage) }
				}
				StorageAction(
					title = stringResource(Res.string.storage_clear_transfer_cache),
					caption = stringResource(Res.string.storage_clear_transfer_cache_description),
				) {
					FilledTonalButton(
						onClick = onRequestClearTransferCache,
						enabled = !state.isDeletingTransfers && !state.isClearingTransferCache && !state.isCalculatingStorage && !state.hasActiveNetworkWork,
					) { ActionLabel(Res.string.button_clear, state.isClearingTransferCache) }
				}
				StorageAction(
					title = stringResource(Res.string.storage_delete_transfers),
					caption = stringResource(Res.string.storage_delete_transfers_caption),
					titleColor = scheme.error,
				) {
					OutlinedButton(
						onClick = onRequestDeleteAllTransfers,
						enabled = !state.isDeletingTransfers && !state.isClearingTransferCache && !state.isCalculatingStorage,
						colors = ButtonDefaults.outlinedButtonColors(contentColor = scheme.error),
						border = BorderStroke(1.dp, scheme.error),
					) { ActionLabel(Res.string.button_delete, state.isDeletingTransfers) }
				}
			}
		}
		NoteText(stringResource(Res.string.storage_footer))
	}
}

@Composable
internal fun AndroidBugReportSettings(
	state: SettingsState,
	onWhatChanged: (String) -> Unit,
	onExpectedChanged: (String) -> Unit,
	onStepsChanged: (String) -> Unit,
	onContactChanged: (String) -> Unit,
	onIncludeLogsChanged: (Boolean) -> Unit,
	onSubmit: () -> Unit,
) {
	val editable = !state.isSubmittingBugReport
	Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
		NoteText(stringResource(Res.string.bug_report_description))
		BugField(
			state.bugWhatHappened, onWhatChanged, Res.string.bug_report_what_label, Res.string.bug_report_what_hint, editable, minLines = 3,
			error = Res.string.bug_report_missing_what.takeIf { state.bugValidationShown && state.bugWhatHappened.isBlank() },
		)
		BugField(
			state.bugExpected, onExpectedChanged, Res.string.bug_report_expected_label, Res.string.bug_report_expected_hint, editable, minLines = 2,
			error = Res.string.bug_report_missing_expected.takeIf { state.bugValidationShown && state.bugExpected.isBlank() },
		)
		BugField(state.bugSteps, onStepsChanged, Res.string.bug_report_steps_label, Res.string.bug_report_steps_hint, editable, minLines = 2)
		BugField(
			state.bugContact, onContactChanged, Res.string.bug_report_contact_label, Res.string.bug_report_contact_hint, editable,
			keyboardType = KeyboardType.Email,
		)
		val logsDescription = stringResource(Res.string.bug_report_include_logs_description)
		SwitchRow(
			icon = null,
			title = stringResource(Res.string.bug_report_include_logs),
			description = if (state.bugIncludeLogs && state.bugLogPreviewBytes > 0) {
				stringResource(Res.string.format_separated_pair, logsDescription, formatBytes(state.bugLogPreviewBytes.toULong()))
			} else {
				logsDescription
			},
			checked = state.bugIncludeLogs,
			enabled = editable,
			onCheckedChange = onIncludeLogsChanged,
			horizontalPadding = 0.dp,
		)
		Button(colors = androidFilledButtonColors(), onClick = onSubmit, enabled = editable, modifier = Modifier.fillMaxWidth().padding(top = 8.dp).height(56.dp)) {
			Text(stringResource(if (state.isSubmittingBugReport) Res.string.bug_report_submitting else Res.string.bug_report_submit), fontSize = 16.sp)
		}
	}
}

@Composable
private fun SettingsCard(
	modifier: Modifier = Modifier,
	color: Color = segmentContainerColor,
	shape: Shape = CardShape,
	content: @Composable ColumnScope.() -> Unit,
) {
	Surface(modifier.fillMaxWidth(), shape = shape, color = color) {
		Column(content = content)
	}
}

@Composable
private fun OverviewRow(icon: AppIcon, title: String, value: String?, onClick: () -> Unit) {
	AndroidListRow(title, subtitle = value, onClick = onClick, leading = { AndroidAvatar(icon) })
}

@Composable
private fun SwitchRow(
	icon: AppIcon?,
	title: String,
	description: String?,
	checked: Boolean,
	onCheckedChange: (Boolean) -> Unit,
	enabled: Boolean = true,
	horizontalPadding: Dp = 16.dp,
) {
	Row(
		Modifier.fillMaxWidth().heightIn(min = 72.dp)
			.toggleable(value = checked, enabled = enabled, role = Role.Switch, onValueChange = onCheckedChange)
			.padding(horizontal = horizontalPadding, vertical = 8.dp),
		verticalAlignment = Alignment.CenterVertically,
		horizontalArrangement = Arrangement.spacedBy(16.dp),
	) {
		icon?.let { AndroidAvatar(it) }
		Column(Modifier.weight(1f)) {
			Text(title, style = if (icon == null) MaterialTheme.typography.labelLarge else MaterialTheme.typography.bodyLarge)
			description?.let { Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium) }
		}
		Switch(checked = checked, onCheckedChange = null, enabled = enabled)
	}
}

@Composable
private fun NotificationTopic(icon: AppIcon, text: StringResource) {
	Row(Modifier.heightIn(min = 40.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
		PlatformIcon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(20.dp))
		Text(stringResource(text), style = MaterialTheme.typography.bodyMedium)
	}
}

@Composable
private fun RelayModeOption(
	mode: RelayMode,
	title: StringResource,
	description: StringResource,
	selected: RelayMode,
	enabled: Boolean,
	onSelected: (RelayMode) -> Unit,
) {
	Row(
		Modifier.fillMaxWidth()
			.selectable(selected = mode == selected, enabled = enabled, role = Role.RadioButton, onClick = { onSelected(mode) })
			.padding(horizontal = 4.dp, vertical = 4.dp),
		verticalAlignment = Alignment.Top,
	) {
		RadioButton(selected = mode == selected, onClick = null, enabled = enabled, modifier = Modifier.padding(12.dp).size(20.dp))
		Column(Modifier.weight(1f).padding(top = 10.dp, bottom = 8.dp, end = 12.dp)) {
			Text(stringResource(title), style = MaterialTheme.typography.labelLarge)
			Text(stringResource(description), color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
		}
	}
}

@Composable
private fun StorageUsage(storage: StorageBreakdown) {
	val scheme = MaterialTheme.colorScheme
	// The history database counts as transfer data, as the storage footer explains.
	val transferData = storage.transferCacheBytes + storage.appDataBytes
	val segments = listOf(
		Triple(Res.string.storage_received_files, storage.receivedBytes, scheme.primary),
		Triple(Res.string.storage_transfer_data, transferData, scheme.tertiary),
		Triple(Res.string.storage_temporary, storage.temporaryBytes, scheme.outline),
	)
	Text(formatBytes(storage.deviceImpactBytes), style = MaterialTheme.typography.headlineLarge)
	val description = stringResource(
		Res.string.storage_usage_accessibility,
		formatBytes(storage.receivedBytes),
		formatBytes(transferData),
		formatBytes(storage.temporaryBytes),
	)
	val visible = segments.filter { it.second > 0u }
	Row(Modifier.fillMaxWidth().height(12.dp).semantics { contentDescription = description }, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
		if (visible.isEmpty()) {
			Box(Modifier.weight(1f).height(12.dp).background(scheme.surfaceContainerHighest, RoundedCornerShape(6.dp)))
		}
		visible.forEachIndexed { index, (_, bytes, color) ->
			val start = if (index == 0) 6.dp else 2.dp
			val end = if (index == visible.lastIndex) 6.dp else 2.dp
			Box(
				Modifier.weight(bytes.toFloat().coerceAtLeast(1f)).height(12.dp)
					.background(color, RoundedCornerShape(topStart = start, bottomStart = start, topEnd = end, bottomEnd = end)),
			)
		}
	}
	segments.forEach { (label, bytes, color) ->
		Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
			Box(Modifier.size(10.dp).background(color, RoundedCornerShape(3.dp)))
			Text(stringResource(label), modifier = Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
			Text(formatBytes(bytes), color = scheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
		}
	}
}

@Composable
private fun StorageAction(
	title: String,
	caption: String,
	titleColor: Color = Color.Unspecified,
	action: @Composable () -> Unit,
) {
	Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
		Column(Modifier.weight(1f)) {
			Text(title, color = titleColor, style = MaterialTheme.typography.bodyLarge)
			Text(caption, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
		}
		action()
	}
}

@Composable
private fun ActionLabel(text: StringResource, working: Boolean) {
	if (working) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) else Text(stringResource(text))
}

@Composable
private fun BugField(
	value: String,
	onValueChange: (String) -> Unit,
	label: StringResource,
	hint: StringResource,
	enabled: Boolean,
	minLines: Int = 1,
	error: StringResource? = null,
	keyboardType: KeyboardType = KeyboardType.Text,
) {
	OutlinedTextField(
		value = value,
		onValueChange = onValueChange,
		modifier = Modifier.fillMaxWidth(),
		enabled = enabled,
		minLines = minLines,
		label = { Text(stringResource(label)) },
		placeholder = { Text(stringResource(hint)) },
		isError = error != null,
		supportingText = error?.let { { Text(stringResource(it)) } },
		keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
	)
}

@Composable
private fun NoteText(text: String, modifier: Modifier = Modifier) {
	Text(text, modifier = modifier, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
}

@Composable
private fun notificationStatus(state: SettingsState): String? = when {
	state.notificationPermission == NotificationPermission.Unsupported -> null
	state.shouldOfferNotificationEnable -> stringResource(Res.string.windows_off)
	else -> stringResource(Res.string.notifications_allowed)
}

private fun shortDeviceId(endpointId: String): String =
	if (endpointId.length <= 16) endpointId else endpointId.take(8) + "…" + endpointId.takeLast(7)
