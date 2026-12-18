package com.vnidrop.app.feature.send

import vnidrop.shared.generated.resources.approval_nearby_device
import vnidrop.shared.generated.resources.windows_stop_sharing_body
import vnidrop.shared.generated.resources.windows_stop_sharing_impact
import vnidrop.shared.generated.resources.android_keep_sharing
import vnidrop.shared.generated.resources.android_stop_sharing_title
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.feature.transfers.LocalTransferTransition
import com.vnidrop.app.feature.transfers.TransferTransitionScopes
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.core.CoreState
import com.vnidrop.app.core.ReceiverDeliveryStatus
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.components.AdaptiveDrawer
import com.vnidrop.app.ui.components.DestructiveQuietButton
import com.vnidrop.app.ui.navigation.LocalPageActive
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.platform.PlatformBackHandler
import com.vnidrop.app.ui.state.WindowClass
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.*

@OptIn(ExperimentalSharedTransitionApi::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun SendScreen(
	coreState: CoreState,
	state: SendState,
	windowClass: WindowClass,
	shareActions: TransferShareActions = UnavailableTransferShareActions,
	home: @Composable (LazyListState) -> Unit,
	onStopSharing: (ULong) -> Unit = {},
	onDismissStopSharing: () -> Unit = {},
	onConfirmStopSharing: () -> Unit = {},
	onCloseTransferDetails: () -> Unit,
	onCopyTicket: (String) -> Unit,
	onActivity: () -> Unit = {},
	onReceivers: () -> Unit = {},
	onShare: () -> Unit = {},
	onCloseDetailPanel: () -> Unit = {},
	onInvitationResult: (InvitationAction, Result<Unit>) -> Unit = { _, _ -> },
	onRequestDelete: () -> Unit = {},
	onDismissDelete: () -> Unit = {},
	onConfirmDelete: () -> Unit = {},
	onAccessPolicyChange: (ULong, ShareAccessPolicy) -> Unit = { _, _ -> },
) {
	val outgoingTransfers = coreState.transfers.filter { it.direction == TransferDirection.Send }
	val selectedTransfer = state.selectedTransferId?.let { id -> outgoingTransfers.firstOrNull { it.transferId == id } }
	val deleteTarget = state.deleteTargetTransferId?.let { id -> outgoingTransfers.firstOrNull { it.transferId == id } }
	val qrCache = remember { mutableStateMapOf<String, ImageBitmap>() }
	LaunchedEffect(outgoingTransfers.mapNotNull { it.ticket }) {
		qrCache.keys.retainAll(outgoingTransfers.mapNotNull { it.ticket }.toSet())
	}

	val android = LocalUiPlatform.current == UiPlatform.Android
	val canShowDetailPanel = selectedTransfer != null && when (state.detailPanel) {
		TransferDetailPanel.Share -> selectedTransfer.status in setOf(TransferStatus.Importing, TransferStatus.Sharing)
		TransferDetailPanel.Activity, TransferDetailPanel.Receivers -> true
		null -> false
	}
	val stopTarget = state.stopTargetTransferId?.let { id -> outgoingTransfers.firstOrNull { it.transferId == id } }

	// Hoisted so returning from details restores the home list position.
	val homeListState = rememberLazyListState()
	if (android) {
		val effects = MaterialTheme.motionScheme.defaultEffectsSpec<Float>()
		SharedTransitionLayout(Modifier.fillMaxSize()) {
			AnimatedContent(
				targetState = selectedTransfer?.transferId,
				modifier = Modifier.fillMaxSize(),
				transitionSpec = { fadeIn(effects) togetherWith fadeOut(effects) },
			) { transferId ->
				CompositionLocalProvider(LocalTransferTransition provides TransferTransitionScopes(this@SharedTransitionLayout, this)) {
					val transfer = transferId?.let { id -> outgoingTransfers.firstOrNull { it.transferId == id } }
					if (transfer != null) {
						AndroidTransferDetails(
							transfer = transfer,
							events = coreState.events,
							senderProgress = coreState.senderProgress,
							receivers = state.receiverHistory,
							loadingReceivers = state.isLoadingReceivers,
							shareActions = shareActions,
							qrBitmap = transfer.ticket?.let(qrCache::get),
							onQrRendered = { ticket, bitmap -> qrCache[ticket] = bitmap },
							onInvitationResult = onInvitationResult,
							onBack = onCloseTransferDetails,
							onStopSharing = { onStopSharing(transfer.transferId) },
							onDelete = onRequestDelete,
							onAccessPolicyChange = { onAccessPolicyChange(transfer.transferId, it) },
						)
					} else {
						home(homeListState)
					}
				}
			}
		}
	} else {
		Box(Modifier.fillMaxSize()) {
			if (selectedTransfer != null) {
				TransferDetails(
					transfer = selectedTransfer,
					events = coreState.events,
					pendingReceivers = state.receiverHistory.count {
						it.status == ReceiverDeliveryStatus.Requested || it.status == ReceiverDeliveryStatus.Accepted
					},
					completedReceivers = state.receiverHistory.count { it.status == ReceiverDeliveryStatus.Completed },
					receivers = state.receiverHistory,
					loadingReceivers = state.isLoadingReceivers,
					onBack = onCloseTransferDetails,
					onActivity = onActivity,
					onReceivers = onReceivers,
					onShare = onShare,
					onStopSharing = { onStopSharing(selectedTransfer.transferId) },
					onDelete = onRequestDelete,
				)
			} else {
				home(homeListState)
			}
		}
	}

	PlatformBackHandler(
		selectedTransfer != null && (android || !canShowDetailPanel) &&
			!(deleteTarget != null && state.isDeleteConfirmationOpen) && stopTarget == null,
		onCloseTransferDetails,
	)
	if (LocalPageActive.current && selectedTransfer != null && state.detailPanel != null && canShowDetailPanel && !android) {
		AdaptiveDrawer(windowClass = windowClass, onDismissRequest = onCloseDetailPanel) {
			when (state.detailPanel) {
				TransferDetailPanel.Activity -> TransferActivityPanel(coreState.events, selectedTransfer.transferId)
				TransferDetailPanel.Receivers -> ReceiverHistoryPanel(
					receivers = state.receiverHistory,
					loading = state.isLoadingReceivers,
					senderProgress = coreState.senderProgress,
				)
				TransferDetailPanel.Share -> TransferSharePanel(
					selectedTransfer,
					shareActions,
					qrBitmap = selectedTransfer.ticket?.let(qrCache::get),
					onQrRendered = { ticket, bitmap -> qrCache[ticket] = bitmap },
					onResult = onInvitationResult,
				)
			}
		}
	}

	if (LocalPageActive.current && deleteTarget != null && state.isDeleteConfirmationOpen) {
		if (LocalUiPlatform.current == UiPlatform.Android) {
			AlertDialog(
				onDismissRequest = onDismissDelete,
				title = { Text(stringResource(Res.string.transfer_delete_title)) },
				text = { Text(stringResource(Res.string.transfer_delete_description, deleteTarget.transferName ?: stringResource(Res.string.send_new_transfer_title))) },
				confirmButton = { DestructiveQuietButton(stringResource(if (state.isDeleting) Res.string.transfer_deleting else Res.string.button_delete_transfer), onConfirmDelete, enabled = !state.isDeleting) },
				dismissButton = { TextButton(onClick = onDismissDelete, enabled = !state.isDeleting) { Text(stringResource(Res.string.button_cancel)) } },
			)
		} else AdaptiveDrawer(windowClass = windowClass, onDismissRequest = onDismissDelete, dialogMaxWidth = 440.dp) {
			DeleteTransferPanel(
				transferName = deleteTarget.transferName,
				isDeleting = state.isDeleting,
				onCancel = onDismissDelete,
				onConfirm = onConfirmDelete,
			)
		}
	}

	if (LocalPageActive.current && stopTarget != null) {
		if (LocalUiPlatform.current == UiPlatform.Android) {
			val receiving = state.receiversByTransfer[stopTarget.transferId].orEmpty().firstOrNull { it.status == ReceiverDeliveryStatus.Accepted }
			val receiver = receiving?.let { it.receiverName ?: it.receiverDeviceName ?: stringResource(Res.string.approval_nearby_device) }
			AlertDialog(
				onDismissRequest = onDismissStopSharing,
				title = { Text(stringResource(Res.string.android_stop_sharing_title)) },
				text = {
					Text(receiver?.let { stringResource(Res.string.windows_stop_sharing_impact, it) } ?: stringResource(Res.string.windows_stop_sharing_body))
				},
				confirmButton = { TextButton(onClick = onConfirmStopSharing, modifier = Modifier.testTag("confirm-stop-sharing")) { Text(stringResource(Res.string.send_stop_sharing)) } },
				dismissButton = { TextButton(onClick = onDismissStopSharing) { Text(stringResource(Res.string.android_keep_sharing)) } },
			)
		} else AlertDialog(
			onDismissRequest = onDismissStopSharing,
			title = { Text(stringResource(Res.string.send_stop_sharing_title)) },
			text = { Text(stringResource(Res.string.send_stop_sharing_description)) },
			confirmButton = { DestructiveQuietButton(stringResource(Res.string.send_stop_sharing), onConfirmStopSharing, modifier = Modifier.testTag("confirm-stop-sharing")) },
			dismissButton = { TextButton(onClick = onDismissStopSharing) { Text(stringResource(Res.string.button_cancel)) } },
		)
	}
}
