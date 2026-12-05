package com.vnidrop.app.feature.receive

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularWavyProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.CoreState
import com.vnidrop.app.core.FolderAccessStatus
import com.vnidrop.app.ui.components.AdaptiveDrawer
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.ui.components.StatusChip
import com.vnidrop.app.ui.components.tonalColors
import com.vnidrop.app.ui.feedback.UiMessageController
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.feedback.VniDropSnackbarHost
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.platform.FullscreenDialog
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.state.percentLabel
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.state.progressForTransfer
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.pluralStringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.*

/** Callbacks for the Android receive flow, grouped so each page takes only what it renders. */
internal class ReceiveAcquisitionCallbacks(
	val onDismiss: () -> Unit,
	val onHide: () -> Unit,
	val onNameChanged: (String) -> Unit,
	val onResult: (ReceiveMethod, Result<String>) -> Unit,
	val onReceive: () -> Unit,
	val onCancelReceive: () -> Unit,
	val onChangeFolder: (() -> Unit)?,
	val onClearOutcome: () -> Unit,
	val onRetry: () -> Unit,
	val onRevealFolder: () -> Unit,
)

/**
 * Android receive flow: a connect sheet while no invitation is loaded, then full-screen
 * review, receiving and outcome pages.
 */
@Composable
internal fun AndroidReceiveAcquisition(
	core: CoreState,
	state: ReceiveState,
	windowClass: WindowClass,
	actions: ReceiveInvitationActions,
	callbacks: ReceiveAcquisitionCallbacks,
	messages: UiMessageController?,
) {
	val scan = {
		actions.scanQrCode(onOpenFileInstead = { actions.pickInvitation { callbacks.onResult(ReceiveMethod.InvitationFile, it) } }) {
			callbacks.onResult(ReceiveMethod.QrCode, it)
		}
	}
	val pickFile = { actions.pickInvitation { callbacks.onResult(ReceiveMethod.InvitationFile, it) } }
	val outcome = state.outcome
	if (outcome == null && state.ticket.isBlank() && !state.isInspecting) {
		ConnectSheet(windowClass, actions, callbacks.onDismiss, scan, pickFile)
		return
	}
	val leave = if (state.isReceiving) callbacks.onHide else callbacks.onDismiss
	FullscreenDialog(leave) {
		Scaffold(
			containerColor = MaterialTheme.colorScheme.surface,
			modifier = Modifier.fillMaxSize().imePadding().testTag("receive-acquisition"),
			snackbarHost = { messages?.let { VniDropSnackbarHost(it) } },
		) { insets ->
			Box(Modifier.fillMaxSize().padding(insets).consumeWindowInsets(insets)) {
				when {
					outcome != null -> OutcomePage(outcome, actions, callbacks, scan, pickFile)
					state.isReceiving -> ReceivingPage(core, state, callbacks)
					else -> ReviewPage(core, state, callbacks)
				}
			}
		}
	}
}

@Composable
private fun ConnectSheet(
	windowClass: WindowClass,
	actions: ReceiveInvitationActions,
	onDismiss: () -> Unit,
	onScan: () -> Unit,
	onPickFile: () -> Unit,
) {
	AdaptiveDrawer(windowClass = windowClass, onDismissRequest = onDismiss, dialogMaxWidth = 440.dp) {
		Column(Modifier.fillMaxWidth().padding(bottom = 16.dp).testTag("receive-acquisition")) {
			Text(
				stringResource(Res.string.receive_choose_method_title),
				Modifier.padding(horizontal = 24.dp).semantics { heading() },
				style = MaterialTheme.typography.titleLarge,
			)
			Text(
				stringResource(Res.string.receive_choose_method_body),
				Modifier.padding(start = 24.dp, end = 24.dp, top = 4.dp, bottom = 8.dp),
				style = MaterialTheme.typography.bodyMedium,
				color = MaterialTheme.colorScheme.onSurfaceVariant,
			)
			MethodRow(AppIcon.Scan, Res.string.receive_method_scan, Res.string.receive_method_scan_description, actions.qrAvailability, onScan)
			MethodRow(AppIcon.File, Res.string.receive_method_file, Res.string.receive_method_file_description, actions.fileAvailability, onPickFile)
		}
	}
}

