package com.vnidrop.app.feature.receive

import vnidrop.shared.generated.resources.saved_devices_transfer_progress
import vnidrop.shared.generated.resources.mac_time_left
import vnidrop.shared.generated.resources.duration_seconds
import vnidrop.shared.generated.resources.duration_minutes
import vnidrop.shared.generated.resources.button_cancel
import vnidrop.shared.generated.resources.button_retry
import com.vnidrop.app.ui.state.formatBytes
import androidx.compose.runtime.remember
import com.vnidrop.app.ui.components.androidFilledButtonColors
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.PaddingValues
import com.vnidrop.app.ui.components.SegmentEndRadius
import com.vnidrop.app.ui.components.segmentContainerColor
import com.vnidrop.app.ui.components.AndroidBottomButtonHeight
import com.vnidrop.app.ui.components.AndroidListRow
import com.vnidrop.app.ui.components.AndroidHero
import com.vnidrop.app.ui.components.AndroidAvatar
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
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
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.CoreState
import com.vnidrop.app.core.FolderAccessStatus
import com.vnidrop.app.feature.transfers.AnimatedDigits
import com.vnidrop.app.ui.components.FinishHaptic
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.ui.components.StatusChip
import com.vnidrop.app.ui.components.finishPop
import com.vnidrop.app.ui.feedback.UiMessageController
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.feedback.VniDropSnackbarHost
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.platform.FullscreenDialog
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.state.percentLabel
import com.vnidrop.app.ui.state.progressForTransfer
import com.vnidrop.app.ui.state.transferSizeSummary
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
private enum class ReceiveStage { Connect, Review, Receiving, Outcome }

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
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
	val leave = if (state.isReceiving) callbacks.onHide else callbacks.onDismiss
	FullscreenDialog(leave) {
		Scaffold(
			containerColor = MaterialTheme.colorScheme.surface,
			modifier = Modifier.fillMaxSize().imePadding().testTag("receive-acquisition"),
			snackbarHost = { messages?.let { VniDropSnackbarHost(it) } },
		) { insets ->
			val stage = when {
				outcome != null -> ReceiveStage.Outcome
				state.isReceiving -> ReceiveStage.Receiving
				state.ticket.isBlank() && !state.isInspecting -> ReceiveStage.Connect
				else -> ReceiveStage.Review
			}
			val spatial = MaterialTheme.motionScheme.defaultSpatialSpec<Float>()
			val effects = MaterialTheme.motionScheme.defaultEffectsSpec<Float>()
			AnimatedContent(
				targetState = stage,
				modifier = Modifier.fillMaxSize().padding(insets).consumeWindowInsets(insets),
				transitionSpec = { (fadeIn(effects) + scaleIn(spatial, initialScale = 0.94f)) togetherWith fadeOut(effects) },
				label = "receive-stage",
			) { shown ->
				Box(Modifier.fillMaxSize()) {
					when (shown) {
						// The outcome is read again here: the leaving page keeps its own frame.
						ReceiveStage.Outcome -> {
							val shownOutcome = state.outcome
							when {
								shownOutcome == null -> Unit
								// A failed receive keeps the invitation on screen, as the canvas does, so trying again is one tap.
								shownOutcome is ReceiveOutcome.DownloadFailed && state.inspection != null ->
									ReviewPage(core, state, callbacks, failure = shownOutcome)
								else -> OutcomePage(shownOutcome, actions, callbacks, scan, pickFile)
							}
						}
						ReceiveStage.Receiving -> ReceivingPage(core, state, callbacks)
						ReceiveStage.Review -> ReviewPage(core, state, callbacks)
						ReceiveStage.Connect -> ConnectPage(actions, callbacks.onDismiss, scan, pickFile)
					}
				}
			}
		}
	}
}

