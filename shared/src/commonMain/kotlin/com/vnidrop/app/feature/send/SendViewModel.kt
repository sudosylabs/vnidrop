package com.vnidrop.app.feature.send

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.vnidrop.app.core.CoreGateway
import com.vnidrop.app.core.CoreSignal
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.feedback.UiMessage
import com.vnidrop.app.ui.feedback.UiMessageController
import com.vnidrop.app.ui.feedback.UiMessageTone
import com.vnidrop.app.ui.feedback.UiText
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.isActive
import com.vnidrop.app.core.CoreEventModel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.transfer_deleted
import vnidrop.shared.generated.resources.transfer_invitation_saved

data class SendState(
	val selectedTransferId: ULong? = null,
	val transferThumbnails: Map<ULong, ByteArray> = emptyMap(),
	val detailPanel: TransferDetailPanel? = null,
	val receiverHistory: List<ReceiverRequestModel> = emptyList(),
	val receiversByTransfer: Map<ULong, List<ReceiverRequestModel>> = emptyMap(),
	val isLoadingReceivers: Boolean = false,
	val isDeleteConfirmationOpen: Boolean = false,
	val deleteTargetTransferId: ULong? = null,
	val isDeleting: Boolean = false,
	val isSendMenuOpen: Boolean = false,
	val stopTargetTransferId: ULong? = null,
)

enum class TransferDetailPanel { Activity, Receivers, Share }

sealed interface SendEffect {
	data class CopyTicket(val ticket: String) : SendEffect
}

