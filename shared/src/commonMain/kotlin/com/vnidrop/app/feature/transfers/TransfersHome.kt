package com.vnidrop.app.feature.transfers

import com.vnidrop.app.ui.components.AndroidMenuItem
import com.vnidrop.app.ui.components.androidFilledButtonColors
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.FloatingActionButtonMenu
import androidx.compose.material3.FloatingActionButtonMenuItem
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.ToggleFloatingActionButton
import androidx.compose.material3.ToggleFloatingActionButtonDefaults.animateIcon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.traversalIndex
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.ReceiverDeliveryStatus
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.feature.receive.isTerminalReceiveHistory
import com.vnidrop.app.feature.saveddevices.SavedDeviceTransferItem
import com.vnidrop.app.ui.components.SegmentGap
import com.vnidrop.app.ui.components.SegmentHeader
import com.vnidrop.app.ui.components.segmentContainerColor
import com.vnidrop.app.ui.components.segmentShape
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.platform.PlatformBackHandler
import com.vnidrop.app.ui.state.TransferProgress
import com.vnidrop.app.ui.state.displayNameForStatus
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.state.transferSizeSummary
import com.vnidrop.app.ui.state.percentLabel
import com.vnidrop.app.ui.state.progressForTransfer
import org.jetbrains.compose.resources.pluralStringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_delete_transfer
import vnidrop.shared.generated.resources.button_details
import vnidrop.shared.generated.resources.button_more_actions
import vnidrop.shared.generated.resources.button_open_invitation
import vnidrop.shared.generated.resources.button_send_files
import vnidrop.shared.generated.resources.button_send_folder
import vnidrop.shared.generated.resources.nav_receive
import vnidrop.shared.generated.resources.progress_share_ready
import vnidrop.shared.generated.resources.progress_sending_to_count
import vnidrop.shared.generated.resources.receive_clear_history
import vnidrop.shared.generated.resources.receive_delete_history_item
import vnidrop.shared.generated.resources.receive_method_scan
import vnidrop.shared.generated.resources.receive_unknown_transfer
import vnidrop.shared.generated.resources.send_new_transfer_title
import vnidrop.shared.generated.resources.send_stop_sharing
import vnidrop.shared.generated.resources.status_received
import vnidrop.shared.generated.resources.transfer_file_count
import vnidrop.shared.generated.resources.transfer_interrupted_body
import vnidrop.shared.generated.resources.transfer_interrupted_title
import vnidrop.shared.generated.resources.transfer_nearby_device
import vnidrop.shared.generated.resources.transfer_sent_to
import vnidrop.shared.generated.resources.transfer_sent_to_count
import vnidrop.shared.generated.resources.transfer_share_title
import vnidrop.shared.generated.resources.transfers_empty_body
import vnidrop.shared.generated.resources.transfers_empty_title
import vnidrop.shared.generated.resources.transfers_section_active
import vnidrop.shared.generated.resources.transfers_section_in_progress
import vnidrop.shared.generated.resources.transfers_section_recent
import com.vnidrop.app.ui.state.sendingReceivers
import com.vnidrop.app.core.SenderProgressModel