/** The canvas's Receive screen: scan the sender's QR code, or open their invitation file. */
@Composable
private fun ConnectPage(actions: ReceiveInvitationActions, onDismiss: () -> Unit, onScan: () -> Unit, onPickFile: () -> Unit) {
	Column(Modifier.fillMaxSize()) {
		PageTopBar(Res.string.nav_receive, AppIcon.ArrowBack, Res.string.button_back, onDismiss)
		Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
			AndroidHero(AppIcon.Scan, stringResource(Res.string.android_scan_invitation), subtitle = stringResource(Res.string.android_scan_invitation_body))
			if (actions.qrAvailability != ReceiveMethodAvailability.Hidden) Button(
				colors = androidFilledButtonColors(),
				onClick = onScan,
				enabled = actions.qrAvailability == ReceiveMethodAvailability.Available,
				modifier = Modifier.fillMaxWidth().padding(top = 8.dp).height(AndroidBottomButtonHeight).testTag("receive-scan"),
			) {
				PlatformIcon(AppIcon.Scan, contentDescription = null, modifier = Modifier.size(18.dp))
				Text(stringResource(Res.string.receive_method_scan), Modifier.padding(start = 8.dp), style = MaterialTheme.typography.titleMedium)
			}
			if (actions.fileAvailability != ReceiveMethodAvailability.Hidden) OutlinedButton(
				onClick = onPickFile,
				enabled = actions.fileAvailability == ReceiveMethodAvailability.Available,
				modifier = Modifier.fillMaxWidth().padding(top = 12.dp).height(AndroidBottomButtonHeight).testTag("receive-open-file"),
			) {
				PlatformIcon(AppIcon.File, contentDescription = null, modifier = Modifier.size(18.dp))
				Text(stringResource(Res.string.button_open_invitation_file), Modifier.padding(start = 8.dp), style = MaterialTheme.typography.titleMedium)
			}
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
			Modifier.fillMaxWidth().navigationBarsPadding().padding(16.dp),
			horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
			verticalAlignment = Alignment.CenterVertically,
		) { bottomBar() }
	}
}

@Composable
private fun ReviewPage(core: CoreState, state: ReceiveState, callbacks: ReceiveAcquisitionCallbacks, failure: ReceiveOutcome.DownloadFailed? = null) {
	Column(Modifier.fillMaxSize()) {
		PageTopBar(Res.string.nav_receive, AppIcon.ArrowBack, Res.string.button_back, callbacks.onDismiss, enabled = !state.isInspecting)
		if (state.isInspecting) LinearProgressIndicator(Modifier.fillMaxWidth())
		val metadata = state.inspection?.metadata ?: return@Column
		PageBody(
			bottomBar = {
				TextButton(onClick = callbacks.onDismiss, modifier = Modifier.height(AndroidBottomButtonHeight)) {
					Text(stringResource(if (failure != null) Res.string.button_cancel else Res.string.offer_decline), style = MaterialTheme.typography.titleMedium)
				}
				if (failure == null || failure.canRetry) Button(
					colors = androidFilledButtonColors(),
					onClick = if (failure != null) callbacks.onRetry else callbacks.onReceive,
					enabled = failure != null || state.canReceive(core.isInitialized),
					modifier = Modifier.height(AndroidBottomButtonHeight).testTag("receive-confirm"),
					contentPadding = PaddingValues(horizontal = 24.dp),
				) {
					Text(stringResource(if (failure != null) Res.string.button_retry else Res.string.button_receive), style = MaterialTheme.typography.titleMedium)
				}
			},
		) {
			failure?.let { FailureBanner(it.message) }
			val sender = metadata.senderName?.takeIf(String::isNotBlank)
			Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
				AndroidAvatar(AppIcon.Device, size = 56.dp, iconSize = 24.dp)
				Column(Modifier.weight(1f)) {
					Text(sender ?: metadata.transferName, style = MaterialTheme.typography.headlineSmall, maxLines = 2, overflow = TextOverflow.MiddleEllipsis)
					Text(
						stringResource(Res.string.android_wants_to_send, transferSizeSummary(metadata.fileCount, metadata.totalSize)),
						style = MaterialTheme.typography.bodyMedium,
						color = MaterialTheme.colorScheme.onSurfaceVariant,
					)
				}
			}
			ReceiveTransferRow(metadata.transferName, metadata.fileCount, metadata.totalSize)
			Surface(color = segmentContainerColor, shape = RoundedCornerShape(SegmentEndRadius)) {
				AndroidListRow(
					stringResource(Res.string.field_save_to),
					subtitle = state.receiveFolder?.displayName ?: stringResource(Res.string.value_unavailable),
					onClick = callbacks.onChangeFolder,
					enabled = !state.isRequestingFolderPermission,
					leading = { AndroidAvatar(AppIcon.Folder) },
					trailing = {
						FolderStatusChip(state)
						if (callbacks.onChangeFolder != null) PlatformIcon(AppIcon.ChevronRight, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
					},
				)
			}
			state.lastReceiveError?.let { Text(it.text(), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.error) }
		}
	}
}

