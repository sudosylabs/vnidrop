package com.vnidrop.app.feature.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.vnidrop.app.AppConfig
import com.vnidrop.app.core.RelayMode
import com.vnidrop.app.core.usesCustomRelayUrls
import com.vnidrop.app.notifications.NotificationPermission
import com.vnidrop.app.preferences.NotificationTopic
import com.vnidrop.app.ui.components.AndroidAvatar
import com.vnidrop.app.ui.components.AndroidListRow
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.ui.components.SegmentGap
import com.vnidrop.app.ui.components.androidFilledButtonColors
import com.vnidrop.app.ui.components.segmentContainerColor
import com.vnidrop.app.ui.components.segmentShape
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.theme.LocalVniDropColors
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.painterResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.about_bug_report
import vnidrop.shared.generated.resources.about_license_label
import vnidrop.shared.generated.resources.about_privacy_policy_label
import vnidrop.shared.generated.resources.about_tagline
import vnidrop.shared.generated.resources.about_version_license
import vnidrop.shared.generated.resources.android_free_up_space_body
import vnidrop.shared.generated.resources.android_logs_removed
import vnidrop.shared.generated.resources.android_received_files_kept
import vnidrop.shared.generated.resources.android_topic_finished
import vnidrop.shared.generated.resources.android_topic_requests
import vnidrop.shared.generated.resources.android_your_relay_servers
import vnidrop.shared.generated.resources.app_brand_name
import vnidrop.shared.generated.resources.brand_mark
import vnidrop.shared.generated.resources.bug_report_contact_label
import vnidrop.shared.generated.resources.bug_report_expected_label
import vnidrop.shared.generated.resources.bug_report_include_logs
import vnidrop.shared.generated.resources.bug_report_missing_expected
import vnidrop.shared.generated.resources.bug_report_missing_what
import vnidrop.shared.generated.resources.bug_report_steps_label
import vnidrop.shared.generated.resources.bug_report_submit
import vnidrop.shared.generated.resources.bug_report_submitting
import vnidrop.shared.generated.resources.bug_report_what_label
import vnidrop.shared.generated.resources.button_open_settings
import vnidrop.shared.generated.resources.format_separated_pair
import vnidrop.shared.generated.resources.ios_topic_requests_detail
import vnidrop.shared.generated.resources.linux_clear_cache_body
import vnidrop.shared.generated.resources.linux_mode_automatic_body
import vnidrop.shared.generated.resources.linux_mode_first_body
import vnidrop.shared.generated.resources.linux_mode_local_body
import vnidrop.shared.generated.resources.linux_mode_only_body
import vnidrop.shared.generated.resources.linux_relay_privacy
import vnidrop.shared.generated.resources.mac_contact_hint
import vnidrop.shared.generated.resources.notifications_description
import vnidrop.shared.generated.resources.notifications_local_title
import vnidrop.shared.generated.resources.notifications_permission_denied
import vnidrop.shared.generated.resources.notifications_topic_deliveries
import vnidrop.shared.generated.resources.notifications_topic_offers
import vnidrop.shared.generated.resources.notifications_topics_title
import vnidrop.shared.generated.resources.notifications_unsupported
import vnidrop.shared.generated.resources.relay_apply
import vnidrop.shared.generated.resources.relay_apply_restart_description
import vnidrop.shared.generated.resources.relay_applying
import vnidrop.shared.generated.resources.relay_custom_urls_label
import vnidrop.shared.generated.resources.relay_mode_automatic
import vnidrop.shared.generated.resources.relay_mode_custom
import vnidrop.shared.generated.resources.relay_mode_custom_direct_fallback
import vnidrop.shared.generated.resources.relay_mode_local_only
import vnidrop.shared.generated.resources.relay_strict_warning
import vnidrop.shared.generated.resources.saved_devices_list_title
import vnidrop.shared.generated.resources.storage_calculating
import vnidrop.shared.generated.resources.storage_clear_transfer_cache
import vnidrop.shared.generated.resources.storage_delete_transfers
import vnidrop.shared.generated.resources.storage_free_up_space
import vnidrop.shared.generated.resources.storage_received_files
import vnidrop.shared.generated.resources.storage_temporary
import vnidrop.shared.generated.resources.storage_transfer_data
import vnidrop.shared.generated.resources.storage_unavailable
import vnidrop.shared.generated.resources.storage_usage_accessibility
import vnidrop.shared.generated.resources.storage_usage_header