/** One list for both directions: running transfers under "In progress", the rest under "Recent". */
@Composable
internal fun TransfersHome(
	transfers: List<Transfer>,
	events: List<CoreEventModel>,
	transferThumbnails: Map<ULong, ByteArray>,
	receiversByTransfer: Map<ULong, List<ReceiverRequestModel>>,
	listState: LazyListState,
	senderProgress: List<SenderProgressModel> = emptyList(),
	onSendFiles: () -> Unit,
	onSendFolder: () -> Unit,
	onReceive: () -> Unit,
	onScanQrCode: () -> Unit,
	onOpenInvitation: () -> Unit,
	onOpenSentTransfer: (ULong) -> Unit,
	onShareSentTransfer: (ULong) -> Unit,
	onStopSharing: (ULong) -> Unit,
	onDeleteSentTransfer: (ULong) -> Unit,
	onDeleteReceivedTransfer: (ULong) -> Unit,
	modifier: Modifier = Modifier,
	onOpenReceivedTransfer: ((ULong) -> Unit)? = null,
	activeReceiveTransferId: ULong? = null,
	onOpenReceive: () -> Unit = {},
	interruptedTransfers: List<SavedDeviceTransferItem> = emptyList(),
	onInterruptedDetails: (peerEndpointId: String) -> Unit = {},
	showActionMenu: Boolean = true,
	hero: (LazyListScope.() -> Unit)? = null,
	trailing: LazyListScope.() -> Unit = {},
) {
	val (live, recent) = transfers.partition { it.status.isLiveStatus() }
	// The Android home is task-first: what is running, then saved devices; past
	// transfers stay with each device.
	val home = hero != null
	val empty = !home && transfers.isEmpty() && interruptedTransfers.isEmpty()
	val section: LazyListScope.(List<Transfer>) -> Unit = { rows ->
		itemsIndexed(rows, key = { _, transfer -> transfer.localId }) { index, transfer ->
			val shape = segmentShape(index, rows.size)
			val rowModifier = Modifier.animateItem().padding(horizontal = 16.dp, vertical = SegmentGap / 2)
			when (transfer.direction) {
				TransferDirection.Send -> SentTransferRow(
					transfer = transfer,
					thumbnailBytes = transferThumbnails[transfer.transferId],
					receivers = receiversByTransfer[transfer.transferId].orEmpty(),
					senderProgress = senderProgress,
					events = events,
					shape = shape,
					modifier = rowModifier,
					onClick = { onOpenSentTransfer(transfer.transferId) },
					onShare = { onShareSentTransfer(transfer.transferId) },
					onStopSharing = { onStopSharing(transfer.transferId) },
					onDelete = { onDeleteSentTransfer(transfer.transferId) },
				)
				TransferDirection.Receive -> ReceivedTransferRow(
					transfer = transfer,
					progress = progressForTransfer(events, transfer.transferId),
					shape = shape,
					modifier = rowModifier,
					onOpen = when {
						transfer.transferId == activeReceiveTransferId -> onOpenReceive
						transfer.status == TransferStatus.Done && onOpenReceivedTransfer != null -> ({ onOpenReceivedTransfer(transfer.transferId) })
						else -> null
					},
					onDelete = { onDeleteReceivedTransfer(transfer.transferId) },
				)
			}
		}
	}
	Box(modifier.fillMaxSize()) {
		LazyColumn(
			state = listState,
			modifier = Modifier.fillMaxSize().testTag("transfers-list"),
			contentPadding = PaddingValues(bottom = if (empty || home) 24.dp else 112.dp),
		) {
			hero?.invoke(this)
			if (interruptedTransfers.isNotEmpty()) {
				itemsIndexed(interruptedTransfers, key = { _, item -> "interrupted-${item.id}" }) { index, transfer ->
					ConnectionLostRow(
						transfer,
						segmentShape(index, interruptedTransfers.size),
						Modifier.animateItem().padding(horizontal = 16.dp, vertical = SegmentGap / 2),
					) { onInterruptedDetails(transfer.peerEndpointId) }
				}
			}
			if (empty) {
				item(key = "empty") { TransfersEmptyState(onSendFiles, onReceive, Modifier.fillParentMaxHeight(0.8f)) }
			} else {
				if (live.isNotEmpty()) {
					item(key = "in-progress") {
						SegmentHeader(stringResource(if (home) Res.string.transfers_section_active else Res.string.transfers_section_in_progress), Modifier.animateItem())
					}
					section(live)
				}
				if (recent.isNotEmpty() && !home) {
					item(key = "recent") { SegmentHeader(stringResource(Res.string.transfers_section_recent), Modifier.animateItem()) }
					section(recent)
				}
			}
			trailing()
		}
		// The empty state carries the same actions as buttons, so the menu would only repeat them.
		if (showActionMenu && !empty && !home) {
			TransfersActionMenu(onSendFiles, onSendFolder, onScanQrCode, onOpenInvitation)
		}
	}
}

