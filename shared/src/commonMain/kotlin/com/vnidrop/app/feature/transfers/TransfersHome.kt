package com.vnidrop.app.feature.transfers

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import vnidrop.shared.generated.resources.transfer_interrupted_title
import vnidrop.shared.generated.resources.transfer_interrupted_body
import vnidrop.shared.generated.resources.button_details
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.components.tonalColors
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.feature.saveddevices.SavedDeviceTransferItem
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.material3.TextButton
import androidx.compose.material3.Surface
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.feature.receive.ReceiveTransferRow
import com.vnidrop.app.feature.receive.isTerminalReceiveHistory
import com.vnidrop.app.feature.send.SendTransferRow
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.progressForTransfer
import com.vnidrop.app.ui.theme.LocalVniDropColors
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_more_actions
import vnidrop.shared.generated.resources.button_send_files
import vnidrop.shared.generated.resources.linux_empty_body
import vnidrop.shared.generated.resources.nav_receive
import vnidrop.shared.generated.resources.nav_send
import vnidrop.shared.generated.resources.receive_clear_history
import vnidrop.shared.generated.resources.transfers_empty_step_approve
import vnidrop.shared.generated.resources.transfers_empty_step_choose
import vnidrop.shared.generated.resources.transfers_empty_step_share
import vnidrop.shared.generated.resources.transfers_empty_title
import vnidrop.shared.generated.resources.transfers_section_earlier
import vnidrop.shared.generated.resources.transfers_section_now

/** One list for both directions: live transfers under "Now", everything else under "Earlier". */
@Composable
internal fun TransfersHome(
	transfers: List<Transfer>,
	events: List<CoreEventModel>,
	transferThumbnails: Map<ULong, ByteArray>,
	receiversByTransfer: Map<ULong, List<ReceiverRequestModel>>,
	listState: LazyListState,
	onSend: () -> Unit,
	onReceive: () -> Unit,
	onOpenSentTransfer: (ULong) -> Unit,
	onShareSentTransfer: (ULong) -> Unit,
	onStopSharing: (ULong) -> Unit,
	onDeleteSentTransfer: (ULong) -> Unit,
	onDeleteReceivedTransfer: (ULong) -> Unit,
	modifier: Modifier = Modifier,
	activeReceiveTransferId: ULong? = null,
	onOpenReceive: () -> Unit = {},
	interruptedTransfers: List<SavedDeviceTransferItem> = emptyList(),
	onInterruptedDetails: (peerEndpointId: String) -> Unit = {},
) {
	val (live, earlier) = transfers.partition { it.status.isLiveStatus() }
	val row: LazyListScope.(List<Transfer>) -> Unit = { section ->
		items(section, key = Transfer::localId) { transfer ->
			when (transfer.direction) {
				TransferDirection.Send -> SendTransferRow(
					transfer = transfer,
					thumbnailBytes = transferThumbnails[transfer.transferId],
					receivers = receiversByTransfer[transfer.transferId].orEmpty(),
					events = events,
					onClick = { onOpenSentTransfer(transfer.transferId) },
					onShare = { onShareSentTransfer(transfer.transferId) },
					onStopSharing = { onStopSharing(transfer.transferId) },
					onDelete = { onDeleteSentTransfer(transfer.transferId) },
				)
				TransferDirection.Receive -> ReceiveTransferRow(
					transfer = transfer,
					progress = progressForTransfer(events, transfer.transferId),
					onDelete = { onDeleteReceivedTransfer(transfer.transferId) },
					onOpen = onOpenReceive.takeIf { transfer.transferId == activeReceiveTransferId },
				)
			}
		}
	}
	LazyColumn(
		state = listState,
		modifier = modifier.fillMaxSize().testTag("transfers-list"),
		contentPadding = PaddingValues(bottom = 24.dp),
	) {
		item(key = "actions") { SendReceiveButtons(onSend, onReceive) }
		items(interruptedTransfers, key = { "interrupted-${it.id}" }) { transfer ->
			ConnectionLostCard(transfer) { onInterruptedDetails(transfer.peerEndpointId) }
		}
		if (transfers.isEmpty()) {
			item(key = "empty") { TransfersEmptyState(Modifier.fillParentMaxHeight(0.8f)) }
		} else {
			if (live.isNotEmpty()) {
				item(key = "now") { SectionHeader(Res.string.transfers_section_now) }
				row(live)
			}
			if (earlier.isNotEmpty()) {
				item(key = "earlier") { SectionHeader(Res.string.transfers_section_earlier) }
				row(earlier)
			}
		}
	}
}

