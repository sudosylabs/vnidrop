package com.vnidrop.app.notifications

import com.vnidrop.app.core.CoreGateway
import com.vnidrop.app.core.CoreState
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.feedback.UiMessageController
import com.vnidrop.app.ui.state.progressForTransfer
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filterIsInstance
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.sample
import kotlinx.coroutines.launch
import kotlin.time.Duration.Companion.seconds

data class TransferSize(val fileCount: ULong, val totalBytes: ULong)

internal data class OngoingReceive(
	val transferId: ULong,
	val transferName: String?,
	val sender: String?,
	val verifiedBytes: ULong?,
	val totalBytes: ULong,
	val fraction: Float?,
)

internal fun ongoingReceive(state: CoreState): OngoingReceive? {
	val transfer = state.transfers.firstOrNull { it.direction == TransferDirection.Receive && it.status == TransferStatus.Receiving }
		?: return null
	val fraction = progressForTransfer(state.events, transfer.transferId)?.progress?.coerceIn(0f, 1f)
	val metadata = state.lastInspection?.metadata?.takeIf { it.transferId == transfer.transferId }
	val total = transfer.totalSize.takeIf { it > 0uL } ?: metadata?.totalSize ?: 0uL
	return OngoingReceive(
		transferId = transfer.transferId,
		transferName = transfer.transferName ?: metadata?.transferName,
		sender = metadata?.senderName?.takeIf(String::isNotBlank),
		verifiedBytes = fraction?.let { (total.toDouble() * it).toULong() }?.takeIf { total > 0uL },
		totalBytes = total,
		fraction = fraction,
	)
}

private val NotificationUpdateInterval = 1.seconds

/** Keeps the ongoing receive notification in step with the core, and handles its Cancel button. */
@OptIn(FlowPreview::class)
internal class OngoingTransferNotificationCoordinator(
	private val repository: CoreGateway,
	private val notifications: LocalNotificationService,
	private val messages: UiMessageController,
	scope: CoroutineScope,
	private val notificationText: NotificationTextFormatter = LocalizedNotificationTextFormatter,
) {
	init {
		scope.launch {
			// Progress events arrive many times a second; the system throttles faster notification updates anyway.
			repository.state.map(::ongoingReceive).sample(NotificationUpdateInterval).distinctUntilChanged().collect { receive ->
				notifications.showOngoingTransfer(receive?.let { notificationText.ongoingReceive(it) })
			}
		}
		scope.launch {
			notifications.actions.filterIsInstance<NotificationAction.CancelTransfer>().collect { action ->
				repository.cancel(action.transferId).fold(
					onSuccess = { repository.refresh() },
					onFailure = messages::error,
				)
			}
		}
	}
}