@Composable
internal fun SentTransferRow(
	transfer: Transfer,
	thumbnailBytes: ByteArray?,
	receivers: List<ReceiverRequestModel>,
	senderProgress: List<SenderProgressModel>,
	events: List<CoreEventModel>,
	shape: androidx.compose.ui.graphics.Shape,
	modifier: Modifier,
	onClick: () -> Unit,
	onShare: () -> Unit,
	onStopSharing: () -> Unit,
	onDelete: () -> Unit,
	leading: (@Composable () -> Unit)? = null,
) {
	val downloading = sendingReceivers(receivers, senderProgress)
	val progress: TransferProgress? = when (transfer.status) {
		TransferStatus.Importing -> progressForTransfer(events, transfer.transferId)
		else -> null
	}
	// A share's amount is unknown to the sender, so receivers downloading show an indeterminate bar.
	val sending = transfer.status == TransferStatus.Sharing && downloading.isNotEmpty()
	val completed = receivers.filter { it.status == ReceiverDeliveryStatus.Completed }
	val status = when (transfer.status) {
		TransferStatus.Importing -> progress?.let { stringResource(it.label) } ?: displayNameForStatus(transfer.status)
		TransferStatus.Sharing -> when {
			downloading.isNotEmpty() -> pluralStringResource(Res.plurals.progress_sending_to_count, downloading.size, downloading.size)
			completed.size == 1 -> stringResource(Res.string.transfer_sent_to, completed.single().displayName())
			completed.size > 1 -> pluralStringResource(Res.plurals.transfer_sent_to_count, completed.size, completed.size)
			else -> "${stringResource(Res.string.progress_share_ready)} · ${transferSizeSummary(transfer.fileCount, transfer.totalSize)}"
		}
		TransferStatus.Done, TransferStatus.Stopped, TransferStatus.Cancelled -> when (completed.size) {
			0 -> displayNameForStatus(transfer.status)
			1 -> stringResource(Res.string.transfer_sent_to, completed.single().displayName())
			else -> pluralStringResource(Res.plurals.transfer_sent_to_count, completed.size, completed.size)
		}
		TransferStatus.Failed, TransferStatus.Receiving -> displayNameForStatus(transfer.status)
	}
	val fraction = progress?.progress
	val actions = buildList {
		if (transfer.ticket != null && transfer.status.isLiveStatus()) add(AndroidMenuItem(stringResource(Res.string.transfer_share_title), AppIcon.Share, onClick = onShare))
		if (transfer.status == TransferStatus.Sharing) add(AndroidMenuItem(stringResource(Res.string.send_stop_sharing), AppIcon.StopCircle, destructive = true, onClick = onStopSharing))
		add(AndroidMenuItem(stringResource(Res.string.button_delete_transfer), AppIcon.Delete, destructive = true, onClick = onDelete))
	}
	AndroidTransferRow(
		transfer = transfer,
		name = transfer.transferName ?: stringResource(Res.string.send_new_transfer_title),
		status = if (fraction != null) "$status ·" else status,
		thumbnailBytes = thumbnailBytes,
		shape = shape,
		onClick = onClick,
		modifier = modifier,
		showProgress = progress != null || sending,
		progress = fraction,
		percent = fraction?.let { percentLabel(it) },
		actions = actions,
		leading = leading,
	)
}

@Composable
internal fun ReceivedTransferRow(
	transfer: Transfer,
	progress: TransferProgress?,
	shape: androidx.compose.ui.graphics.Shape,
	modifier: Modifier,
	onOpen: (() -> Unit)?,
	onDelete: () -> Unit,
	leading: (@Composable () -> Unit)? = null,
) {
	val receiving = transfer.status == TransferStatus.Receiving
	val fraction = progress?.progress.takeIf { receiving }
	val status = when {
		receiving -> progress?.let { stringResource(it.label) } ?: displayNameForStatus(transfer.status)
		transfer.status == TransferStatus.Done -> stringResource(Res.string.status_received)
		else -> displayNameForStatus(transfer.status)
	}
	AndroidTransferRow(
		transfer = transfer,
		name = transfer.transferName ?: stringResource(Res.string.receive_unknown_transfer),
		status = when {
			fraction != null -> "$status ·"
			receiving -> status
			else -> "$status · ${transferSizeSummary(transfer.fileCount, transfer.totalSize)}"
		},
		thumbnailBytes = null,
		shape = shape,
		onClick = onOpen,
		modifier = modifier,
		showProgress = receiving,
		progress = fraction,
		percent = fraction?.let { percentLabel(it) },
		actions = if (transfer.status.isTerminalReceiveHistory()) {
			listOf(AndroidMenuItem(stringResource(Res.string.receive_delete_history_item), AppIcon.Delete, destructive = true, onClick = onDelete))
		} else {
			emptyList()
		},
		leading = leading,
	)
}

