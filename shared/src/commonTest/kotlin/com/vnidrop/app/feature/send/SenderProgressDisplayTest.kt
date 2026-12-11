package com.vnidrop.app.feature.send

import com.vnidrop.app.core.TransferStatus
import kotlin.test.Test
import kotlin.test.assertEquals

class SenderProgressDisplayTest {
	@Test
	fun sharingBeforeAnyoneAsksShowsNoPercentage() {
		assertEquals(SenderProgressDisplay.Idle, senderProgressDisplay(TransferStatus.Sharing, liveFraction = null, deliveredCount = 0))
	}

	@Test
	fun sharingAfterADeviceReceivedShowsDelivered() {
		assertEquals(SenderProgressDisplay.Delivered, senderProgressDisplay(TransferStatus.Sharing, liveFraction = null, deliveredCount = 1))
	}

	@Test
	fun bytesMovingShowLiveProgressEvenAfterAnEarlierDelivery() {
		assertEquals(SenderProgressDisplay.Live(0.4f), senderProgressDisplay(TransferStatus.Sharing, liveFraction = 0.4f, deliveredCount = 1))
	}

	@Test
	fun stoppedShareThatReachedADeviceStaysDelivered() {
		assertEquals(SenderProgressDisplay.Delivered, senderProgressDisplay(TransferStatus.Stopped, liveFraction = null, deliveredCount = 2))
	}

	@Test
	fun importingShowsItsProgress() {
		assertEquals(SenderProgressDisplay.Live(0f), senderProgressDisplay(TransferStatus.Importing, liveFraction = 0f, deliveredCount = 0))
	}
}