/**
 * The visible height of a Settings page on Android. Settings scroll in a lazy
 * list, so a page that pins its action to the bottom needs the height handed in.
 */
internal val LocalAndroidSettingsPageHeight = compositionLocalOf { 0.dp }

/** Content that scrolls with the page, and an action held at the bottom when the content is short. */
@Composable
private fun PinnedActionPage(action: @Composable () -> Unit, content: @Composable ColumnScope.() -> Unit) {
	Column(
		Modifier.fillMaxWidth().heightIn(min = LocalAndroidSettingsPageHeight.current),
		verticalArrangement = Arrangement.SpaceBetween,
	) {
		Column(content = content)
		Box(Modifier.padding(top = 24.dp)) { action() }
	}
}

@Composable
private fun SettingsSegments(rows: List<@Composable () -> Unit>, modifier: Modifier = Modifier) {
	Column(modifier, verticalArrangement = Arrangement.spacedBy(SegmentGap)) {
		rows.forEachIndexed { index, row ->
			Surface(Modifier.fillMaxWidth(), shape = segmentShape(index, rows.size), color = segmentContainerColor) { row() }
		}
	}
}

/** A section label inside a Settings page, which Settings already pads by 16dp. */
@Composable
private fun PageHeader(text: String) {
	Text(
		text,
		modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 20.dp, bottom = 8.dp).semantics { heading() },
		style = MaterialTheme.typography.labelLarge,
		color = MaterialTheme.colorScheme.primary,
	)
}

@Composable
internal fun AndroidNotificationSettings(
	state: SettingsState,
	onEnabledChanged: (Boolean) -> Unit,
	onTopicChanged: (NotificationTopic, Boolean) -> Unit,
	onOpenSettings: () -> Unit,
) {
	val scheme = MaterialTheme.colorScheme
	val supported = state.notificationPermission != NotificationPermission.Unsupported
	val topicsEnabled = supported && state.notificationsEnabled
	val topics = state.notificationTopics
	Column {
		NoteText(stringResource(Res.string.notifications_description), Modifier.padding(horizontal = 8.dp))
		SettingsSegments(
			listOf {
				SwitchRow(
					icon = null,
					title = stringResource(Res.string.notifications_local_title),
					description = null,
					checked = state.notificationsEnabled,
					enabled = supported,
					onCheckedChange = onEnabledChanged,
				)
			},
			Modifier.padding(top = 16.dp),
		)
		when (state.notificationPermission) {
			NotificationPermission.Denied -> Surface(Modifier.fillMaxWidth().padding(top = 12.dp), shape = RoundedCornerShape(16.dp), color = scheme.errorContainer) {
				Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
					Text(stringResource(Res.string.notifications_permission_denied), color = scheme.onErrorContainer)
					Button(colors = androidFilledButtonColors(), onClick = onOpenSettings, modifier = Modifier.align(Alignment.End)) {
						Text(stringResource(Res.string.button_open_settings))
					}
				}
			}
			NotificationPermission.Unsupported -> NoteText(stringResource(Res.string.notifications_unsupported), Modifier.padding(start = 8.dp, top = 12.dp))
			NotificationPermission.NotDetermined, NotificationPermission.Granted -> Unit
		}
		PageHeader(stringResource(Res.string.notifications_topics_title))
		SettingsSegments(
			listOf(
				Triple(NotificationTopic.Requests, Res.string.android_topic_requests to Res.string.ios_topic_requests_detail, topics.requests),
				Triple(NotificationTopic.Devices, Res.string.saved_devices_list_title to Res.string.notifications_topic_offers, topics.devices),
				Triple(NotificationTopic.Finished, Res.string.android_topic_finished to Res.string.notifications_topic_deliveries, topics.finished),
			).map { (topic, text, checked) ->
				{
					SwitchRow(
						icon = null,
						title = stringResource(text.first),
						description = stringResource(text.second),
						checked = checked && topicsEnabled,
						enabled = topicsEnabled,
						onCheckedChange = { onTopicChanged(topic, it) },
						modifier = Modifier.testTag("notification-topic-${topic.name}"),
					)
				}
			},
		)
	}
}