@Composable
private fun ReceiverRequestModel.displayName(): String =
	receiverName ?: receiverDeviceName ?: stringResource(Res.string.transfer_nearby_device)

@Composable
private fun ConnectionLostRow(transfer: SavedDeviceTransferItem, shape: androidx.compose.ui.graphics.Shape, modifier: Modifier, onDetails: () -> Unit) {
	Surface(
		modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite }.testTag("connection-lost"),
		shape = shape,
		color = segmentContainerColor,
	) {
		Row(Modifier.padding(start = 16.dp, end = 12.dp, top = 16.dp, bottom = 8.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
			PlatformIcon(AppIcon.CloudOff, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 2.dp).size(24.dp))
			Column(Modifier.weight(1f)) {
				Text(stringResource(Res.string.transfer_interrupted_title), style = MaterialTheme.typography.bodyLarge)
				Text(
					stringResource(Res.string.transfer_interrupted_body, transfer.transferName, formatBytes(transfer.verifiedBytes), formatBytes(transfer.totalSize)),
					style = MaterialTheme.typography.bodyMedium,
					color = MaterialTheme.colorScheme.onSurfaceVariant,
				)
				TextButton(onClick = onDetails, modifier = Modifier.align(Alignment.End)) { Text(stringResource(Res.string.button_details)) }
			}
		}
	}
}

