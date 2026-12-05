package com.vnidrop.app.feature.receive

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.feature.transfers.AndroidTransferRow
import com.vnidrop.app.core.CoreState
import com.vnidrop.app.core.FolderAccessStatus
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.isDesktop
import com.vnidrop.app.ui.components.AdaptiveDrawer
import com.vnidrop.app.ui.components.AppContextMenuItem
import com.vnidrop.app.ui.components.DestructiveQuietButton
import com.vnidrop.app.ui.components.Field
import com.vnidrop.app.ui.components.PlatformContextMenu
import com.vnidrop.app.ui.components.PrimaryButton
import com.vnidrop.app.ui.components.ProgressRow
import com.vnidrop.app.ui.components.QuietButton
import com.vnidrop.app.ui.components.SecondaryButton
import com.vnidrop.app.ui.components.emphasizedValueText
import com.vnidrop.app.ui.feedback.UiMessageController
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.navigation.LocalPageActive
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.state.displayNameForStatus
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.state.progressForTransfer
import com.vnidrop.app.ui.theme.LocalVniDropColors
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.*

/** Receive surfaces layered over the Transfers home: invitation acquisition and history deletion. */
@Composable
internal fun ReceiveOverlays(
	coreState: CoreState,
	state: ReceiveState,
	windowClass: WindowClass,
	actions: ReceiveInvitationActions,
	onDismissAcquisition: () -> Unit,
	onReceiverNameChanged: (String) -> Unit,
	onInvitationResult: (ReceiveMethod, Result<String>) -> Unit,
	onReceive: () -> Unit,
	onCancelReceive: () -> Unit = {},
	onDismissHistoryDelete: () -> Unit,
	onConfirmHistoryDelete: () -> Unit,
	messages: UiMessageController? = null,
	onHideAcquisition: () -> Unit = {},
	onClearOutcome: () -> Unit = {},
	onRetryReceive: () -> Unit = {},
	onRevealReceivedFolder: () -> Unit = {},
	onChangeReceiveFolder: (() -> Unit)? = null,
) {
	val transfers = coreState.transfers.filter { it.direction == TransferDirection.Receive }
	val native = LocalUiPlatform.current == UiPlatform.Android
	if (state.isAcquisitionOpen && LocalPageActive.current) {
		if (native) AndroidReceiveAcquisition(
			core = coreState,
			state = state,
			windowClass = windowClass,
			actions = actions,
			callbacks = ReceiveAcquisitionCallbacks(
				onDismiss = onDismissAcquisition,
				onHide = onHideAcquisition,
				onNameChanged = onReceiverNameChanged,
				onResult = onInvitationResult,
				onReceive = onReceive,
				onCancelReceive = onCancelReceive,
				onChangeFolder = onChangeReceiveFolder,
				onClearOutcome = onClearOutcome,
				onRetry = onRetryReceive,
				onRevealFolder = onRevealReceivedFolder,
			),
			messages = messages,
		)
		else AdaptiveDrawer(windowClass, onDismissAcquisition) {
			val outcome = state.outcome
			if (outcome != null) {
				ReceiveOutcomePanel(outcome, onDismissAcquisition, onRetryReceive, onClearOutcome)
			} else if (state.ticket.isBlank()) {
				ReceiveMethodPanel(
					actions = actions,
					onResult = onInvitationResult,
				)
			} else {
				InvitationReviewPanel(
					state = state,
					coreInitialized = coreState.isInitialized,
					events = coreState.events,
					onReceiverNameChanged = onReceiverNameChanged,
					onReceive = onReceive,
					onCancelReceive = onCancelReceive,
				)
			}
		}
	}

	state.historyDeleteTarget?.takeIf { LocalPageActive.current }?.let { target ->
		val transferName = (target as? ReceiveHistoryDeleteTarget.Transfer)?.let { selected ->
			transfers.firstOrNull { it.transferId == selected.transferId }?.transferName
		}
		if (native) AlertDialog(
			onDismissRequest = onDismissHistoryDelete,
			title = { Text(stringResource(if (target == ReceiveHistoryDeleteTarget.All) Res.string.receive_clear_history_title else Res.string.receive_delete_history_title)) },
			text = {
				if (target == ReceiveHistoryDeleteTarget.All) Text(stringResource(Res.string.receive_clear_history_description))
				else {
					val name = transferName ?: stringResource(Res.string.receive_unknown_transfer)
					Text(emphasizedValueText(stringResource(Res.string.receive_delete_history_description, name), name))
				}
			},
			confirmButton = { DestructiveQuietButton(stringResource(Res.string.button_delete_transfer), onConfirmHistoryDelete, enabled = !state.isDeletingHistory) },
			dismissButton = { TextButton(onClick = onDismissHistoryDelete, enabled = !state.isDeletingHistory) { Text(stringResource(Res.string.button_cancel)) } },
		) else AdaptiveDrawer(windowClass, onDismissHistoryDelete, dialogMaxWidth = 440.dp) {
			ReceiveHistoryDeletePanel(
				clearAll = target == ReceiveHistoryDeleteTarget.All,
				transferName = transferName,
				isDeleting = state.isDeletingHistory,
				onCancel = onDismissHistoryDelete,
				onConfirm = onConfirmHistoryDelete,
			)
		}
	}
}