@Composable
internal fun AndroidNetworkSettings(
	state: SettingsState,
	onModeChanged: (RelayMode) -> Unit,
	onTextChanged: (String) -> Unit,
	onApply: () -> Unit,
) {
	val scheme = MaterialTheme.colorScheme
	val editable = !state.isApplyingRelaySettings
	val policy = stringResource(Res.string.relay_custom_urls_label)
	PinnedActionPage(
		action = {
			Button(
				colors = androidFilledButtonColors(),
				onClick = onApply,
				modifier = Modifier.fillMaxWidth().height(56.dp),
				enabled = state.hasRelaySettingsChanges && editable && !state.hasActiveNetworkWork,
			) {
				Text(stringResource(if (state.isApplyingRelaySettings) Res.string.relay_applying else Res.string.relay_apply), fontSize = 16.sp)
			}
		},
	) {
		PageHeader(policy)
		Column(Modifier.selectableGroup().semantics { contentDescription = policy }) {
			RelayModeOption(RelayMode.Automatic, Res.string.relay_mode_automatic, Res.string.linux_mode_automatic_body, state.relayMode, editable, onModeChanged)
			RelayModeOption(RelayMode.LocalOnly, Res.string.relay_mode_local_only, Res.string.linux_mode_local_body, state.relayMode, editable, onModeChanged)
			RelayModeOption(RelayMode.CustomWithDirectFallback, Res.string.relay_mode_custom_direct_fallback, Res.string.linux_mode_first_body, state.relayMode, editable, onModeChanged)
			RelayModeOption(RelayMode.StrictCustom, Res.string.relay_mode_custom, Res.string.linux_mode_only_body, state.relayMode, editable, onModeChanged)
		}
		val custom = state.relayMode.usesCustomRelayUrls
		val error = state.relayUrls.indices.firstNotNullOfOrNull { relayUrlErrorText(state.relayInputError, it) }
		TextField(
			value = state.relayUrls.joinToString("\n"),
			onValueChange = onTextChanged,
			modifier = Modifier.fillMaxWidth().padding(top = 12.dp).testTag("relay-urls"),
			enabled = editable && custom,
			label = { Text(stringResource(Res.string.android_your_relay_servers)) },
			placeholder = { Text(RelayUrlPlaceholder, fontFamily = FontFamily.Monospace) },
			textStyle = MaterialTheme.typography.bodyMedium.copy(fontFamily = FontFamily.Monospace),
			isError = error != null,
			supportingText = error?.let { { Text(it) } },
			keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
		)
		NoteText(stringResource(Res.string.linux_relay_privacy), Modifier.padding(start = 8.dp, end = 8.dp, top = 8.dp))
		if (state.relayMode == RelayMode.StrictCustom) NoteText(stringResource(Res.string.relay_strict_warning), Modifier.padding(start = 8.dp, top = 8.dp))
		relayGlobalErrorText(state)?.let { message ->
			Row(Modifier.padding(start = 8.dp, top = 8.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
				PlatformIcon(AppIcon.Info, contentDescription = null, tint = scheme.error, modifier = Modifier.size(16.dp))
				Text(message, color = scheme.error, style = MaterialTheme.typography.bodySmall)
			}
		}
		if (state.showsRelayApply) NoteText(stringResource(Res.string.relay_apply_restart_description), Modifier.padding(start = 8.dp, top = 8.dp))
	}
}

@Composable
internal fun AndroidStorageSettings(
	state: SettingsState,
	onFreeUpSpace: () -> Unit,
	onRequestClearTransferCache: () -> Unit,
	onRequestDeleteAllTransfers: () -> Unit,
) {
	val scheme = MaterialTheme.colorScheme
	val busy = state.isCleaningStorage || state.isDeletingTransfers || state.isClearingTransferCache
	val calculating = state.isCalculatingStorage
	Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
		Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(20.dp), color = segmentContainerColor) {
			Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
				val storage = state.storage
				when {
					storage != null -> StorageUsage(storage)
					state.storageLoadFailed && !calculating -> Text(stringResource(Res.string.storage_unavailable), color = scheme.onSurfaceVariant)
					else -> Text(stringResource(Res.string.storage_calculating), color = scheme.onSurfaceVariant)
				}
			}
		}
		SettingsSegments(
			listOf(
				{
					StorageAction(
						icon = AppIcon.Download,
						title = stringResource(Res.string.storage_free_up_space),
						caption = stringResource(Res.string.android_free_up_space_body),
						working = state.isCleaningStorage,
						enabled = !busy && !calculating && !state.hasActiveNetworkWork,
						onClick = onFreeUpSpace,
					)
				},
				{
					StorageAction(
						icon = AppIcon.Temporary,
						title = stringResource(Res.string.storage_clear_transfer_cache),
						caption = stringResource(Res.string.linux_clear_cache_body),
						working = state.isClearingTransferCache,
						enabled = !state.isDeletingTransfers && !state.isClearingTransferCache && !calculating && !state.hasActiveNetworkWork,
						onClick = onRequestClearTransferCache,
					)
				},
				{
					StorageAction(
						icon = AppIcon.Delete,
						title = stringResource(Res.string.storage_delete_transfers),
						caption = stringResource(Res.string.android_received_files_kept),
						working = state.isDeletingTransfers,
						enabled = !state.isDeletingTransfers && !state.isClearingTransferCache && !calculating,
						onClick = onRequestDeleteAllTransfers,
						danger = true,
					)
				},
			),
		)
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
	PinnedActionPage(
		action = {
			Button(colors = androidFilledButtonColors(), onClick = onSubmit, enabled = editable, modifier = Modifier.fillMaxWidth().height(56.dp)) {
				Text(stringResource(if (state.isSubmittingBugReport) Res.string.bug_report_submitting else Res.string.bug_report_submit), fontSize = 16.sp)
			}
		},
	) {
		Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
			BugField(
				state.bugWhatHappened, onWhatChanged, Res.string.bug_report_what_label, null, editable, minLines = 3,
				error = Res.string.bug_report_missing_what.takeIf { state.bugValidationShown && state.bugWhatHappened.isBlank() },
			)
			BugField(
				state.bugExpected, onExpectedChanged, Res.string.bug_report_expected_label, null, editable, minLines = 2,
				error = Res.string.bug_report_missing_expected.takeIf { state.bugValidationShown && state.bugExpected.isBlank() },
			)
			BugField(state.bugSteps, onStepsChanged, Res.string.bug_report_steps_label, null, editable, minLines = 2)
			BugField(state.bugContact, onContactChanged, Res.string.bug_report_contact_label, Res.string.mac_contact_hint, editable, minLines = 2, keyboardType = KeyboardType.Email)
			val logsDescription = stringResource(Res.string.android_logs_removed)
			SettingsSegments(
				listOf {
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
					)
				},
			)
		}
	}
}