/** The incoming transfer as one row: the invitation names the transfer, not each file. */
@Composable
private fun ReceiveTransferRow(name: String, fileCount: ULong, totalSize: ULong) {
	Surface(color = segmentContainerColor, shape = RoundedCornerShape(SegmentEndRadius)) {
		AndroidListRow(
			name,
			subtitle = transferSizeSummary(fileCount, totalSize),
			leading = {
				PlatformIcon(
					if (fileCount > 1u) AppIcon.Folder else AppIcon.File,
					contentDescription = null,
					tint = MaterialTheme.colorScheme.primary,
					modifier = Modifier.size(32.dp),
				)
			},
		)
	}
}

@Composable
private fun FolderStatusChip(state: ReceiveState) {
	val (label, tone) = when {
		state.isRequestingFolderPermission -> Res.string.folder_status_validating to PillTone.Neutral
		// A usable folder needs no badge; only a problem earns one.
		state.folderAccessStatus == FolderAccessStatus.Writable -> return
		state.needsFolderPermission || state.folderAccessStatus == FolderAccessStatus.PermissionRequired ->
			Res.string.folder_status_permission_required to PillTone.Warning
		else -> Res.string.folder_status_unavailable to PillTone.Destructive
	}
	StatusChip(stringResource(label), tone = tone, icon = if (tone == PillTone.Success) AppIcon.Check else null)
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ReceivingPage(core: CoreState, state: ReceiveState, callbacks: ReceiveAcquisitionCallbacks) {
	val progress = state.activeReceiveTransferId?.let { progressForTransfer(core.events, it) }
	val fraction = progress?.progress
	val metadata = state.inspection?.metadata
	Column(Modifier.fillMaxSize().testTag("receive-receiving")) {
		PageTopBar(Res.string.progress_receiving, AppIcon.ArrowBack, Res.string.button_back, callbacks.onHide)
		PageBody(
			bottomBar = {
				OutlinedButton(onClick = callbacks.onCancelReceive, modifier = Modifier.weight(1f).height(AndroidBottomButtonHeight)) {
					Text(stringResource(Res.string.button_cancel), style = MaterialTheme.typography.titleMedium)
				}
			},
		) {
			val sender = metadata?.senderName?.takeIf(String::isNotBlank)
			Text(
				sender?.let { stringResource(Res.string.live_activity_receiving_from, it) } ?: metadata?.transferName.orEmpty(),
				Modifier.semantics { heading() },
				style = MaterialTheme.typography.titleLarge,
				maxLines = 2,
				overflow = TextOverflow.MiddleEllipsis,
			)
			Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
				if (fraction == null) LinearWavyProgressIndicator(Modifier.fillMaxWidth())
				else {
					val animated by animateFloatAsState(fraction, MaterialTheme.motionScheme.defaultSpatialSpec(), label = "receive-bar")
					LinearWavyProgressIndicator(progress = { animated }, modifier = Modifier.fillMaxWidth())
				}
				val total = metadata?.totalSize?.toLong()
				val bytes = if (fraction != null && total != null) (fraction * total).toLong() else null
				val secondsLeft = rememberSecondsLeft(bytes, total)
				Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
					Text(
						if (bytes != null && total != null) {
							stringResource(Res.string.saved_devices_transfer_progress, formatBytes(bytes.toULong()), formatBytes(total.toULong()))
						} else {
							progress?.detail ?: stringResource(progress?.label ?: Res.string.progress_receiving)
						},
						Modifier.weight(1f),
						style = MaterialTheme.typography.bodyMedium,
						color = MaterialTheme.colorScheme.onSurfaceVariant,
					)
					val muted = MaterialTheme.colorScheme.onSurfaceVariant
					// The estimate needs a second sample; until then the percentage stands in for it.
					when {
						secondsLeft != null -> Text(stringResource(Res.string.mac_time_left, durationLabel(secondsLeft)), style = MaterialTheme.typography.bodyMedium, color = muted)
						fraction != null -> AnimatedDigits(percentLabel(fraction), MaterialTheme.typography.bodyMedium, muted)
					}
				}
			}
			metadata?.let { ReceiveTransferRow(it.transferName, it.fileCount, it.totalSize) }
		}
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
		PageTopBar(if (outcome is ReceiveOutcome.Received) Res.string.receive_completed else null, AppIcon.ArrowBack, Res.string.button_back, callbacks.onDismiss)
		when (outcome) {
			is ReceiveOutcome.Received -> PageBody(
				bottomBar = {
					TextButton(onClick = callbacks.onDismiss, modifier = Modifier.height(AndroidBottomButtonHeight)) {
						Text(stringResource(Res.string.button_close), style = MaterialTheme.typography.titleMedium)
					}
					if (outcome.canRevealFolder) Button(
						colors = androidFilledButtonColors(),
						onClick = callbacks.onRevealFolder,
						modifier = Modifier.height(AndroidBottomButtonHeight),
						contentPadding = PaddingValues(horizontal = 24.dp),
					) { Text(stringResource(Res.string.android_open), style = MaterialTheme.typography.titleMedium) }
				},
			) {
				FinishHaptic(success = true)
				val count = outcome.fileCount.coerceAtMost(Int.MAX_VALUE.toULong()).toInt()
				AndroidHero(
					AppIcon.CheckCircle,
					pluralStringResource(Res.plurals.android_received_items, count, count),
					Modifier.semantics { heading() },
					subtitle = stringResource(Res.string.receive_saved_to, outcome.folder.displayName),
					tone = PillTone.Success,
					iconModifier = Modifier.finishPop(),
				)
			}
			is ReceiveOutcome.DownloadFailed -> FailurePage(
				haptic = true,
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
	haptic: Boolean = false,
) {
	if (haptic) FinishHaptic(success = false)
	PageBody(
		bottomBar = {
			FilledTonalButton(onClick = onClose, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) { Text(stringResource(Res.string.button_close)) }
			action?.let { (label, onClick) ->
				Button(colors = androidFilledButtonColors(), onClick = onClick, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) { Text(stringResource(label), textAlign = TextAlign.Center) }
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
private fun FailureBanner(message: UiText) {
	FinishHaptic(success = false)
	val scheme = MaterialTheme.colorScheme
	Surface(color = scheme.errorContainer, shape = RoundedCornerShape(SegmentEndRadius), modifier = Modifier.fillMaxWidth().testTag("receive-failure-banner")) {
		Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
			PlatformIcon(AppIcon.Warning, contentDescription = null, tint = scheme.onErrorContainer, modifier = Modifier.size(20.dp))
			Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
				Text(stringResource(Res.string.notifications_receive_failed_title), Modifier.semantics { heading() }, style = MaterialTheme.typography.titleSmall, color = scheme.onErrorContainer)
				Text(message.text(), style = MaterialTheme.typography.bodyMedium, color = scheme.onErrorContainer)
			}
		}
	}
}

/** Seconds until the receive finishes, from the rate since the first byte count; null until there is a rate. */
@Composable
private fun rememberSecondsLeft(bytes: Long?, total: Long?): Long? {
	val start = remember(bytes != null) { kotlin.time.TimeSource.Monotonic.markNow() to (bytes ?: 0L) }
	if (bytes == null || total == null) return null
	val elapsed = start.first.elapsedNow().inWholeMilliseconds
	val moved = bytes - start.second
	if (elapsed < 1_500 || moved <= 0) return null
	val left = (total - bytes).coerceAtLeast(0)
	return (left * elapsed / moved / 1_000).coerceAtLeast(1)
}

@Composable
private fun durationLabel(seconds: Long): String = when {
	seconds < 60 -> stringResource(Res.string.duration_seconds, seconds.toString())
	else -> stringResource(Res.string.duration_minutes, ((seconds + 30) / 60).toString())
}

@Composable
internal fun UiText.text(): String = when (this) {
	is UiText.Dynamic -> value
	is UiText.Resource -> stringResource(resource, *formatArgs.toTypedArray())
}