@Composable
private fun ReceiveMethodPanel(
	actions: ReceiveInvitationActions,
	onResult: (ReceiveMethod, Result<String>) -> Unit,
) {
	Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
		Text(stringResource(Res.string.receive_choose_method_title), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
		Text(stringResource(Res.string.receive_choose_method_body), color = LocalVniDropColors.current.foregroundLighter)
		ReceiveMethodRow(
			AppIcon.File, stringResource(Res.string.receive_method_file), stringResource(Res.string.receive_method_file_description),
			actions.fileAvailability,
		) { actions.pickInvitation { onResult(ReceiveMethod.InvitationFile, it) } }
		if (actions.qrAvailability != ReceiveMethodAvailability.Hidden) ReceiveMethodRow(
			AppIcon.Scan, stringResource(Res.string.receive_method_scan), stringResource(Res.string.receive_method_scan_description),
			actions.qrAvailability,
		) { actions.scanQrCode { onResult(ReceiveMethod.QrCode, it) } }
	}
}

@Composable
private fun ReceiveMethodRow(icon: AppIcon, title: String, description: String, availability: ReceiveMethodAvailability, onClick: () -> Unit) {
	val enabled = availability == ReceiveMethodAvailability.Available
	Surface(
		modifier = Modifier.fillMaxWidth().clickable(enabled = enabled, onClick = onClick),
		shape = RoundedCornerShape(14.dp),
		color = LocalVniDropColors.current.backgroundSurface200,
	) {
		Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
			PlatformIcon(icon, null, tint = if (enabled) LocalVniDropColors.current.brandLink else LocalVniDropColors.current.foregroundLighter, modifier = Modifier.size(24.dp))
			Spacer(Modifier.width(14.dp))
			Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
				Text(title, fontWeight = FontWeight.SemiBold)
				Text(description, color = LocalVniDropColors.current.foregroundLighter, style = MaterialTheme.typography.bodySmall)
			}
			if (availability == ReceiveMethodAvailability.Unavailable) Text(stringResource(Res.string.value_unavailable), color = LocalVniDropColors.current.foregroundLighter, style = MaterialTheme.typography.labelSmall)
		}
	}
}

@Composable
private fun InvitationReviewPanel(
	state: ReceiveState,
	coreInitialized: Boolean,
	events: List<com.vnidrop.app.core.CoreEventModel>,
	onReceiverNameChanged: (String) -> Unit,
	onReceive: () -> Unit,
	onCancelReceive: () -> Unit,
) {
	Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 14.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
		Text(stringResource(Res.string.receive_review_title), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
		if (state.isInspecting) Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
		state.inspection?.let { inspection ->
			val metadata = inspection.metadata
			Surface(shape = RoundedCornerShape(14.dp), color = LocalVniDropColors.current.backgroundSurface200) {
				Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
					Text(metadata.transferName, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
					Text("${metadata.fileCount} ${stringResource(Res.string.metadata_files).lowercase()} · ${formatBytes(metadata.totalSize)}", color = LocalVniDropColors.current.foregroundLighter)
				}
			}
			Field(state.receiverName, onReceiverNameChanged, stringResource(Res.string.field_receiver_name))
			Text(
				state.receiveFolder?.displayName ?: stringResource(Res.string.value_unavailable),
				color = if (state.folderAccessStatus == FolderAccessStatus.Writable) LocalVniDropColors.current.foregroundLight else LocalVniDropColors.current.destructiveDefault,
				style = MaterialTheme.typography.bodySmall,
			)
			if (state.isReceiving) {
				val progressId = state.activeReceiveTransferId
					?: events.firstOrNull { it.direction == "receive" && it.transferId != null }?.transferId
				val progress = progressId?.let { progressForTransfer(events, it) }
				ProgressRow(
					label = progress?.label ?: Res.string.progress_receiving,
					progress = progress?.progress,
					detail = progress?.detail,
				)
				SecondaryButton(
					stringResource(Res.string.button_cancel_receive),
					onClick = onCancelReceive,
					modifier = Modifier.fillMaxWidth(),
				)
			} else {
				PrimaryButton(
					stringResource(Res.string.button_receive),
					onClick = onReceive,
					modifier = Modifier.fillMaxWidth(),
					enabled = state.canReceive(coreInitialized),
				)
			}
			state.lastReceiveError?.let { error ->
				Text(
					error.text(),
					color = LocalVniDropColors.current.destructiveDefault,
					style = MaterialTheme.typography.bodySmall,
				)
			}
		}
	}
}

