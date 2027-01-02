package com.vnidrop.app.notifications

import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.CoreState
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.TicketInspectionModel
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferMetadataModel
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.support.FakeCoreGateway
import com.vnidrop.app.support.FakeNotificationService
import com.vnidrop.app.ui.feedback.UiMessageController
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

@OptIn(ExperimentalCoroutinesApi::class)
class OngoingTransferNotificationCoordinatorTest {
	@Test
	fun receivingTransferBecomesProgressWithTheInvitationSender() {
		val state = CoreState(
			isInitialized = true,
			transfers = listOf(transfer(TransferDirection.Send, TransferStatus.Sharing, id = 3UL), transfer(TransferDirection.Receive, TransferStatus.Receiving)),
			events = listOf(progress(downloaded = 25)),
			lastInspection = TicketInspectionModel("collection", TransferMetadataModel(7UL, "Site notes", "Site laptop", "hash", 2UL, 100UL)),
		)

		assertEquals(
			OngoingReceive(transferId = 7UL, transferName = "Site notes", sender = "Site laptop", verifiedBytes = 25UL, totalBytes = 100UL, fraction = 0.25f),
			ongoingReceive(state),
		)
	}

	@Test
	fun sendingOnlyOrAnotherTransfersInvitationShowsNoSender() {
		assertNull(ongoingReceive(CoreState(transfers = listOf(transfer(TransferDirection.Send, TransferStatus.Sharing)))))
		val state = CoreState(
			transfers = listOf(transfer(TransferDirection.Receive, TransferStatus.Receiving)),
			lastInspection = TicketInspectionModel("collection", TransferMetadataModel(9UL, "Other", "Someone", "hash", 1UL, 1UL)),
		)
		assertEquals(OngoingReceive(7UL, "Site notes", null, null, 100UL, null), ongoingReceive(state))
	}

	@Test
	fun noticeFollowsTheReceiveAndCancelStopsIt() = runTest {
		val core = FakeCoreGateway()
		core.mutableState.value = CoreState(isInitialized = true, transfers = listOf(transfer(TransferDirection.Receive, TransferStatus.Receiving)), events = listOf(progress(50)))
		val notifications = FakeNotificationService()
		OngoingTransferNotificationCoordinator(core, notifications, UiMessageController(), backgroundScope, FakeNotificationTextFormatter)
		advanceTimeBy(1_500)
		runCurrent()
		assertEquals(
			listOf<OngoingTransferNotice?>(OngoingTransferNotice(7UL, "Receiving Site notes", "From null · 50 of 100", 0.5f, "50%", "Cancel")),
			notifications.ongoing,
		)

		notifications.mutableActions.emit(NotificationAction.CancelTransfer(7UL))
		runCurrent()
		assertEquals(listOf(7UL), core.cancelledTransfers)

		core.mutableState.value = core.mutableState.value.copy(transfers = listOf(transfer(TransferDirection.Receive, TransferStatus.Cancelled)))
		advanceTimeBy(1_500)
		runCurrent()
		assertNull(notifications.ongoing.last())
	}

	private fun transfer(direction: TransferDirection, status: TransferStatus, id: ULong = 7UL) = Transfer(
		localId = "local-$id",
		transferId = id,
		direction = direction,
		status = status,
		peerId = null,
		transferName = "Site notes",
		contentHash = "hash",
		fileCount = 2UL,
		totalSize = 100UL,
		ticket = null,
		accessPolicy = ShareAccessPolicy.RequireApproval,
		createdAt = 1L,
		updatedAt = 1L,
	)

	private fun progress(downloaded: Int) = CoreEventModel(
		id = "progress-$downloaded",
		revision = 1UL,
		timestamp = 1L,
		scope = "transfer",
		transferId = 7UL,
		direction = "receive",
		phase = "download",
		kind = "progress",
		dataJson = """{"downloaded":$downloaded,"total_size":100}""",
	)
}