class SendViewModel(
	private val repository: CoreGateway,
	private val filePreviewRepository: FilePreviewRepository,
	private val messages: UiMessageController,
) : ViewModel() {
	private val _state = MutableStateFlow(SendState())
	val state: StateFlow<SendState> = _state.asStateFlow()
	val coreState = repository.state

	private val effects = Channel<SendEffect>(Channel.BUFFERED)
	val effectFlow = effects.receiveAsFlow()
	private var receiverHistoryJob: Job? = null

	init {
		viewModelScope.launch {
			repository.signals.collect { signal ->
				when (signal) {
					is CoreSignal.TransfersChanged -> repository.refresh()
					is CoreSignal.ReceiverHistoryChanged -> {
						if (signal.transferId == _state.value.selectedTransferId) {
							refreshReceivers(signal.transferId)
						}
						refreshReceiverStatuses(signal.transferId)
					}
					is CoreSignal.ApprovalChanged -> {
						if (signal.transferId == _state.value.selectedTransferId) {
							refreshReceivers(signal.transferId)
						}
						refreshReceiverStatuses(signal.transferId)
					}
					CoreSignal.PairingChanged,
					CoreSignal.TargetedTransferChanged,
					CoreSignal.RuntimeObligationChanged -> Unit
				}
			}
		}
		viewModelScope.launch {
			coreState.map { core ->
				core.transfers
					.filter { it.direction == TransferDirection.Send && it.status in setOf(TransferStatus.Importing, TransferStatus.Sharing) }
					.mapTo(mutableSetOf()) { it.transferId }
			}.distinctUntilChanged().collect(::syncSharingReceivers)
		}
		viewModelScope.launch {
			// Provider events only say a request moved or ended; the samples come from the core. The
			// request leaves the core's list after its last transfer event, and the obligation event that
			// follows triggers the read that clears it.
			coreState
				.map { core -> core.events.firstOrNull(CoreEventModel::movesSenderProgress)?.id }
				.filterNotNull()
				.distinctUntilChanged()
				.conflate()
				.collect {
					repository.refreshSenderProgress()
					delay(SenderProgressRefreshInterval)
				}
		}
		viewModelScope.launch {
			filePreviewRepository.previews.collect { previews ->
				_state.update { it.copy(transferThumbnails = previews) }
			}
		}
		viewModelScope.launch {
			coreState.map { core ->
				core.takeIf { it.isInitialized }?.transfers?.map { it.transferId }?.toSet()
			}.distinctUntilChanged().collect { activeIds ->
				if (activeIds != null) filePreviewRepository.restore(activeIds)
			}
		}
	}

	fun onDraftCreated(creation: TransferDraftCreation) {
		if (creation !is TransferDraftCreation.Invitation) return
		_state.update {
			it.copy(
				selectedTransferId = creation.transferId,
				detailPanel = TransferDetailPanel.Share,
				receiverHistory = emptyList(),
			)
		}
		refreshReceivers(creation.transferId)
	}
	fun openTransfer(transferId: ULong) {
		_state.update {
			it.copy(
				selectedTransferId = transferId,
				detailPanel = null,
				receiverHistory = if (it.selectedTransferId == transferId) it.receiverHistory else emptyList(),
			)
		}
		refreshReceivers(transferId)
	}
	fun closeTransferDetails() {
		receiverHistoryJob?.cancel()
		_state.update {
			it.copy(
				selectedTransferId = null,
				detailPanel = null,
				receiverHistory = emptyList(),
				isLoadingReceivers = false,
				isDeleteConfirmationOpen = false,
			)
		}
	}
	fun openActivity() = _state.update { it.copy(detailPanel = TransferDetailPanel.Activity) }
	fun openShare() {
		val selectedId = _state.value.selectedTransferId ?: return
		val selected = coreState.value.transfers.firstOrNull { it.transferId == selectedId } ?: return
		if (selected.status !in setOf(TransferStatus.Importing, TransferStatus.Sharing)) return
		_state.update { it.copy(detailPanel = TransferDetailPanel.Share) }
	}
	fun openReceivers() {
		val transferId = _state.value.selectedTransferId ?: return
		_state.update { it.copy(detailPanel = TransferDetailPanel.Receivers) }
		refreshReceivers(transferId)
	}
	fun closeDetailPanel() = _state.update { it.copy(detailPanel = null) }
	fun requestDeleteTransfer(transferId: ULong? = null) = _state.update {
		it.copy(
			isDeleteConfirmationOpen = true,
			deleteTargetTransferId = transferId ?: it.selectedTransferId,
		)
	}
	fun dismissDeleteTransfer() {
		if (!_state.value.isDeleting) {
			_state.update { it.copy(isDeleteConfirmationOpen = false, deleteTargetTransferId = null) }
		}
	}
	fun confirmDeleteTransfer() {
		val transferId = _state.value.deleteTargetTransferId ?: return
		if (_state.value.isDeleting) return
		viewModelScope.launch {
			_state.update { it.copy(isDeleting = true) }
			repository.delete(transferId).fold(
				onSuccess = {
					filePreviewRepository.remove(transferId)
					receiverHistoryJob?.cancel()
					_state.update {
						it.copy(
							selectedTransferId = null,
							detailPanel = null,
							receiverHistory = emptyList(),
							isLoadingReceivers = false,
							isDeleteConfirmationOpen = false,
							deleteTargetTransferId = null,
							isDeleting = false,
						)
					}
					messages.tryShow(UiMessage(UiText.Resource(Res.string.transfer_deleted), UiMessageTone.Success))
				},
				onFailure = { error ->
					_state.update { it.copy(isDeleting = false) }
					messages.error(error)
				},
			)
		}
	}
	fun copyTicket(ticket: String) = sendEffect(SendEffect.CopyTicket(ticket))
	fun onInvitationResult(action: InvitationAction, result: Result<Unit>) {
		result.fold(
			onSuccess = {
				val message = when (action) {
					InvitationAction.Export -> Res.string.transfer_invitation_saved
					// System share sheet already confirms the action on most platforms.
					InvitationAction.Share -> null
				}
				message?.let { messages.tryShow(UiMessage(UiText.Resource(it), UiMessageTone.Success)) }
			},
			onFailure = messages::error,
		)
	}

	fun openSendMenu() = _state.update { it.copy(isSendMenuOpen = true) }
	fun closeSendMenu() = _state.update { it.copy(isSendMenuOpen = false) }

	fun requestStopSharing(transferId: ULong) = _state.update { it.copy(stopTargetTransferId = transferId) }
	fun dismissStopSharing() = _state.update { it.copy(stopTargetTransferId = null) }
	fun confirmStopSharing() {
		val transferId = _state.value.stopTargetTransferId ?: return
		_state.update { it.copy(stopTargetTransferId = null) }
		stopSharing(transferId)
	}

	fun setAccessPolicy(transferId: ULong, accessPolicy: ShareAccessPolicy) {
		viewModelScope.launch {
			repository.setTransferAccessPolicy(transferId, accessPolicy).onFailure(messages::error)
		}
	}

	private fun stopSharing(transferId: ULong) {
		viewModelScope.launch {
			repository.cancel(transferId).fold(
				onSuccess = { repository.refresh() },
				onFailure = messages::error,
			)
		}
	}

	private fun sendEffect(effect: SendEffect) {
		viewModelScope.launch { effects.send(effect) }
	}

	private fun refreshReceivers(transferId: ULong) {
		receiverHistoryJob?.cancel()
		_state.update { it.copy(isLoadingReceivers = true) }
		receiverHistoryJob = viewModelScope.launch {
			val result = repository.receiverRequests(transferId)
			if (!isActive || _state.value.selectedTransferId != transferId) return@launch
			result.fold(
				onSuccess = { requests -> _state.update { it.copy(receiverHistory = requests, isLoadingReceivers = false) } },
				onFailure = { error ->
					_state.update { it.copy(isLoadingReceivers = false) }
					messages.error(error)
				},
			)
		}
	}

	private fun syncSharingReceivers(transferIds: Set<ULong>) {
		_state.update { current ->
			current.copy(receiversByTransfer = current.receiversByTransfer.filterKeys { it in transferIds })
		}
		transferIds.forEach(::refreshReceiverStatuses)
	}

	private fun refreshReceiverStatuses(transferId: ULong) {
		viewModelScope.launch {
			repository.receiverRequests(transferId).onSuccess { requests ->
				_state.update { current ->
					current.copy(receiversByTransfer = current.receiversByTransfer + (transferId to requests))
				}
			}
		}
	}
}

private const val SenderProgressRefreshInterval = 250L

private fun CoreEventModel.movesSenderProgress(): Boolean =
	(phase == "transfer" && direction == "send") || phase == "runtime_obligation"
