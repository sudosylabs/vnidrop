package com.vnidrop.app.feature.receive

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.vnidrop.app.core.CoreGateway
import com.vnidrop.app.core.CoreSignal
import com.vnidrop.app.core.FileSystemService
import com.vnidrop.app.core.FolderAccessStatus
import com.vnidrop.app.core.ReceiveFolder
import com.vnidrop.app.core.ReceiveFolderKind
import com.vnidrop.app.core.TicketInspectionModel
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.preferences.PreferencesRepository
import com.vnidrop.app.ui.feedback.UiMessage
import com.vnidrop.app.ui.feedback.UiMessageController
import com.vnidrop.app.ui.feedback.UiMessageTone
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.feedback.canRetryWithoutChangingInput
import com.vnidrop.app.ui.feedback.isUserCancellation
import com.vnidrop.app.ui.feedback.toUiText
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_retry
import vnidrop.shared.generated.resources.button_show_in_files
import vnidrop.shared.generated.resources.error_invitation_empty
import vnidrop.shared.generated.resources.folder_status_permission_required
import vnidrop.shared.generated.resources.folder_status_unavailable
import vnidrop.shared.generated.resources.receive_open_files_failed
import vnidrop.shared.generated.resources.receive_completed
import vnidrop.shared.generated.resources.receive_history_cleared
import vnidrop.shared.generated.resources.transfer_deleted

sealed interface ReceiveHistoryDeleteTarget {
	data class Transfer(val transferId: ULong) : ReceiveHistoryDeleteTarget
	data object All : ReceiveHistoryDeleteTarget
}

/** How the last invitation or receive ended, shown as its own page while acquisition is open. */
sealed interface ReceiveOutcome {
	data class Received(
		val transferName: String,
		val fileCount: ULong,
		val totalSize: ULong,
		val folder: ReceiveFolder,
		val canRevealFolder: Boolean,
	) : ReceiveOutcome
	data class DownloadFailed(val message: UiText, val canRetry: Boolean) : ReceiveOutcome
	data class InvitationUnusable(val message: UiText, val method: ReceiveMethod) : ReceiveOutcome
}

data class ReceiveState(
	val isAcquisitionOpen: Boolean = false,
	val ticket: String = "",
	val method: ReceiveMethod? = null,
	val inspection: TicketInspectionModel? = null,
	val receiverName: String = "",
	val receiveFolder: ReceiveFolder? = null,
	val folderAccessStatus: FolderAccessStatus = FolderAccessStatus.Unavailable,
	val needsFolderPermission: Boolean = false,
	val isRequestingFolderPermission: Boolean = false,
	val isInspecting: Boolean = false,
	val isReceiving: Boolean = false,
	val activeReceiveTransferId: ULong? = null,
	val lastReceiveError: UiText? = null,
	val historyDeleteTarget: ReceiveHistoryDeleteTarget? = null,
	val isDeletingHistory: Boolean = false,
	val outcome: ReceiveOutcome? = null,
	/** A method chosen outside the sheet, such as the FAB menu, waiting for the host to launch it. */
	val pendingMethod: ReceiveMethod? = null,
) {
	/**
	 * Whether an invitation opened from outside may take over the receive flow. It waits for an
	 * inspection or receive in flight and for a draft the person can see. A draft left behind a
	 * failed or cancelled receive whose sheet was hidden is not on screen, so it must not hold the
	 * next invitation back forever.
	 */
	val acceptsExternalInvitation: Boolean
		get() = !isInspecting && !isReceiving && (ticket.isBlank() || !isAcquisitionOpen)

	fun canReceive(coreInitialized: Boolean): Boolean =
		coreInitialized && ticket.isNotBlank() && inspection != null &&
			(folderAccessStatus == FolderAccessStatus.Writable || needsFolderPermission) &&
			!isRequestingFolderPermission && !isReceiving && !isInspecting
}

