package com.vnidrop.app.feature.send

import com.vnidrop.app.ui.components.androidFilledButtonColors
import vnidrop.shared.generated.resources.button_back
import vnidrop.shared.generated.resources.nav_send
import vnidrop.shared.generated.resources.windows_create_invitation
import vnidrop.shared.generated.resources.android_add_more
import com.vnidrop.app.ui.components.AndroidBottomButtonHeight
import androidx.compose.foundation.layout.height
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.foundation.text.BasicTextField
import com.vnidrop.app.ui.components.segmentShape
import com.vnidrop.app.ui.components.segmentContainerColor
import com.vnidrop.app.ui.components.SegmentHeader
import com.vnidrop.app.ui.components.SegmentGap
import androidx.compose.foundation.layout.Box
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.fadeOut
import androidx.compose.animation.fadeIn
import androidx.compose.animation.expandVertically
import androidx.compose.animation.AnimatedVisibility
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
	onAccessPolicyChanged: (ShareAccessPolicy) -> Unit,
	onSubmit: () -> Unit,
	onDismiss: () -> Unit,
	snackbarHost: @Composable () -> Unit,
) {
	val editable = !state.isSubmitting && !state.isPicking
	val page = MaterialTheme.colorScheme.background
	Scaffold(
		containerColor = page,
		modifier = Modifier.fillMaxSize().imePadding().testTag("android-transfer-composer"),
		topBar = {
			TopAppBar(
				title = { Text(stringResource(Res.string.nav_send), maxLines = 1, overflow = TextOverflow.Ellipsis) },
				navigationIcon = {
					IconButton(onClick = onDismiss, enabled = !state.isSubmitting) { PlatformIcon(AppIcon.ArrowBack, stringResource(Res.string.button_back)) }
				},
				colors = TopAppBarDefaults.topAppBarColors(containerColor = page, scrolledContainerColor = page),
			)
		},
		snackbarHost = snackbarHost,
		bottomBar = {
			if (state.sources.isNotEmpty()) Button(
				colors = androidFilledButtonColors(),
				onClick = onSubmit,
				enabled = state.canSubmit(coreInitialized),
				modifier = Modifier.fillMaxWidth().navigationBarsPadding().padding(16.dp).height(AndroidBottomButtonHeight).testTag("submit-transfer"),
			) {
				if (state.isSubmitting) CircularProgressIndicator(Modifier.padding(end = 8.dp).size(18.dp), strokeWidth = 2.dp, color = LocalContentColor.current)
				Text(
					stringResource(when {
						state.isSubmitting -> Res.string.button_sharing_file
						state.destination is TransferDraftDestination.Targeted -> Res.string.saved_devices_send_action
						else -> Res.string.windows_create_invitation
					}),
					style = MaterialTheme.typography.titleMedium,
				)
			}
		},
	) { insets ->
		LazyColumn(
			modifier = Modifier.fillMaxSize().padding(insets).consumeWindowInsets(insets),
			contentPadding = PaddingValues(bottom = 40.dp),
		) {
			if (state.isPicking || state.isSubmitting) item { LinearProgressIndicator(Modifier.fillMaxWidth()) }
			if (state.sources.isEmpty()) {
				item {
					Text(stringResource(Res.string.send_choose_file_body), Modifier.padding(horizontal = 32.dp, vertical = 16.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
				}
				item {
					val choices = listOf(
						Triple(AppIcon.FileFilled, Res.string.button_choose_files, onSelectFile),
						Triple(AppIcon.FolderFilled, Res.string.button_choose_folder, onSelectFolder),
					)
					Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(SegmentGap)) {
						choices.forEachIndexed { index, (icon, label, action) ->
							Surface(
								onClick = action,
								enabled = editable,
								shape = segmentShape(index, choices.size),
								color = segmentContainerColor,
							) {
								Row(
									Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 16.dp),
									verticalAlignment = Alignment.CenterVertically,
									horizontalArrangement = Arrangement.spacedBy(16.dp),
								) {
									PlatformIcon(icon, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
									Text(stringResource(label), style = MaterialTheme.typography.bodyLarge)
								}
							}
						}
					}
				}
			} else {
				item(key = "name") {
					// The name reads as the page's headline but stays editable in place.
					Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 16.dp)) {
						val label = stringResource(Res.string.field_name)
						BasicTextField(
							value = state.transferName,
							onValueChange = onTransferNameChanged,
							enabled = editable,
							singleLine = true,
							textStyle = MaterialTheme.typography.headlineSmall.copy(color = MaterialTheme.colorScheme.onSurface),
							cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
							modifier = Modifier.fillMaxWidth().semantics { contentDescription = label }.testTag("transfer-name"),
						)
						val count = state.sources.size
						Text(
							listOfNotNull(
								(state.destination as? TransferDraftDestination.Targeted)?.receiver?.displayName,
								pluralStringResource(Res.plurals.transfer_file_count, count, count),
								formatBytes(state.totalSelectedBytes),
							).joinToString(" · "),
							style = MaterialTheme.typography.bodyMedium,
							color = MaterialTheme.colorScheme.onSurfaceVariant,
						)
					}
				}
				item(key = "sources") { Sources(state, editable, onSelectFile, onRemoveFile) }
				if (state.destination == TransferDraftDestination.Invitation) item(key = "access") {
					Column {
						SegmentHeader(stringResource(Res.string.send_access_title), Modifier.padding(top = 4.dp))
						val policies = listOf(ShareAccessPolicy.RequireApproval, ShareAccessPolicy.AnyoneWithTransfer)
						Column(Modifier.padding(horizontal = 16.dp).selectableGroup()) {
							policies.forEach { policy ->
								AccessPolicyRow(policy, selected = state.accessPolicy == policy, enabled = editable) {
									onAccessPolicyChanged(policy)
								}
							}
						}
						AnimatedVisibility(
							visible = state.accessPolicy == ShareAccessPolicy.AnyoneWithTransfer,
							enter = fadeIn() + expandVertically(),
							exit = fadeOut() + shrinkVertically(),
						) {
							Row(Modifier.padding(start = 32.dp, end = 32.dp, top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
								PlatformIcon(AppIcon.Error, contentDescription = null, tint = MaterialTheme.colorScheme.error, modifier = Modifier.padding(top = 1.dp).size(18.dp))
								Text(stringResource(Res.string.send_access_anyone_warning), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.error)
							}
						}
					}
				}
			}
		}
	}
}

