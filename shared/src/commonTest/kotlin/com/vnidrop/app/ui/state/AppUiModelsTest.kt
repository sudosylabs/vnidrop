package com.vnidrop.app.ui.state

import com.vnidrop.app.feature.receive.ReceiveState
import com.vnidrop.app.feature.send.TransferDraftDestination
import com.vnidrop.app.feature.send.TransferDraftSource
import com.vnidrop.app.feature.send.TransferDraftState
import com.vnidrop.app.feature.send.DraftSourceId
import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.ReceiverDeliveryStatus
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.SenderProgressModel
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferIdentityModel
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.theme.ThemeMode
import com.vnidrop.app.ui.theme.resolveDarkTheme
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.progress_completed
import vnidrop.shared.generated.resources.progress_interrupted
import vnidrop.shared.generated.resources.progress_saving
import vnidrop.shared.generated.resources.progress_sending
import vnidrop.shared.generated.resources.progress_working
import vnidrop.shared.generated.resources.transfer_file_count

class AppUiModelsTest {
	@Test
	fun windowClassUsesPhoneTabletDesktopBreakpoints() {
		assertEquals(WindowClass.Phone, windowClassFor(390f))
		assertEquals(WindowClass.Tablet, windowClassFor(700f))
		assertEquals(WindowClass.Desktop, windowClassFor(1200f))
	}

	@Test
	fun bottomNavigationIsReservedForPhoneWidth() {
		assertTrue(useBottomNavigation(WindowClass.Phone))
		assertFalse(useBottomNavigation(WindowClass.Tablet))
		assertFalse(useBottomNavigation(WindowClass.Desktop))
	}

	@Test
	fun themeModeResolvesAgainstSystemOnlyWhenRequested() {
		assertTrue(resolveDarkTheme(ThemeMode.System, systemDark = true))
		assertFalse(resolveDarkTheme(ThemeMode.System, systemDark = false))
		assertFalse(resolveDarkTheme(ThemeMode.Light, systemDark = true))
		assertTrue(resolveDarkTheme(ThemeMode.Dark, systemDark = false))
	}

	@Test
	fun byteFormattingKeepsTransferCardsReadable() {
		assertEquals("58 B", formatBytes(58UL, '.'))
		assertEquals("0 B", formatBytes(0UL, '.'))
		assertEquals("8 kB", formatBytes(8_000UL, '.'))
		assertEquals("990 kB", formatBytes(990_000UL, '.'))
		assertEquals("1.5 MB", formatBytes(1_536_000UL, '.'))
		assertEquals("1,5 MB", formatBytes(1_536_000UL, ','))
		assertEquals("1 MB", formatBytes(999_960UL, '.'))
	}

	@Test
	fun transferDraftStateExposesSubmitEligibility() {
		val ready = TransferDraftState(
			destination = TransferDraftDestination.Invitation,
			sources = listOf(TransferDraftSource(DraftSourceId("source-1"), "payload.txt", 128UL, null, false)),
			transferName = "payload.txt",
		)

		assertTrue(ready.canSubmit(coreInitialized = true))
		assertFalse(ready.canSubmit(coreInitialized = false))
		assertFalse(TransferDraftState().canSubmit(coreInitialized = true))
		assertFalse(ready.copy(isSubmitting = true).canSubmit(coreInitialized = true))
	}

	@Test
	fun receiveStateExposesInspectAndReceiveEligibility() {
		val ready = ReceiveState(
			ticket = "ticket",
			inspection = com.vnidrop.app.core.TicketInspectionModel(
				kind = "vnidrop",
				metadata = com.vnidrop.app.core.TransferMetadataModel(1UL, "Photo", null, "hash", 1UL, 42UL),
			),
			folderAccessStatus = com.vnidrop.app.core.FolderAccessStatus.Writable,
		)

		assertTrue(ready.canReceive(coreInitialized = true))
		assertFalse(ready.canReceive(coreInitialized = false))
		assertFalse(ready.copy(ticket = "").canReceive(coreInitialized = true))
		assertFalse(ready.copy(inspection = null).canReceive(coreInitialized = true))
		assertFalse(ready.copy(isReceiving = true).canReceive(coreInitialized = true))
	}

	@Test
	fun transferActivityOnlyIncludesRunningStatuses() {
		assertTrue(storedTransfer(status = TransferStatus.Importing).isActiveTransfer())
		assertTrue(storedTransfer(status = TransferStatus.Sharing).isActiveTransfer())
		assertTrue(storedTransfer(status = TransferStatus.Receiving).isActiveTransfer())
		assertFalse(storedTransfer(status = TransferStatus.Done).isActiveTransfer())
		assertFalse(storedTransfer(status = TransferStatus.Failed).isActiveTransfer())
		assertFalse(storedTransfer(status = TransferStatus.Cancelled).isActiveTransfer())
	}

	@Test
	fun parseProgressUnderstandsCorePayloadKeys() {
		assertEquals(0.5f, parseProgress("""{"offset":50,"size":100}"""))
		assertEquals(0.25f, parseProgress("""{"exported":25,"file_size":100}"""))
		assertEquals(0.8f, parseProgress("""{"downloaded":80,"total_size":100}"""))
		assertEquals(0.1f, parseProgress("""{"end_offset":10}""", sizeHint = 100.0))
		assertEquals(null, parseProgress("""{"end_offset":10}"""))
	}