@Composable
private fun SendReceiveButtons(onSend: () -> Unit, onReceive: () -> Unit) {
	// A connected pair: the outer corners are fully rounded, the inner ones tight.
	val outer = 28.dp
	val inner = 8.dp
	Row(
		Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
		horizontalArrangement = Arrangement.spacedBy(4.dp),
	) {
		Button(
			onClick = onSend,
			modifier = Modifier.weight(1f).heightIn(min = 56.dp),
			shape = RoundedCornerShape(topStart = outer, bottomStart = outer, topEnd = inner, bottomEnd = inner),
		) {
			PlatformIcon(AppIcon.Send, contentDescription = null, modifier = Modifier.size(ButtonDefaults.IconSize))
			Text(stringResource(Res.string.nav_send), Modifier.padding(start = ButtonDefaults.IconSpacing), style = MaterialTheme.typography.titleMedium)
		}
		FilledTonalButton(
			onClick = onReceive,
			modifier = Modifier.weight(1f).heightIn(min = 56.dp),
			shape = RoundedCornerShape(topStart = inner, bottomStart = inner, topEnd = outer, bottomEnd = outer),
		) {
			PlatformIcon(AppIcon.Download, contentDescription = null, modifier = Modifier.size(ButtonDefaults.IconSize))
			Text(stringResource(Res.string.nav_receive), Modifier.padding(start = ButtonDefaults.IconSpacing), style = MaterialTheme.typography.titleMedium)
		}
	}
}

@Composable
private fun ConnectionLostCard(transfer: SavedDeviceTransferItem, onDetails: () -> Unit) {
	val (background, accent) = PillTone.Warning.tonalColors()
	Surface(
		Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp).semantics { liveRegion = LiveRegionMode.Polite }.testTag("connection-lost"),
		shape = RoundedCornerShape(16.dp),
		color = background,
		contentColor = MaterialTheme.colorScheme.onSurface,
	) {
		Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
			PlatformIcon(AppIcon.CloudOff, contentDescription = null, tint = accent, modifier = Modifier.size(24.dp))
			Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
				Text(stringResource(Res.string.transfer_interrupted_title), style = MaterialTheme.typography.titleSmall)
				Text(
					stringResource(Res.string.transfer_interrupted_body, transfer.transferName, formatBytes(transfer.verifiedBytes), formatBytes(transfer.totalSize)),
					style = MaterialTheme.typography.bodyMedium,
				)
				TextButton(
					onClick = onDetails,
					modifier = Modifier.align(Alignment.End),
					colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.onSurface),
				) { Text(stringResource(Res.string.button_details)) }
			}
		}
	}
}

@Composable
internal fun SectionHeader(label: StringResource) {
	Text(
		stringResource(label),
		modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 20.dp, bottom = 4.dp).semantics { heading() },
		style = MaterialTheme.typography.titleSmall,
		color = MaterialTheme.colorScheme.primary,
	)
}

@Composable
private fun TransfersEmptyState(modifier: Modifier = Modifier) {
	val colors = LocalVniDropColors.current
	Box(modifier.fillMaxWidth().padding(horizontal = 40.dp), contentAlignment = Alignment.Center) {
		Column(
			Modifier.widthIn(max = 420.dp),
			horizontalAlignment = Alignment.CenterHorizontally,
			verticalArrangement = Arrangement.spacedBy(16.dp),
		) {
			Box(
				Modifier.size(96.dp).background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(32.dp)),
				contentAlignment = Alignment.Center,
			) {
				PlatformIcon(
					AppIcon.Transfers,
					contentDescription = null,
					tint = MaterialTheme.colorScheme.onPrimaryContainer,
					modifier = Modifier.size(44.dp).testTag("transfers-empty-icon"),
				)
			}
			Text(
				stringResource(Res.string.transfers_empty_title),
				modifier = Modifier.semantics { heading() },
				style = MaterialTheme.typography.titleLarge,
				textAlign = TextAlign.Center,
			)
			Text(
				stringResource(Res.string.linux_empty_body),
				color = colors.foregroundLight,
				style = MaterialTheme.typography.bodyMedium,
				textAlign = TextAlign.Center,
			)
			Column(Modifier.fillMaxWidth().padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
				listOf(
					Res.string.transfers_empty_step_choose,
					Res.string.transfers_empty_step_share,
					Res.string.transfers_empty_step_approve,
				).forEachIndexed { index, step ->
					Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
						Box(
							Modifier.size(24.dp).background(MaterialTheme.colorScheme.secondaryContainer, RoundedCornerShape(8.dp)),
							contentAlignment = Alignment.Center,
						) {
							Text(
								"${index + 1}",
								color = MaterialTheme.colorScheme.onSecondaryContainer,
								style = MaterialTheme.typography.labelMedium,
							)
						}
						Text(stringResource(step), style = MaterialTheme.typography.bodyMedium)
					}
				}
			}
		}
	}
}

/** Top-bar overflow for the Transfers destination; hidden when it would be empty. */
@Composable
internal fun TransfersTopBarActions(transfers: List<Transfer>, onClearReceiveHistory: () -> Unit) {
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

/** Navigation-rail action on wide windows; compact windows use the Send button on the home list. */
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
