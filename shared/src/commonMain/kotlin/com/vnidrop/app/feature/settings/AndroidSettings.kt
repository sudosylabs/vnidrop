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
import androidx.compose.material3.SwitchDefaults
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
private fun OverviewRow(icon: AppIcon, title: String, value: String?, onClick: () -> Unit) {
	AndroidListRow(title, subtitle = value, onClick = onClick, leading = { AndroidAvatar(icon) })
}

@Composable
internal fun SwitchRow(
	icon: AppIcon?,
	title: String,
	description: String?,
	checked: Boolean,
	onCheckedChange: (Boolean) -> Unit,
	enabled: Boolean = true,
	modifier: Modifier = Modifier,
) {
	Row(
		modifier.fillMaxWidth().heightIn(min = 72.dp)
			.toggleable(value = checked, enabled = enabled, role = Role.Switch, onValueChange = onCheckedChange)
			.padding(horizontal = 16.dp, vertical = 8.dp),
		verticalAlignment = Alignment.CenterVertically,
		horizontalArrangement = Arrangement.spacedBy(16.dp),
	) {
		icon?.let { AndroidAvatar(it) }
		Column(Modifier.weight(1f)) {
			Text(title, style = MaterialTheme.typography.bodyLarge)
			description?.let { Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium) }
		}
		Switch(
			checked = checked,
			onCheckedChange = null,
			enabled = enabled,
			thumbContent = if (checked) {
				{ PlatformIcon(AppIcon.Check, contentDescription = null, modifier = Modifier.size(SwitchDefaults.IconSize)) }
			} else null,
		)
	}
}

@Composable
private fun notificationStatus(state: SettingsState): String? = when {
	state.notificationPermission == NotificationPermission.Unsupported -> null
	state.shouldOfferNotificationEnable -> stringResource(Res.string.windows_off)
	else -> stringResource(Res.string.notifications_allowed)
}