	@Test
	fun progressForTransferUsesNewestMatchingEvent() {
		val events = listOf(
			event(id = "new", phase = "export", kind = "progress", data = """{"exported":75,"file_size":100,"file_name":"a.bin"}"""),
			event(id = "old", phase = "export", kind = "progress", data = """{"exported":10,"file_size":100,"file_name":"a.bin"}"""),
		)
		val progress = progressForTransfer(events, 7UL)
		assertEquals(0.75f, progress?.progress)
		assertEquals(Res.string.progress_saving, progress?.label)
		assertEquals("a.bin", progress?.detail)
	}

	@Test
	fun terminalLifecycleEventRemovesStaleActiveProgress() {
		val events = listOf(
			event(id = "done", phase = "lifecycle", kind = "done", data = "{}"),
			event(
				id = "progress",
				phase = "export",
				kind = "progress",
				data = """{"exported":100,"file_size":100}""",
			),
		)

		assertEquals(null, progressForTransfer(events, 7UL))
	}

	@Test
	fun senderActivityIsOnlyThatReceiversLiveRequestsOnThatShare() {
		fun sample(transfer: TransferIdentityModel, key: String, request: ULong, bytes: ULong) =
			SenderProgressModel(transfer, key, request, bytes)
		val share = TransferIdentityModel.Invitation(7UL)
		val samples = listOf(
			sample(share, "key-a", 1UL, 40UL),
			sample(share, "key-a", 2UL, 5UL),
			sample(share, "key-b", 1UL, 90UL),
			sample(TransferIdentityModel.Invitation(8UL), "key-a", 1UL, 70UL),
			// A targeted transfer is a different identity even with a similar-looking ID.
			sample(TransferIdentityModel.Targeted("7"), "key-a", 1UL, 60UL),
		)
		assertEquals(45UL, senderActivityBytes(samples, 7UL, "key-a"))
		assertEquals(null, senderActivityBytes(samples, 7UL, "key-c"))
		assertEquals(null, senderActivityBytes(emptyList(), 7UL, "key-a"))
	}

	@Test
	fun approvalAloneIsNotSendingAndTargetedActivityUsesItsOwnIdentity() {
		fun receiver(id: String, status: ReceiverDeliveryStatus) = ReceiverRequestModel(
			id = id, transferId = 7UL, remoteEndpointId = id, transferName = "Market day",
			receiverName = null, receiverDeviceName = null, appVersion = "1", status = status,
			reason = null, requestedAt = 1L, respondedAt = null, completedAt = null, progressKey = "key-$id",
		)
		val approved = receiver("a", ReceiverDeliveryStatus.Accepted)
		val streaming = receiver("b", ReceiverDeliveryStatus.Accepted)
		val finished = receiver("c", ReceiverDeliveryStatus.Completed)
		val samples = listOf(
			SenderProgressModel(TransferIdentityModel.Invitation(7UL), "key-b", 1UL, 10UL),
			// A finished receiver's last sample can linger; its durable status decides.
			SenderProgressModel(TransferIdentityModel.Invitation(7UL), "key-c", 1UL, 10UL),
			SenderProgressModel(TransferIdentityModel.Targeted("t1"), "key-a", 4UL, 300UL),
		)

		assertEquals(listOf(streaming), sendingReceivers(listOf(approved, streaming, finished), samples))
		assertEquals(emptyList(), sendingReceivers(listOf(approved, streaming), emptyList()))
		assertEquals(300UL, targetedSenderActivityBytes(samples, "t1"))
		assertEquals(null, targetedSenderActivityBytes(samples, "7"))
	}

	@Test
	fun canCancelOnlyActiveStatuses() {
		assertTrue(storedTransfer(status = TransferStatus.Sharing).canCancelTransfer())
		assertTrue(storedTransfer(status = TransferStatus.Receiving).canCancelTransfer())
		assertFalse(storedTransfer(status = TransferStatus.Done).canCancelTransfer())
	}

	@Test
	fun unknownProgressEventsUseGenericWorkingLabel() {
		// Tracked phase/kind that has no dedicated product copy must not dump tokens.
		val progress = progressForTransfer(
			listOf(event(id = "x", phase = "lifecycle", kind = "progress", data = "{}")),
			7UL,
		)
		assertEquals(Res.string.progress_working, progress?.label)
	}

	@Test
	fun transferFileCountUsesPluralResource() {
		assertEquals(Res.plurals.transfer_file_count, transferFileCountResource())
	}

	private fun storedTransfer(status: TransferStatus): Transfer =
		Transfer(
			localId = "local-1",
			transferId = 1UL,
			peerId = null,
			direction = TransferDirection.Send,
			status = status,
			transferName = "Demo",
			contentHash = "hash",
			ticket = null,
			fileCount = 1UL,
			totalSize = 128UL,
			accessPolicy = ShareAccessPolicy.RequireApproval,
			createdAt = 1L,
			updatedAt = 1L,
		)

	private fun event(
		id: String,
		phase: String,
		kind: String,
		data: String,
		transferId: ULong = 7UL,
		direction: String = "receive",
	) = CoreEventModel(
		id = id,
		revision = 1UL,
		timestamp = 1L,
		scope = "transfer",
		transferId = transferId,
		direction = direction,
		phase = phase,
		kind = kind,
		dataJson = data,
	)
}