@Composable
private fun TransfersEmptyState(onSendFiles: () -> Unit, onReceive: () -> Unit, modifier: Modifier = Modifier) {
	Box(modifier.fillMaxWidth().padding(horizontal = 40.dp), contentAlignment = Alignment.Center) {
		Column(Modifier.widthIn(max = 420.dp), horizontalAlignment = Alignment.CenterHorizontally) {
			PlatformIcon(
				AppIcon.Transfers,
				contentDescription = null,
				tint = MaterialTheme.colorScheme.onSurfaceVariant,
				modifier = Modifier.size(48.dp).testTag("transfers-empty-icon"),
			)
			Text(
				stringResource(Res.string.transfers_empty_title),
				modifier = Modifier.padding(top = 16.dp).semantics { heading() },
				style = MaterialTheme.typography.titleLarge,
				textAlign = TextAlign.Center,
			)
			Text(
				stringResource(Res.string.transfers_empty_body),
				modifier = Modifier.padding(top = 8.dp),
				color = MaterialTheme.colorScheme.onSurfaceVariant,
				style = MaterialTheme.typography.bodyMedium,
				textAlign = TextAlign.Center,
			)
			Row(Modifier.padding(top = 24.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
				Button(colors = androidFilledButtonColors(), onClick = onSendFiles, contentPadding = ButtonDefaults.ButtonWithIconContentPadding) {
					PlatformIcon(AppIcon.Upload, contentDescription = null, modifier = Modifier.size(ButtonDefaults.IconSize))
					Text(stringResource(Res.string.button_send_files), Modifier.padding(start = ButtonDefaults.IconSpacing))
				}
				OutlinedButton(onClick = onReceive, contentPadding = ButtonDefaults.ButtonWithIconContentPadding) {
					PlatformIcon(AppIcon.Download, contentDescription = null, modifier = Modifier.size(ButtonDefaults.IconSize))
					Text(stringResource(Res.string.nav_receive), Modifier.padding(start = ButtonDefaults.IconSpacing))
				}
			}
		}
	}
}

/** The FAB morphs into a close button and fans out the four ways to start a transfer. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun TransfersActionMenu(
	onSendFiles: () -> Unit,
	onSendFolder: () -> Unit,
	onScanQrCode: () -> Unit,
	onOpenInvitation: () -> Unit,
) {
	var expanded by rememberSaveable { mutableStateOf(false) }
	PlatformBackHandler(expanded) { expanded = false }
	val scrim by animateColorAsState(
		if (expanded) Color.Black.copy(alpha = 0.32f) else Color.Transparent,
		MaterialTheme.motionScheme.defaultEffectsSpec(),
		label = "fab-scrim",
	)
	Box(Modifier.fillMaxSize()) {
		if (expanded) {
			Box(
				Modifier.fillMaxSize().background(scrim).clickable(
					interactionSource = remember { MutableInteractionSource() },
					indication = null,
					onClick = { expanded = false },
				),
			)
		} else if (scrim.alpha > 0f) {
			Box(Modifier.fillMaxSize().background(scrim))
		}
		val menuLabel = stringResource(Res.string.button_send_files)
		val items = listOf(
			Triple(AppIcon.Upload, stringResource(Res.string.button_send_files), onSendFiles),
			Triple(AppIcon.Folder, stringResource(Res.string.button_send_folder), onSendFolder),
			Triple(AppIcon.QrCode, stringResource(Res.string.receive_method_scan), onScanQrCode),
			Triple(AppIcon.Document, stringResource(Res.string.button_open_invitation), onOpenInvitation),
		)
		FloatingActionButtonMenu(
			expanded = expanded,
			modifier = Modifier.align(Alignment.BottomEnd).testTag("transfers-fab-menu"),
			button = {
				ToggleFloatingActionButton(
					checked = expanded,
					onCheckedChange = { expanded = it },
					modifier = Modifier.semantics {
						traversalIndex = -1f
						contentDescription = menuLabel
					}.testTag("transfers-fab"),
				) {
					PlatformIcon(
						AppIcon.Add,
						contentDescription = null,
						modifier = Modifier.animateIcon({ checkedProgress }).graphicsLayer { rotationZ = 45f * checkedProgress },
					)
				}
			},
		) {
			items.forEach { (icon, label, action) ->
				FloatingActionButtonMenuItem(
					onClick = {
						expanded = false
						action()
					},
					text = { Text(label) },
					icon = { PlatformIcon(icon, contentDescription = null) },
				)
			}
		}
	}
}

/** Top-bar actions for the Transfers destination: scan, and an overflow when it has an item. */
@Composable
internal fun TransfersTopBarActions(transfers: List<Transfer>, onScanQrCode: () -> Unit, onClearReceiveHistory: () -> Unit) {
	IconButton(onClick = onScanQrCode) {
		PlatformIcon(AppIcon.QrCode, stringResource(Res.string.receive_method_scan))
	}
	val canClearHistory = transfers.any { it.direction == TransferDirection.Receive && it.status.isTerminalReceiveHistory() }
	if (!canClearHistory) return
	var expanded by remember { mutableStateOf(false) }
	Box {
		IconButton(onClick = { expanded = true }) {
			PlatformIcon(AppIcon.MoreVertical, stringResource(Res.string.button_more_actions))
		}
		DropdownMenu(expanded, onDismissRequest = { expanded = false }) {
			DropdownMenuItem(
				text = { Text(stringResource(Res.string.receive_clear_history)) },
				onClick = {
					expanded = false
					onClearReceiveHistory()
				},
			)
		}
	}
}

/** Navigation-rail action on wide windows, where the FAB sits in the rail header. */
@Composable
internal fun TransfersRailAction(onSend: () -> Unit) {
	FloatingActionButton(
		onClick = onSend,
		containerColor = MaterialTheme.colorScheme.primaryContainer,
		contentColor = MaterialTheme.colorScheme.onPrimaryContainer,
	) {
		PlatformIcon(AppIcon.Add, stringResource(Res.string.button_send_files))
	}
}