class ReceiveViewModel(
	private val repository: CoreGateway,
	private val fileSystemService: FileSystemService,
	preferencesRepository: PreferencesRepository,
	private val messages: UiMessageController,
) : ViewModel() {
	private val _state = MutableStateFlow(ReceiveState())
	val state: StateFlow<ReceiveState> = _state.asStateFlow()
	val coreState = repository.state

	private var receiveRegistered = false
	private var cancelPending = false

	init {
		viewModelScope.launch {
			// The name senders see follows Settings, unless it was edited for this receive.
			var settingsName: String? = null
			preferencesRepository.preferences.map { it.username }.distinctUntilChanged().collect { username ->
				val previous = settingsName
				_state.update { current ->
					val followsSettings = current.receiverName.isBlank() || current.receiverName == previous
					if (followsSettings) current.copy(receiverName = username) else current
				}
				settingsName = username
			}
		}
		viewModelScope.launch {
			preferencesRepository.preferences
				.map { fileSystemService.effectiveReceiveFolder(it.receiveFolder) }
				.distinctUntilChanged()
				.collectLatest { receiveFolder ->
					val status = fileSystemService.validateReceiveFolder(receiveFolder)
					_state.update { current ->
						current.copy(
							receiveFolder = receiveFolder,
							folderAccessStatus = status,
							needsFolderPermission = status == FolderAccessStatus.PermissionRequired &&
								fileSystemService.needsReceiveFolderPermission(receiveFolder),
						)
					}
				}
		}
		viewModelScope.launch {
			coreState.collect { snapshot ->
				val activeId = _state.value.activeReceiveTransferId ?: return@collect
				if (!receiveRegistered && snapshot.transfers.any {
					it.transferId == activeId && it.direction == TransferDirection.Receive &&
						it.status == TransferStatus.Receiving
				}) {
					receiveRegistered = true
					if (cancelPending) cancelActiveReceive()
				}
			}
		}

		viewModelScope.launch {
			repository.signals.collect { signal ->
				when (signal) {
					is CoreSignal.TransfersChanged -> {
						if (signal.receiveStarted && signal.transferId == _state.value.activeReceiveTransferId) {
							receiveRegistered = true
							if (cancelPending) cancelActiveReceive()
						}
						repository.refresh()
					}
					is CoreSignal.ApprovalChanged,
					is CoreSignal.ReceiverHistoryChanged,
					CoreSignal.PairingChanged,
					CoreSignal.TargetedTransferChanged,
					CoreSignal.RuntimeObligationChanged -> Unit
				}
			}
		}
	}

	fun openAcquisition() = _state.update { it.copy(isAcquisitionOpen = true) }

	/** Opens the sheet and asks the host to start [method] straight away. */
	fun startAcquisition(method: ReceiveMethod) = _state.update { it.copy(isAcquisitionOpen = true, pendingMethod = method) }
	fun consumePendingMethod() = _state.update { it.copy(pendingMethod = null) }
	fun dismissAcquisition() {
		if (!_state.value.isReceiving && !_state.value.isInspecting) resetAcquisition()
	}

	/** Leaves an active receive running in the background; the home list reopens it. */
	fun hideAcquisition() {
		if (_state.value.isReceiving) _state.update { it.copy(isAcquisitionOpen = false) }
	}

	/** Returns from an outcome page to choosing an invitation, keeping the sheet open. */
	fun clearOutcome() = _state.update { it.copy(outcome = null) }

	fun retryReceive() {
		val failed = _state.value.outcome as? ReceiveOutcome.DownloadFailed ?: return
		if (!failed.canRetry) return
		_state.update { it.copy(outcome = null) }
		receive()
	}

	fun revealReceivedFolder() {
		val received = _state.value.outcome as? ReceiveOutcome.Received ?: return
		revealReceiveFolder(received.folder)
	}
	fun setReceiverName(value: String) = _state.update { it.copy(receiverName = value) }
	fun requestDeleteHistoryItem(transferId: ULong) {
		val canDelete = coreState.value.transfers.any { transfer ->
			transfer.transferId == transferId && transfer.direction == TransferDirection.Receive && transfer.status.isTerminalReceiveHistory()
		}
		if (canDelete) _state.update { it.copy(historyDeleteTarget = ReceiveHistoryDeleteTarget.Transfer(transferId)) }
	}
	fun requestClearHistory() {
		if (coreState.value.transfers.any { it.direction == TransferDirection.Receive && it.status.isTerminalReceiveHistory() }) {
			_state.update { it.copy(historyDeleteTarget = ReceiveHistoryDeleteTarget.All) }
		}
	}
	fun dismissHistoryDelete() {
		if (!_state.value.isDeletingHistory) _state.update { it.copy(historyDeleteTarget = null) }
	}
	fun confirmHistoryDelete() {
		val target = _state.value.historyDeleteTarget ?: return
		if (_state.value.isDeletingHistory) return
		viewModelScope.launch {
			_state.update { it.copy(isDeletingHistory = true) }
			val result = when (target) {
				is ReceiveHistoryDeleteTarget.Transfer -> repository.delete(target.transferId).map { Unit }
				ReceiveHistoryDeleteTarget.All -> repository.clearReceiveHistory().map { Unit }
			}
			result.fold(
				onSuccess = {
					_state.update { it.copy(historyDeleteTarget = null, isDeletingHistory = false) }
					val message = when (target) {
						is ReceiveHistoryDeleteTarget.Transfer -> Res.string.transfer_deleted
						ReceiveHistoryDeleteTarget.All -> Res.string.receive_history_cleared
					}
					messages.tryShow(UiMessage(UiText.Resource(message), UiMessageTone.Success))
				},
				onFailure = { error ->
					_state.update { it.copy(isDeletingHistory = false) }
					messages.error(error)
				},
			)
		}
	}

	fun onInvitationResult(method: ReceiveMethod, result: Result<String>) {
		result.fold(
			onSuccess = { raw -> inspectInvitation(method, raw) },
			onFailure = messages::error,
		)
	}

	fun receive() {
		val current = state.value
		val folder = current.receiveFolder ?: return
		if (!current.canReceive(coreState.value.isInitialized)) return
		if (current.needsFolderPermission) {
			requestFolderPermission(folder, current.ticket)
			return
		}
		val transferId = current.inspection?.metadata?.transferId ?: return
		receiveRegistered = false
		cancelPending = false
		_state.update {
			it.copy(isReceiving = true, lastReceiveError = null, activeReceiveTransferId = transferId)
		}
		viewModelScope.launch {
			val result = fileSystemService.withReceiveOutputSink(folder) { outputSink ->
				if (outputSink != null) {
					repository.receiveWithOutputSinkV2(current.ticket, outputSink, current.receiverName)
				} else {
					repository.receive(current.ticket, folder.value, current.receiverName)
				}
			}
			result.fold(
				onSuccess = {
					val showPage = _state.value.isAcquisitionOpen
					resetAcquisition()
					val canRevealFolder = fileSystemService.canRevealReceiveFolder(folder)
					val metadata = current.inspection.metadata
					if (showPage) {
						_state.update {
							it.copy(
								isAcquisitionOpen = true,
								outcome = ReceiveOutcome.Received(
									transferName = metadata.transferName,
									fileCount = metadata.fileCount,
									totalSize = metadata.totalSize,
									folder = folder,
									canRevealFolder = canRevealFolder,
								),
							)
						}
						return@fold
					}
					messages.tryShow(
						UiMessage(
							text = UiText.Resource(Res.string.receive_completed),
							tone = UiMessageTone.Success,
							actionLabel = if (canRevealFolder) UiText.Resource(Res.string.button_show_in_files) else null,
							onAction = if (canRevealFolder) {
								{ revealReceiveFolder(folder) }
							} else {
								null
							},
						),
					)
				},
				onFailure = { error ->
					if (error.isUserCancellation()) {
						_state.update {
							it.copy(
								isReceiving = false,
								activeReceiveTransferId = null,
								lastReceiveError = null,
							)
						}
						return@fold
					}
					val uiText = error.toUiText()
					val showPage = _state.value.isAcquisitionOpen
					_state.update {
						it.copy(
							isReceiving = false,
							activeReceiveTransferId = null,
							lastReceiveError = uiText,
							outcome = if (showPage) ReceiveOutcome.DownloadFailed(uiText, error.canRetryWithoutChangingInput()) else it.outcome,
						)
					}
					if (showPage) return@fold
					messages.tryShow(
						UiMessage(
							text = uiText,
							tone = UiMessageTone.Error,
							actionLabel = if (error.canRetryWithoutChangingInput()) {
								UiText.Resource(Res.string.button_retry)
							} else {
								null
							},
							onAction = if (error.canRetryWithoutChangingInput()) ({ receive() }) else null,
						),
					)
				},
			)
		}
	}

	private fun requestFolderPermission(folder: ReceiveFolder, ticket: String) {
		_state.update { it.copy(isRequestingFolderPermission = true, lastReceiveError = null) }
		viewModelScope.launch {
			val granted = fileSystemService.requestReceiveFolderPermission(folder)
			val status = if (granted) fileSystemService.validateReceiveFolder(folder) else FolderAccessStatus.PermissionRequired
			_state.update { current ->
				val updated = current.copy(isRequestingFolderPermission = false)
				if (current.receiveFolder != folder) return@update updated
				val error = when (status) {
					FolderAccessStatus.Writable -> null
					FolderAccessStatus.PermissionRequired -> UiText.Resource(Res.string.folder_status_permission_required)
					FolderAccessStatus.Unavailable -> UiText.Resource(Res.string.folder_status_unavailable)
				}
				updated.copy(
					folderAccessStatus = status,
					needsFolderPermission = fileSystemService.needsReceiveFolderPermission(folder),
					lastReceiveError = if (current.ticket == ticket) error else updated.lastReceiveError,
				)
			}
			val current = state.value
			if (status == FolderAccessStatus.Writable && current.receiveFolder == folder && current.ticket == ticket) {
				receive()
			}
		}
	}

	fun cancelActiveReceive() {
		val activeId = _state.value.activeReceiveTransferId
		if (activeId != null && !receiveRegistered) {
			cancelPending = true
			return
		}
		val transferId = activeId ?: coreState.value.transfers.firstOrNull {
			it.direction == TransferDirection.Receive && it.status == TransferStatus.Receiving
		}?.transferId ?: return
		cancelPending = false
		viewModelScope.launch {
			repository.cancel(transferId).fold(
				onSuccess = { repository.refresh() },
				onFailure = messages::error,
			)
		}
	}

	val canOpenReceivedFiles: Boolean get() = fileSystemService.canOpenReceivedFiles

	fun openReceivedTransfer(transferId: ULong) {
		val transfer = coreState.value.transfers.firstOrNull {
			it.transferId == transferId && it.direction == TransferDirection.Receive && it.status == TransferStatus.Done
		} ?: return
		viewModelScope.launch {
			val artifacts = repository.receivedArtifacts().getOrNull().orEmpty().filter { it.transferLocalId == transfer.localId }
			val opened = if (artifacts.isEmpty()) {
				Result.failure(NoSuchElementException("No saved files for this transfer"))
			} else {
				fileSystemService.openReceivedFiles(artifacts)
			}
			opened.onFailure {
				messages.show(UiMessage(UiText.Resource(Res.string.receive_open_files_failed), UiMessageTone.Error))
			}
		}
	}

	private fun revealReceiveFolder(folder: ReceiveFolder) {
		viewModelScope.launch {
			fileSystemService.revealReceiveFolder(folder).onFailure {
				messages.show(
					UiMessage(UiText.Resource(Res.string.receive_open_files_failed), UiMessageTone.Error),
				)
			}
		}
	}

	private fun inspectInvitation(method: ReceiveMethod, raw: String) {
		val ticket = raw.trim()
		if (ticket.isBlank()) return messages.error(UiText.Resource(Res.string.error_invitation_empty))
		viewModelScope.launch {
			_state.update {
				it.copy(
					isAcquisitionOpen = true,
					ticket = ticket,
					method = method,
					inspection = null,
					isInspecting = true,
					outcome = null,
					lastReceiveError = null,
				)
			}
			repository.inspectTicket(ticket).fold(
				onSuccess = { inspection -> _state.update { it.copy(inspection = inspection, isInspecting = false) } },
				onFailure = { error ->
					_state.update {
						it.copy(
							ticket = "",
							method = null,
							inspection = null,
							isInspecting = false,
							outcome = ReceiveOutcome.InvitationUnusable(error.toUiText(), method),
						)
					}
				},
			)
		}
	}

	private fun resetAcquisition() = _state.update {
		it.copy(
			isAcquisitionOpen = false,
			ticket = "",
			method = null,
			inspection = null,
			isInspecting = false,
			isReceiving = false,
			activeReceiveTransferId = null,
			lastReceiveError = null,
			outcome = null,
			pendingMethod = null,
		)
	}
}

internal fun TransferStatus.isTerminalReceiveHistory(): Boolean =
	this == TransferStatus.Done || this == TransferStatus.Failed || this == TransferStatus.Cancelled