@Composable
private fun MethodRow(icon: AppIcon, title: StringResource, description: StringResource, availability: ReceiveMethodAvailability, onClick: () -> Unit) {
	if (availability == ReceiveMethodAvailability.Hidden) return
	val enabled = availability == ReceiveMethodAvailability.Available
	Row(
		Modifier.fillMaxWidth().clickable(enabled = enabled, onClick = onClick).heightIn(min = 72.dp).padding(horizontal = 16.dp, vertical = 12.dp),
		verticalAlignment = Alignment.CenterVertically,
		horizontalArrangement = Arrangement.spacedBy(16.dp),
	) {
		Box(Modifier.size(40.dp).background(MaterialTheme.colorScheme.primaryContainer, CircleShape), contentAlignment = Alignment.Center) {
			PlatformIcon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.onPrimaryContainer, modifier = Modifier.size(20.dp))
		}
		Column(Modifier.weight(1f)) {
			Text(stringResource(title), style = MaterialTheme.typography.titleMedium)
			Text(
				stringResource(if (enabled) description else Res.string.value_unavailable),
				style = MaterialTheme.typography.bodyMedium,
				color = MaterialTheme.colorScheme.onSurfaceVariant,
			)
		}
	}
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun PageTopBar(title: StringResource?, navigationIcon: AppIcon, navigationLabel: StringResource, onNavigate: () -> Unit, enabled: Boolean = true) {
	TopAppBar(
		title = { title?.let { Text(stringResource(it), maxLines = 1, overflow = TextOverflow.Ellipsis) } },
		navigationIcon = { IconButton(onClick = onNavigate, enabled = enabled) { PlatformIcon(navigationIcon, stringResource(navigationLabel)) } },
		colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surface),
	)
}

@Composable
private fun PageBody(modifier: Modifier = Modifier, bottomBar: @Composable RowScope.() -> Unit, content: @Composable ColumnScope.() -> Unit) {
	Column(modifier.fillMaxSize()) {
		Column(
			Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp),
			verticalArrangement = Arrangement.spacedBy(16.dp),
			content = content,
		)
		Row(
			Modifier.fillMaxWidth().navigationBarsPadding().padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 20.dp),
			horizontalArrangement = Arrangement.spacedBy(8.dp),
		) { bottomBar() }
	}
}

@Composable
private fun ReviewPage(core: CoreState, state: ReceiveState, callbacks: ReceiveAcquisitionCallbacks) {
	Column(Modifier.fillMaxSize()) {
		PageTopBar(Res.string.receive_review_title, AppIcon.Close, Res.string.button_close, callbacks.onDismiss, enabled = !state.isInspecting)
		if (state.isInspecting) LinearProgressIndicator(Modifier.fillMaxWidth())
		val metadata = state.inspection?.metadata ?: return@Column
		PageBody(
			bottomBar = {
				Button(
					onClick = callbacks.onReceive,
					enabled = state.canReceive(core.isInitialized),
					modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp),
				) { Text(stringResource(Res.string.button_receive_files)) }
			},
		) {
			Surface(color = MaterialTheme.colorScheme.surfaceContainer, shape = RoundedCornerShape(16.dp)) {
				Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
					Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
						Box(Modifier.size(40.dp).background(MaterialTheme.colorScheme.primaryContainer, CircleShape), contentAlignment = Alignment.Center) {
							PlatformIcon(AppIcon.Device, contentDescription = null, tint = MaterialTheme.colorScheme.onPrimaryContainer, modifier = Modifier.size(20.dp))
						}
						Column(Modifier.weight(1f)) {
							metadata.senderName?.takeIf(String::isNotBlank)?.let {
								Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
							}
							Text(metadata.transferName, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.MiddleEllipsis)
						}
					}
					Text(
						transferSummary(metadata.fileCount, metadata.totalSize),
						style = MaterialTheme.typography.bodyMedium,
						color = MaterialTheme.colorScheme.onSurfaceVariant,
					)
				}
			}
			Surface(color = MaterialTheme.colorScheme.surfaceContainer, shape = RoundedCornerShape(16.dp)) {
				Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 4.dp)) {
					Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
						PlatformIcon(AppIcon.Folder, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(24.dp))
						Column(Modifier.weight(1f)) {
							Text(stringResource(Res.string.receive_saving_to), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
							Text(
								state.receiveFolder?.displayName ?: stringResource(Res.string.value_unavailable),
								style = MaterialTheme.typography.titleMedium,
								maxLines = 2,
								overflow = TextOverflow.MiddleEllipsis,
							)
						}
						FolderStatusChip(state)
					}
					if (callbacks.onChangeFolder != null) TextButton(
						onClick = callbacks.onChangeFolder,
						enabled = !state.isRequestingFolderPermission,
						modifier = Modifier.padding(start = 32.dp),
					) { Text(stringResource(Res.string.button_change_folder)) }
					else Box(Modifier.padding(bottom = 8.dp))
				}
			}
			OutlinedTextField(
				state.receiverName,
				callbacks.onNameChanged,
				modifier = Modifier.fillMaxWidth(),
				label = { Text(stringResource(Res.string.field_receiver_name)) },
				singleLine = true,
			)
			Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
				PlatformIcon(AppIcon.Shield, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(16.dp))
				Text(
					"${stringResource(Res.string.receive_name_hint)} ${stringResource(Res.string.receive_no_overwrite_hint)}",
					style = MaterialTheme.typography.bodySmall,
					color = MaterialTheme.colorScheme.onSurfaceVariant,
				)
			}
			state.lastReceiveError?.let { Text(it.text(), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.error) }
		}
	}
}

