package com.vnidrop.app.feature.send

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.formatBytes
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.*
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.TextButton
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import com.vnidrop.app.ui.theme.LocalVniDropColors
import org.jetbrains.compose.resources.pluralStringResource
import vnidrop.shared.generated.resources.send_more_count
import vnidrop.shared.generated.resources.transfer_file_count

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AndroidTransferComposer(
	coreInitialized: Boolean,
	state: TransferDraftState,
	onSelectFile: () -> Unit,
	onSelectFolder: () -> Unit,
	onRemoveFile: (DraftSourceId) -> Unit,
	onTransferNameChanged: (String) -> Unit,
	onSenderNameChanged: (String) -> Unit,
	onAccessPolicyChanged: (ShareAccessPolicy) -> Unit,
	onSubmit: () -> Unit,
	onDismiss: () -> Unit,
	snackbarHost: @Composable () -> Unit,
) {
	val editable = !state.isSubmitting && !state.isPicking
	Scaffold(
		containerColor = MaterialTheme.colorScheme.surface,
		modifier = Modifier.fillMaxSize().imePadding().testTag("android-transfer-composer"),
		topBar = {
			TopAppBar(
				title = { Text(stringResource(if (state.sources.isEmpty()) Res.string.send_choose_file_title else Res.string.send_review_title), maxLines = 1, overflow = TextOverflow.Ellipsis) },
				navigationIcon = {
					IconButton(onClick = onDismiss, enabled = !state.isSubmitting) { PlatformIcon(AppIcon.Close, stringResource(Res.string.button_close)) }
				},
			)
		},
		snackbarHost = snackbarHost,
		bottomBar = {
			if (state.sources.isNotEmpty()) Surface(color = MaterialTheme.colorScheme.surface) {
				Button(
					onClick = onSubmit,
					enabled = state.canSubmit(coreInitialized),
					modifier = Modifier.navigationBarsPadding().padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 20.dp)
						.fillMaxWidth().heightIn(min = 56.dp).testTag("submit-transfer"),
					contentPadding = PaddingValues(16.dp),
				) {
					if (state.isSubmitting) CircularProgressIndicator(Modifier.padding(end = 8.dp).size(18.dp), strokeWidth = 2.dp, color = LocalContentColor.current)
					Text(stringResource(when {
						state.isSubmitting -> Res.string.button_sharing_file
						state.destination is TransferDraftDestination.Targeted -> Res.string.saved_devices_send_action
						else -> Res.string.button_share_file
					}))
				}
			}
		},
	) { insets ->
		LazyColumn(
			modifier = Modifier.fillMaxSize().padding(insets).consumeWindowInsets(insets),
			contentPadding = PaddingValues(bottom = 16.dp),
		) {
			if (state.isPicking || state.isSubmitting) item { LinearProgressIndicator(Modifier.fillMaxWidth()) }
			if (state.sources.isEmpty()) {
				item {
					Text(stringResource(Res.string.send_choose_file_body), Modifier.padding(horizontal = 24.dp, vertical = 16.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
				}
				item {
					ListItem(
						modifier = Modifier.clickable(enabled = editable, onClick = onSelectFile),
						headlineContent = { Text(stringResource(Res.string.button_choose_files)) },
						leadingContent = { PlatformIcon(AppIcon.File, null, tint = MaterialTheme.colorScheme.primary) },
					)
					ListItem(
						modifier = Modifier.clickable(enabled = editable, onClick = onSelectFolder),
						headlineContent = { Text(stringResource(Res.string.button_choose_folder)) },
						leadingContent = { PlatformIcon(AppIcon.Folder, null, tint = MaterialTheme.colorScheme.primary) },
					)
				}
			} else {
				item(key = "sources") { SourcesCard(state, editable, onSelectFile, onRemoveFile) }
			}
			if (state.sources.isNotEmpty()) {
				item {
					Column(Modifier.padding(horizontal = 16.dp, vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
						OutlinedTextField(
							value = state.transferName, onValueChange = onTransferNameChanged,
							label = { Text(stringResource(Res.string.field_transfer_name)) },
							modifier = Modifier.fillMaxWidth(), enabled = editable, singleLine = true,
						)
						when (val destination = state.destination) {
							TransferDraftDestination.Invitation -> OutlinedTextField(
								value = state.senderName, onValueChange = onSenderNameChanged,
								label = { Text(stringResource(Res.string.field_sender_name)) },
								modifier = Modifier.fillMaxWidth(), enabled = editable, singleLine = true,
							)
							is TransferDraftDestination.Targeted -> Text(destination.receiver.displayName, style = MaterialTheme.typography.titleMedium)
							null -> Unit
						}
					}
				}
				if (state.destination == TransferDraftDestination.Invitation) item {
					Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
						Text(stringResource(Res.string.send_access_title), style = MaterialTheme.typography.titleSmall)
						Column(Modifier.selectableGroup(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
							listOf(ShareAccessPolicy.RequireApproval, ShareAccessPolicy.AnyoneWithTransfer).forEach { policy ->
								AccessPolicyCard(policy, selected = state.accessPolicy == policy, enabled = editable) { onAccessPolicyChanged(policy) }
							}
						}
						if (state.accessPolicy == ShareAccessPolicy.AnyoneWithTransfer) {
							val colors = LocalVniDropColors.current
							Row(
								Modifier.fillMaxWidth().background(colors.warning200, RoundedCornerShape(12.dp)).padding(horizontal = 14.dp, vertical = 12.dp),
								horizontalArrangement = Arrangement.spacedBy(10.dp),
							) {
								PlatformIcon(AppIcon.Info, contentDescription = null, tint = colors.warning600, modifier = Modifier.size(20.dp))
								Text(stringResource(Res.string.send_access_anyone_warning), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurface)
							}
						}
					}
				}
			}
		}
	}
}

@Composable
private fun SourcesCard(
	state: TransferDraftState,
	editable: Boolean,
	onChangeFiles: () -> Unit,
	onRemoveFile: (DraftSourceId) -> Unit,
) {
	var expanded by rememberSaveable { mutableStateOf(false) }
	val visible = if (expanded) state.sources else state.sources.take(COLLAPSED_SOURCE_COUNT)
	Column(
		Modifier.padding(horizontal = 16.dp).fillMaxWidth()
			.background(MaterialTheme.colorScheme.surfaceContainer, RoundedCornerShape(20.dp)).padding(vertical = 8.dp),
	) {
		Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
			val count = state.sources.size
			Text(
				"${pluralStringResource(Res.plurals.transfer_file_count, count, count)} · ${formatBytes(state.totalSelectedBytes)}",
				Modifier.weight(1f),
				style = MaterialTheme.typography.titleSmall,
			)
			TextButton(onClick = onChangeFiles, enabled = editable) { Text(stringResource(Res.string.button_change_files)) }
		}
		visible.forEach { file ->
			Row(
				Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(start = 16.dp, end = 4.dp),
				verticalAlignment = Alignment.CenterVertically,
				horizontalArrangement = Arrangement.spacedBy(12.dp),
			) {
				PlatformIcon(if (file.isDirectory) AppIcon.Folder else AppIcon.File, null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(20.dp))
				Text(file.displayName, Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
				Text(
					when {
						file.isDirectory -> stringResource(Res.string.send_folder_label)
						file.sizeBytes != null -> formatBytes(file.sizeBytes)
						else -> stringResource(Res.string.send_file_size_unknown)
					},
					style = MaterialTheme.typography.bodySmall,
					color = MaterialTheme.colorScheme.onSurfaceVariant,
				)
				IconButton(onClick = { onRemoveFile(file.id) }, enabled = editable) {
					PlatformIcon(AppIcon.Close, stringResource(Res.string.button_remove_file), modifier = Modifier.size(20.dp))
				}
			}
		}
		val hidden = state.sources.size - visible.size
		if (hidden > 0) {
			TextButton(onClick = { expanded = true }, modifier = Modifier.padding(horizontal = 4.dp)) {
				Text(stringResource(Res.string.send_more_count, hidden))
			}
		}
	}
}

@Composable
private fun AccessPolicyCard(policy: ShareAccessPolicy, selected: Boolean, enabled: Boolean, onSelect: () -> Unit) {
	val approval = policy == ShareAccessPolicy.RequireApproval
	val scheme = MaterialTheme.colorScheme
	val shape = RoundedCornerShape(20.dp)
	Row(
		Modifier.fillMaxWidth().clip(shape)
			.background(if (selected) scheme.primaryContainer else scheme.surfaceContainer)
			.border(2.dp, if (selected) scheme.primary else Color.Transparent, shape)
			.selectable(selected = selected, enabled = enabled, role = Role.RadioButton, onClick = onSelect)
			.padding(horizontal = 16.dp, vertical = 14.dp),
		horizontalArrangement = Arrangement.spacedBy(12.dp),
	) {
		PlatformIcon(
			if (approval) AppIcon.Shield else AppIcon.Globe,
			contentDescription = null,
			tint = if (selected) scheme.onPrimaryContainer else scheme.onSurfaceVariant,
			modifier = Modifier.size(24.dp),
		)
		Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
			Text(stringResource(if (approval) Res.string.send_access_approval else Res.string.send_access_anyone), style = MaterialTheme.typography.titleSmall)
			Text(
				stringResource(if (approval) Res.string.send_access_approval_description else Res.string.send_access_anyone_description),
				style = MaterialTheme.typography.bodyMedium,
				color = if (selected) scheme.onPrimaryContainer else scheme.onSurfaceVariant,
			)
		}
		RadioButton(selected = selected, onClick = null, enabled = enabled)
	}
}

private const val COLLAPSED_SOURCE_COUNT = 4