@Composable
internal fun AndroidAboutSettings(state: SettingsState, onReportBug: () -> Unit) {
	val uriHandler = LocalUriHandler.current
	Column(horizontalAlignment = Alignment.CenterHorizontally) {
		Icon(
			painter = painterResource(Res.drawable.brand_mark),
			contentDescription = null,
			modifier = Modifier.padding(top = 16.dp).size(72.dp),
			tint = LocalVniDropColors.current.brandMark,
		)
		Text(stringResource(Res.string.app_brand_name), Modifier.padding(top = 16.dp), style = MaterialTheme.typography.headlineSmall)
		Text(
			stringResource(Res.string.about_version_license, state.appVersion, LicenseName),
			Modifier.padding(top = 4.dp),
			color = MaterialTheme.colorScheme.onSurfaceVariant,
			style = MaterialTheme.typography.bodyMedium,
		)
		Text(
			stringResource(Res.string.about_tagline),
			Modifier.padding(top = 12.dp, bottom = 16.dp),
			color = MaterialTheme.colorScheme.onSurfaceVariant,
			style = MaterialTheme.typography.bodyMedium,
			textAlign = TextAlign.Center,
		)
		SettingsSegments(
			listOf(
				{ AndroidListRow(stringResource(Res.string.about_license_label), subtitle = LicenseName) },
				{ AndroidListRow(stringResource(Res.string.about_privacy_policy_label), onClick = { uriHandler.openUri(AppConfig.PRIVACY_POLICY_URL) }) },
				{ AndroidListRow(stringResource(Res.string.about_bug_report), onClick = onReportBug) },
			),
		)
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
			.padding(vertical = 4.dp),
		verticalAlignment = Alignment.Top,
	) {
		RadioButton(selected = mode == selected, onClick = null, enabled = enabled, modifier = Modifier.padding(12.dp).size(20.dp))
		Column(Modifier.weight(1f).padding(top = 8.dp, bottom = 8.dp, end = 8.dp)) {
			Text(stringResource(title), style = MaterialTheme.typography.bodyLarge)
			Text(stringResource(description), color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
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
		Triple(Res.string.storage_transfer_data, transferData, scheme.primary.copy(alpha = 0.45f)),
		Triple(Res.string.storage_temporary, storage.temporaryBytes, scheme.outline),
	)
	Column {
		Text(formatBytes(storage.deviceImpactBytes), style = MaterialTheme.typography.headlineMedium)
		Text(stringResource(Res.string.storage_usage_header), color = scheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
	}
	val description = stringResource(
		Res.string.storage_usage_accessibility,
		formatBytes(storage.receivedBytes),
		formatBytes(transferData),
		formatBytes(storage.temporaryBytes),
	)
	val visible = segments.filter { it.second > 0u }
	Row(Modifier.fillMaxWidth().height(8.dp).semantics { contentDescription = description }, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
		if (visible.isEmpty()) Box(Modifier.weight(1f).height(8.dp).background(scheme.surfaceContainerHighest, RoundedCornerShape(4.dp)))
		visible.forEachIndexed { index, (_, bytes, color) ->
			val start = if (index == 0) 4.dp else 2.dp
			val end = if (index == visible.lastIndex) 4.dp else 2.dp
			Box(
				Modifier.weight(bytes.toFloat().coerceAtLeast(1f)).height(8.dp)
					.background(color, RoundedCornerShape(topStart = start, bottomStart = start, topEnd = end, bottomEnd = end)),
			)
		}
	}
	segments.forEach { (label, bytes, color) ->
		Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
			Box(Modifier.size(8.dp).background(color, RoundedCornerShape(4.dp)))
			Text(stringResource(label), modifier = Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
			Text(formatBytes(bytes), color = scheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
		}
	}
}

@Composable
private fun StorageAction(
	icon: AppIcon,
	title: String,
	caption: String,
	working: Boolean,
	enabled: Boolean,
	onClick: () -> Unit,
	danger: Boolean = false,
) {
	val scheme = MaterialTheme.colorScheme
	AndroidListRow(
		title = title,
		subtitle = caption,
		titleColor = if (danger) scheme.error else scheme.onSurface,
		onClick = onClick,
		enabled = enabled && !working,
		leading = {
			if (working) {
				Box(Modifier.size(40.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp) }
			} else {
				AndroidAvatar(icon, Modifier.then(if (enabled) Modifier else Modifier.alpha(0.38f)), tone = if (danger) PillTone.Destructive else PillTone.Brand)
			}
		},
	)
}

@Composable
private fun BugField(
	value: String,
	onValueChange: (String) -> Unit,
	label: StringResource,
	hint: StringResource?,
	enabled: Boolean,
	minLines: Int = 1,
	error: StringResource? = null,
	keyboardType: KeyboardType = KeyboardType.Text,
) {
	TextField(
		value = value,
		onValueChange = onValueChange,
		modifier = Modifier.fillMaxWidth(),
		enabled = enabled,
		minLines = minLines,
		label = { Text(stringResource(label)) },
		placeholder = hint?.let { { Text(stringResource(it)) } },
		isError = error != null,
		supportingText = error?.let { { Text(stringResource(it)) } },
		keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
		shape = RoundedCornerShape(topStart = 4.dp, topEnd = 4.dp),
		colors = TextFieldDefaults.colors(),
	)
}

@Composable
internal fun NoteText(text: String, modifier: Modifier = Modifier) {
	Text(text, modifier = modifier, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
}