@Composable
private fun FolderStatusChip(state: ReceiveState) {
	val (label, tone) = when {
		state.isRequestingFolderPermission -> Res.string.folder_status_validating to PillTone.Neutral
		state.folderAccessStatus == FolderAccessStatus.Writable -> Res.string.folder_status_writable to PillTone.Success
		state.needsFolderPermission || state.folderAccessStatus == FolderAccessStatus.PermissionRequired ->
			Res.string.folder_status_permission_required to PillTone.Warning
		else -> Res.string.folder_status_unavailable to PillTone.Destructive
	}
	StatusChip(stringResource(label), tone = tone, icon = if (tone == PillTone.Success) AppIcon.Check else null)
}

private enum class StepState { Done, Now, Todo }

private val receiveSteps = listOf(
	Res.string.progress_connecting,
	Res.string.progress_requesting_access,
	Res.string.progress_downloading,
	Res.string.progress_saving,
)

/** Maps the core's latest progress phase onto the four steps the page lists. */
private fun receiveStepIndex(phase: String?): Int = when (phase) {
	"handshake" -> 1
	"download" -> 2
	"export" -> 3
	else -> 0
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ReceivingPage(core: CoreState, state: ReceiveState, callbacks: ReceiveAcquisitionCallbacks) {
	val progress = state.activeReceiveTransferId?.let { progressForTransfer(core.events, it) }
	val fraction = progress?.progress
	Column(Modifier.fillMaxSize().testTag("receive-receiving")) {
		PageTopBar(Res.string.progress_receiving, AppIcon.ArrowBack, Res.string.button_back, callbacks.onHide)
		PageBody(
			bottomBar = {
				OutlinedButton(onClick = callbacks.onCancelReceive, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
					Text(stringResource(Res.string.button_cancel_receive), textAlign = TextAlign.Center)
				}
				FilledTonalButton(onClick = callbacks.onHide, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
					Text(stringResource(Res.string.button_hide))
				}
			},
		) {
			Box(Modifier.fillMaxWidth().padding(top = 8.dp), contentAlignment = Alignment.Center) {
				val ring = Modifier.size(200.dp)
				val stroke = Stroke(width = with(LocalDensity.current) { 8.dp.toPx() })
				if (fraction == null) CircularWavyProgressIndicator(ring, stroke = stroke, trackStroke = stroke)
				else CircularWavyProgressIndicator(progress = { fraction }, modifier = ring, stroke = stroke, trackStroke = stroke)
				Column(horizontalAlignment = Alignment.CenterHorizontally) {
					fraction?.let {
						Text(percentLabel(it), style = MaterialTheme.typography.displayMedium)
					}
					Text(
						stringResource(progress?.label ?: Res.string.progress_receiving),
						style = MaterialTheme.typography.bodyMedium,
						color = MaterialTheme.colorScheme.onSurfaceVariant,
					)
				}
			}
			Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
				state.inspection?.metadata?.let {
					Text(it.transferName, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.MiddleEllipsis, textAlign = TextAlign.Center)
				}
				progress?.detail?.let {
					Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
				}
			}
			Column {
				Text(
					stringResource(Res.string.receive_steps_title),
					Modifier.padding(bottom = 4.dp).semantics { heading() },
					style = MaterialTheme.typography.titleSmall,
					color = MaterialTheme.colorScheme.primary,
				)
				val current = receiveStepIndex(progress?.phase)
				receiveSteps.forEachIndexed { index, label ->
					StepRow(stringResource(label), if (index < current) StepState.Done else if (index == current) StepState.Now else StepState.Todo)
				}
			}
		}
	}
}