@Composable
private fun ReceiveOutcomePanel(outcome: ReceiveOutcome, onClose: () -> Unit, onRetry: () -> Unit, onChooseAgain: () -> Unit) {
	Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 14.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
		val title = when (outcome) {
			is ReceiveOutcome.Received -> Res.string.receive_completed
			is ReceiveOutcome.DownloadFailed -> Res.string.notifications_receive_failed_title
			is ReceiveOutcome.InvitationUnusable -> Res.string.receive_invitation_unusable_title
		}
		Text(stringResource(title), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
		when (outcome) {
			is ReceiveOutcome.Received -> Text(stringResource(Res.string.receive_saved_to, outcome.folder.displayName), color = LocalVniDropColors.current.foregroundLighter)
			is ReceiveOutcome.DownloadFailed -> Text(outcome.message.text(), color = LocalVniDropColors.current.destructiveDefault)
			is ReceiveOutcome.InvitationUnusable -> Text(outcome.message.text(), color = LocalVniDropColors.current.destructiveDefault)
		}
		Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
			SecondaryButton(stringResource(Res.string.button_close), onClick = onClose)
			when (outcome) {
				is ReceiveOutcome.Received -> Unit
				is ReceiveOutcome.DownloadFailed -> if (outcome.canRetry) PrimaryButton(stringResource(Res.string.button_retry), onClick = onRetry)
				is ReceiveOutcome.InvitationUnusable -> PrimaryButton(stringResource(Res.string.button_retry), onClick = onChooseAgain)
			}
		}
	}
}

@Composable
internal fun ReceiveTransferRow(
	transfer: Transfer,
	progress: com.vnidrop.app.ui.state.TransferProgress?,
	onDelete: () -> Unit,
	onOpen: (() -> Unit)? = null,
) {
	val terminal = transfer.status.isTerminalReceiveHistory()
	if (LocalUiPlatform.current == UiPlatform.Android) {
		var expanded by remember { mutableStateOf(false) }
		AndroidTransferRow(
			transfer = transfer,
			name = transfer.transferName ?: stringResource(Res.string.receive_unknown_transfer),
			progress = progress.takeIf { transfer.status == TransferStatus.Receiving },
			onClick = onOpen,
			trailing = if (terminal) ({ Box {
				IconButton(onClick = { expanded = true }) { PlatformIcon(AppIcon.MoreVertical, stringResource(Res.string.button_more_actions)) }
				DropdownMenu(expanded, onDismissRequest = { expanded = false }) {
					DropdownMenuItem(text = { Text(stringResource(Res.string.receive_delete_history_item)) }, onClick = { expanded = false; onDelete() })
				}
			} }) else null,
		)
		return
	}
	val usesDesktopMenu = LocalUiPlatform.current.isDesktop
	val contextMenuItems = if (usesDesktopMenu && terminal) {
		listOf(AppContextMenuItem(stringResource(Res.string.receive_delete_history_item), onDelete))
	} else {
		emptyList()
	}
	PlatformContextMenu(contextMenuItems) {
		Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(14.dp), color = LocalVniDropColors.current.backgroundSurface200) {
			Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
			Box(Modifier.size(44.dp).background(LocalVniDropColors.current.backgroundSurface300, RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
				PlatformIcon(AppIcon.File, null, tint = LocalVniDropColors.current.foregroundLighter)
			}
			Spacer(Modifier.width(12.dp))
			Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
				Text(transfer.transferName ?: stringResource(Res.string.receive_unknown_transfer), fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
				Text("${formatBytes(transfer.totalSize)} · ${displayNameForStatus(transfer.status)}", color = LocalVniDropColors.current.foregroundLighter, style = MaterialTheme.typography.bodySmall)
				if (transfer.status == TransferStatus.Receiving && progress != null) {
					ProgressRow(label = progress.label, progress = progress.progress, detail = progress.detail)
				}
			}
			if (terminal && !usesDesktopMenu) {
				IconButton(onClick = onDelete) {
					PlatformIcon(AppIcon.Delete, stringResource(Res.string.receive_delete_history_item), tint = LocalVniDropColors.current.destructiveDefault)
				}
			}
			}
		}
	}
}

@Composable
private fun ReceiveHistoryDeletePanel(
	clearAll: Boolean,
	transferName: String?,
	isDeleting: Boolean,
	onCancel: () -> Unit,
	onConfirm: () -> Unit,
) {
	Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 14.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
		Text(
			stringResource(if (clearAll) Res.string.receive_clear_history_title else Res.string.receive_delete_history_title),
			style = MaterialTheme.typography.titleLarge,
			fontWeight = FontWeight.Bold,
		)
		if (clearAll) {
			Text(
				stringResource(Res.string.receive_clear_history_description),
				color = LocalVniDropColors.current.foregroundLighter,
			)
		} else {
			val name = transferName ?: stringResource(Res.string.receive_unknown_transfer)
			Text(
				emphasizedValueText(stringResource(Res.string.receive_delete_history_description, name), name),
				color = LocalVniDropColors.current.foregroundLighter,
			)
		}
		Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End)) {
			QuietButton(stringResource(Res.string.button_cancel), onClick = onCancel, enabled = !isDeleting)
			DestructiveQuietButton(
				if (isDeleting) stringResource(Res.string.transfer_deleting)
				else stringResource(if (clearAll) Res.string.receive_clear_history else Res.string.button_delete_transfer),
				onClick = onConfirm,
				enabled = !isDeleting,
			)
		}
	}
}
