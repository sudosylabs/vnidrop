package com.vnidrop.app.feature.transfers

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.SenderProgressModel
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.components.AndroidEmptyState
import com.vnidrop.app.ui.components.SegmentGap
import com.vnidrop.app.ui.components.segmentShape
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.progressForTransfer
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.android_history_empty_body
import vnidrop.shared.generated.resources.android_history_empty_title
import vnidrop.shared.generated.resources.android_history_footer

/** Invitation transfers in both directions that can no longer change, newest first: History on every platform. */
internal fun transferHistory(transfers: List<Transfer>): List<Transfer> =
	transfers.filterNot { it.status.isLiveStatus() }.sortedByDescending { it.updatedAt }

/**
 * Android History, behind the clock on Home. Rows are Home's own rows led by the direction arrow, so a
 * tap and a long press do what they do on Home: a sent transfer opens its page, a received one its files.
 */
@Composable
internal fun AndroidHistory(
	transfers: List<Transfer>,
	events: List<CoreEventModel>,
	transferThumbnails: Map<ULong, ByteArray>,
	receiversByTransfer: Map<ULong, List<ReceiverRequestModel>>,
	senderProgress: List<SenderProgressModel>,
	onOpenSentTransfer: (ULong) -> Unit,
	onDeleteSentTransfer: (ULong) -> Unit,
	onDeleteReceivedTransfer: (ULong) -> Unit,
	onOpenReceivedTransfer: ((ULong) -> Unit)?,
	modifier: Modifier = Modifier,
) {
	val rows = transferHistory(transfers)
	LazyColumn(modifier.fillMaxSize().testTag("history-list"), contentPadding = PaddingValues(top = 8.dp, bottom = 24.dp)) {
		if (rows.isEmpty()) {
			item(key = "empty") {
				AndroidEmptyState(
					AppIcon.History,
					stringResource(Res.string.android_history_empty_title),
					stringResource(Res.string.android_history_empty_body),
				)
			}
			return@LazyColumn
		}
		itemsIndexed(rows, key = { _, transfer -> transfer.localId }) { index, transfer ->
			val shape = segmentShape(index, rows.size)
			val rowModifier = Modifier.animateItem().padding(horizontal = 16.dp, vertical = SegmentGap / 2)
			val arrow: @Composable () -> Unit = { DirectionArrow(transfer) }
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
					// History lists no live share, so these two never appear in its menu.
					onShare = {},
					onStopSharing = {},
					onDelete = { onDeleteSentTransfer(transfer.transferId) },
					leading = arrow,
				)
				TransferDirection.Receive -> ReceivedTransferRow(
					transfer = transfer,
					progress = progressForTransfer(events, transfer.transferId),
					shape = shape,
					modifier = rowModifier,
					onOpen = onOpenReceivedTransfer?.takeIf { transfer.status == TransferStatus.Done }?.let { open -> { open(transfer.transferId) } },
					onDelete = { onDeleteReceivedTransfer(transfer.transferId) },
					leading = arrow,
				)
			}
		}
		item(key = "footer") {
			Text(
				stringResource(Res.string.android_history_footer),
				Modifier.animateItem().padding(horizontal = 32.dp, vertical = 12.dp),
				style = MaterialTheme.typography.bodySmall,
				color = MaterialTheme.colorScheme.onSurfaceVariant,
			)
		}
	}
}

/** Up for sent, down for received, red when the transfer failed, as History shows on iPhone and Mac. */
@Composable
private fun DirectionArrow(transfer: Transfer) {
	PlatformIcon(
		if (transfer.direction == TransferDirection.Send) AppIcon.ArrowUp else AppIcon.ArrowDown,
		contentDescription = null,
		tint = if (transfer.status == TransferStatus.Failed) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
		modifier = Modifier.size(20.dp),
	)
}