@Composable
private fun StepRow(label: String, step: StepState) {
	val scheme = MaterialTheme.colorScheme
	val (background, foreground) = when (step) {
		StepState.Done -> PillTone.Success.tonalColors()
		StepState.Now -> scheme.primary to scheme.onPrimary
		StepState.Todo -> scheme.surfaceContainerHighest to scheme.onSurfaceVariant
	}
	Row(Modifier.fillMaxWidth().heightIn(min = 40.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
		Box(Modifier.size(24.dp).background(background, CircleShape), contentAlignment = Alignment.Center) {
			if (step == StepState.Done) PlatformIcon(AppIcon.Check, contentDescription = null, tint = foreground, modifier = Modifier.size(14.dp))
			else Box(Modifier.size(8.dp).background(foreground, CircleShape))
		}
		Text(label, color = if (step == StepState.Todo) scheme.onSurfaceVariant else scheme.onSurface, style = MaterialTheme.typography.bodyLarge)
	}
}

@Composable
private fun OutcomePage(
	outcome: ReceiveOutcome,
	actions: ReceiveInvitationActions,
	callbacks: ReceiveAcquisitionCallbacks,
	onScan: () -> Unit,
	onPickFile: () -> Unit,
) {
	Column(Modifier.fillMaxSize().testTag("receive-outcome")) {
		PageTopBar(null, AppIcon.Close, Res.string.button_close, callbacks.onDismiss)
		when (outcome) {
			is ReceiveOutcome.Received -> PageBody(
				bottomBar = {
					if (outcome.canRevealFolder) Button(onClick = callbacks.onRevealFolder, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
						Text(stringResource(Res.string.button_show_in_files))
					}
					FilledTonalButton(onClick = callbacks.onDismiss, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
						Text(stringResource(Res.string.common_done))
					}
				},
			) {
				Column(Modifier.fillMaxWidth().padding(top = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
					val (background, foreground) = PillTone.Success.tonalColors()
					Box(Modifier.size(88.dp).background(background, CircleShape), contentAlignment = Alignment.Center) {
						PlatformIcon(AppIcon.Check, contentDescription = null, tint = foreground, modifier = Modifier.size(44.dp))
					}
					Text(stringResource(Res.string.receive_completed), Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
					Text(
						"“${outcome.transferName}” · ${transferSummary(outcome.fileCount, outcome.totalSize)}\n" +
							stringResource(Res.string.receive_saved_to, outcome.folder.displayName),
						style = MaterialTheme.typography.bodyMedium,
						color = MaterialTheme.colorScheme.onSurfaceVariant,
						textAlign = TextAlign.Center,
					)
				}
			}
			is ReceiveOutcome.DownloadFailed -> FailurePage(
				icon = AppIcon.Close,
				title = Res.string.notifications_receive_failed_title,
				message = outcome.message,
				tips = listOf(Res.string.receive_tip_keep_open, Res.string.receive_tip_matching_network, Res.string.receive_tip_nothing_overwritten),
				onClose = callbacks.onDismiss,
				action = if (outcome.canRetry) Res.string.button_retry to callbacks.onRetry else null,
			)
			is ReceiveOutcome.InvitationUnusable -> {
				val qr = outcome.method == ReceiveMethod.QrCode && actions.qrAvailability == ReceiveMethodAvailability.Available
				FailurePage(
					icon = AppIcon.Info,
					title = Res.string.receive_invitation_unusable_title,
					message = outcome.message,
					tips = listOf(Res.string.receive_tip_sender_stopped, Res.string.receive_tip_network_changed, Res.string.receive_tip_chat_app),
					onClose = callbacks.onDismiss,
					action = if (qr) Res.string.button_scan_again to { callbacks.onClearOutcome(); onScan() }
					else Res.string.receive_method_file to { callbacks.onClearOutcome(); onPickFile() },
				)
			}
		}
	}
}

@Composable
private fun FailurePage(
	icon: AppIcon,
	title: StringResource,
	message: UiText,
	tips: List<StringResource>,
	onClose: () -> Unit,
	action: Pair<StringResource, () -> Unit>?,
) {
	PageBody(
		bottomBar = {
			FilledTonalButton(onClick = onClose, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) { Text(stringResource(Res.string.button_close)) }
			action?.let { (label, onClick) ->
				Button(onClick = onClick, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) { Text(stringResource(label), textAlign = TextAlign.Center) }
			}
		},
	) {
		Column(Modifier.padding(horizontal = 8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
			Box(
				Modifier.size(64.dp).background(MaterialTheme.colorScheme.errorContainer, RoundedCornerShape(20.dp)),
				contentAlignment = Alignment.Center,
			) { PlatformIcon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.onErrorContainer, modifier = Modifier.size(32.dp)) }
			Text(stringResource(title), Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall)
			Text(message.text(), style = MaterialTheme.typography.bodyLarge)
			Surface(color = MaterialTheme.colorScheme.surfaceContainer, shape = RoundedCornerShape(16.dp)) {
				Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
					Text(stringResource(Res.string.receive_failure_tips_title), Modifier.semantics { heading() }, style = MaterialTheme.typography.titleSmall)
					tips.forEach { tip ->
						Text("· ${stringResource(tip)}", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
					}
				}
			}
		}
	}
}

@Composable
private fun transferSummary(fileCount: ULong, totalSize: ULong): String {
	val count = fileCount.coerceAtMost(Int.MAX_VALUE.toULong()).toInt()
	return "${pluralStringResource(Res.plurals.transfer_file_count, count, count)} · ${formatBytes(totalSize)}"
}

@Composable
internal fun UiText.text(): String = when (this) {
	is UiText.Dynamic -> value
	is UiText.Resource -> stringResource(resource, *formatArgs.toTypedArray())
}
