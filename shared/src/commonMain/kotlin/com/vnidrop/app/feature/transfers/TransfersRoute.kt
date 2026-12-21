package com.vnidrop.app.feature.transfers

import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.vnidrop.app.core.SavedDeviceModel
import com.vnidrop.app.feature.saveddevices.SavedDeviceTransferItem
import com.vnidrop.app.feature.receive.ReceiveMethod
import com.vnidrop.app.feature.receive.ReceiveOverlays
import com.vnidrop.app.feature.receive.ReceiveViewModel
import com.vnidrop.app.feature.receive.rememberReceiveInvitationActions
import com.vnidrop.app.feature.send.SendEffect
import com.vnidrop.app.feature.send.SendScreen
import com.vnidrop.app.feature.send.SendViewModel
import com.vnidrop.app.feature.send.TransferDraftCreation
import com.vnidrop.app.feature.send.TransferDraftHost
import com.vnidrop.app.feature.send.TransferDraftViewModel
import com.vnidrop.app.feature.send.rememberTransferShareActions
import com.vnidrop.app.ui.feedback.UiMessageController
import com.vnidrop.app.ui.state.WindowClass

@Composable
internal fun TransfersRoute(
	sendViewModel: SendViewModel,
	draftViewModel: TransferDraftViewModel,
	receiveViewModel: ReceiveViewModel,
	defaultSenderName: String,
	windowClass: WindowClass,
	messages: UiMessageController,
	onChangeReceiveFolder: (() -> Unit)?,
	interruptedTransfers: List<SavedDeviceTransferItem>,
	onInterruptedDetails: (String) -> Unit,
	onTransferCreated: (TransferDraftCreation) -> Unit,
	homeTrailing: (LazyListScope.() -> Unit)? = null,
	showHistory: Boolean = false,
) {
	val sendState by sendViewModel.state.collectAsStateWithLifecycle()
	val coreState by sendViewModel.coreState.collectAsStateWithLifecycle()
	val receiveState by receiveViewModel.state.collectAsStateWithLifecycle()
	val clipboard = LocalClipboardManager.current
	val shareActions = rememberTransferShareActions()
	val invitationActions = rememberReceiveInvitationActions()
	DisposableEffect(invitationActions) { onDispose(invitationActions::cancel) }

	LaunchedEffect(receiveState.pendingMethod) {
		val method = receiveState.pendingMethod ?: return@LaunchedEffect
		receiveViewModel.consumePendingMethod()
		val onResult: (Result<String>) -> Unit = { receiveViewModel.onInvitationResult(method, it) }
		when (method) {
			ReceiveMethod.QrCode -> invitationActions.scanQrCode(
				onOpenFileInstead = { invitationActions.pickInvitation { receiveViewModel.onInvitationResult(ReceiveMethod.InvitationFile, it) } },
				onResult = onResult,
			)
			ReceiveMethod.InvitationFile -> invitationActions.pickInvitation(onResult)
		}
	}

	LaunchedEffect(sendViewModel) {
		sendViewModel.effectFlow.collect { effect ->
			when (effect) {
				is SendEffect.CopyTicket -> clipboard.setText(AnnotatedString(effect.ticket))
			}
		}
	}

	SendScreen(
		coreState = coreState,
		state = sendState,
		windowClass = windowClass,
		shareActions = shareActions,
		home = { listState ->
			if (showHistory) {
				AndroidHistory(
					transfers = coreState.transfers,
					events = coreState.events,
					transferThumbnails = sendState.transferThumbnails,
					receiversByTransfer = sendState.receiversByTransfer,
					senderProgress = coreState.senderProgress,
					onOpenSentTransfer = sendViewModel::openTransfer,
					onDeleteSentTransfer = { sendViewModel.requestDeleteTransfer(it) },
					onDeleteReceivedTransfer = receiveViewModel::requestDeleteHistoryItem,
					onOpenReceivedTransfer = receiveViewModel::openReceivedTransfer.takeIf { receiveViewModel.canOpenReceivedFiles },
				)
			} else TransfersHome(
				transfers = coreState.transfers,
				events = coreState.events,
				transferThumbnails = sendState.transferThumbnails,
				receiversByTransfer = sendState.receiversByTransfer,
				listState = listState,
				senderProgress = coreState.senderProgress,
				onSendFiles = {
					draftViewModel.openInvitation(defaultSenderName)
					draftViewModel.chooseFiles()
				},
				onSendFolder = {
					draftViewModel.openInvitation(defaultSenderName)
					draftViewModel.chooseFolder()
				},
				onReceive = receiveViewModel::openAcquisition,
				onScanQrCode = { receiveViewModel.startAcquisition(ReceiveMethod.QrCode) },
				onOpenInvitation = { receiveViewModel.startAcquisition(ReceiveMethod.InvitationFile) },
				onOpenSentTransfer = sendViewModel::openTransfer,
				// The transfer page carries the invitation, so sharing opens it.
				onShareSentTransfer = sendViewModel::openTransfer,
				onStopSharing = sendViewModel::requestStopSharing,
				onDeleteSentTransfer = { sendViewModel.requestDeleteTransfer(it) },
				onDeleteReceivedTransfer = receiveViewModel::requestDeleteHistoryItem,
				onOpenReceivedTransfer = receiveViewModel::openReceivedTransfer.takeIf { receiveViewModel.canOpenReceivedFiles },
				activeReceiveTransferId = receiveState.activeReceiveTransferId,
				onOpenReceive = receiveViewModel::openAcquisition,
				interruptedTransfers = interruptedTransfers,
				onInterruptedDetails = onInterruptedDetails,
				hero = homeTrailing?.let { { androidHomeHero(onSend = sendViewModel::openSendMenu, onReceive = receiveViewModel::openAcquisition) } },
				trailing = homeTrailing ?: {},
			)
		},
		onStopSharing = sendViewModel::requestStopSharing,
		onDismissStopSharing = sendViewModel::dismissStopSharing,
		onConfirmStopSharing = sendViewModel::confirmStopSharing,
		onCloseTransferDetails = sendViewModel::closeTransferDetails,
		onCopyTicket = sendViewModel::copyTicket,
		onActivity = sendViewModel::openActivity,
		onReceivers = sendViewModel::openReceivers,
		onShare = sendViewModel::openShare,
		onCloseDetailPanel = sendViewModel::closeDetailPanel,
		onInvitationResult = sendViewModel::onInvitationResult,
		onRequestDelete = { sendViewModel.requestDeleteTransfer() },
		onDismissDelete = sendViewModel::dismissDeleteTransfer,
		onConfirmDelete = sendViewModel::confirmDeleteTransfer,
		onAccessPolicyChange = sendViewModel::setAccessPolicy,
	)
	if (sendState.isSendMenuOpen) {
		val choose: (TransferDraftViewModel.() -> Unit) -> Unit = { pick ->
			sendViewModel.closeSendMenu()
			draftViewModel.openInvitation(defaultSenderName)
			draftViewModel.pick()
		}
		SendMenuSheet(
			windowClass = windowClass,
			onChooseMedia = { choose(TransferDraftViewModel::chooseMedia) },
			onChooseFiles = { choose(TransferDraftViewModel::chooseFiles) },
			onChooseFolder = { choose(TransferDraftViewModel::chooseFolder) },
			onDismiss = sendViewModel::closeSendMenu,
		)
	}
	ReceiveOverlays(
		coreState = coreState,
		state = receiveState,
		windowClass = windowClass,
		actions = invitationActions,
		messages = messages,
		onDismissAcquisition = {
			invitationActions.cancel()
			receiveViewModel.dismissAcquisition()
		},
		onReceiverNameChanged = receiveViewModel::setReceiverName,
		onInvitationResult = receiveViewModel::onInvitationResult,
		onReceive = receiveViewModel::receive,
		onCancelReceive = receiveViewModel::cancelActiveReceive,
		onDismissHistoryDelete = receiveViewModel::dismissHistoryDelete,
		onConfirmHistoryDelete = receiveViewModel::confirmHistoryDelete,
		onHideAcquisition = receiveViewModel::hideAcquisition,
		onClearOutcome = receiveViewModel::clearOutcome,
		onRetryReceive = receiveViewModel::retryReceive,
		onRevealReceivedFolder = receiveViewModel::revealReceivedFolder,
		onChangeReceiveFolder = onChangeReceiveFolder,
	)
	TransferDraftHost(draftViewModel, windowClass, messages) { creation ->
		sendViewModel.onDraftCreated(creation)
		onTransferCreated(creation)
	}
}