@Composable
private fun Sources(
	state: TransferDraftState,
	editable: Boolean,
	onAddFiles: () -> Unit,
	onRemoveFile: (DraftSourceId) -> Unit,
) {
	var expanded by rememberSaveable { mutableStateOf(false) }
	val visible = if (expanded) state.sources else state.sources.take(COLLAPSED_SOURCE_COUNT)
	val hidden = state.sources.size - visible.size
	val rows = visible.size + if (hidden > 0) 1 else 0
	Column {
		Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(SegmentGap)) {
			visible.forEachIndexed { index, file ->
				Surface(shape = segmentShape(index, rows), color = segmentContainerColor) {
					Row(
						Modifier.fillMaxWidth().heightIn(min = 72.dp).padding(start = 16.dp, end = 8.dp),
						verticalAlignment = Alignment.CenterVertically,
						horizontalArrangement = Arrangement.spacedBy(16.dp),
					) {
						Box(Modifier.size(40.dp).clip(RoundedCornerShape(8.dp)), contentAlignment = Alignment.Center) {
							if (file.thumbnailBytes != null) {
								FileArtwork(file.thumbnailBytes, Modifier.fillMaxSize())
							} else {
								PlatformIcon(if (file.isDirectory) AppIcon.FolderFilled else AppIcon.FileFilled, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
							}
						}
						Column(Modifier.weight(1f)) {
							Text(file.displayName, style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
							Text(
								when {
									file.isDirectory -> stringResource(Res.string.send_folder_label)
									file.sizeBytes != null -> formatBytes(file.sizeBytes)
									else -> stringResource(Res.string.send_file_size_unknown)
								},
								style = MaterialTheme.typography.bodyMedium,
								color = MaterialTheme.colorScheme.onSurfaceVariant,
							)
						}
						IconButton(onClick = { onRemoveFile(file.id) }, enabled = editable) {
							PlatformIcon(AppIcon.Close, stringResource(Res.string.button_remove_file), tint = MaterialTheme.colorScheme.onSurfaceVariant)
						}
					}
				}
			}
			if (hidden > 0) {
				Surface(onClick = { expanded = true }, shape = segmentShape(visible.size, rows), color = segmentContainerColor) {
					Box(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 24.dp), contentAlignment = Alignment.CenterStart) {
						Text(stringResource(Res.string.send_more_count, hidden), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
					}
				}
			}
		}
		TextButton(onClick = onAddFiles, enabled = editable, modifier = Modifier.padding(start = 8.dp, top = 4.dp)) {
			PlatformIcon(AppIcon.Add, null, modifier = Modifier.size(18.dp))
			Text(stringResource(Res.string.android_add_more), Modifier.padding(start = 8.dp))
		}
	}
}

@Composable
private fun AccessPolicyRow(policy: ShareAccessPolicy, selected: Boolean, enabled: Boolean, onSelect: () -> Unit) {
	val approval = policy == ShareAccessPolicy.RequireApproval
	Row(
		Modifier.fillMaxWidth()
			.selectable(selected = selected, enabled = enabled, role = Role.RadioButton, onClick = onSelect)
			.heightIn(min = 56.dp)
			.padding(vertical = 8.dp),
		verticalAlignment = Alignment.CenterVertically,
		horizontalArrangement = Arrangement.spacedBy(16.dp),
	) {
		RadioButton(selected = selected, onClick = null, enabled = enabled, modifier = Modifier.padding(start = 4.dp))
		Column(Modifier.weight(1f)) {
			Text(stringResource(if (approval) Res.string.send_access_approval else Res.string.send_access_anyone), style = MaterialTheme.typography.bodyLarge)
			if (approval) Text(
				stringResource(Res.string.send_access_approval_description),
				style = MaterialTheme.typography.bodyMedium,
				color = MaterialTheme.colorScheme.onSurfaceVariant,
			)
		}
	}
}

private const val COLLAPSED_SOURCE_COUNT = 4
