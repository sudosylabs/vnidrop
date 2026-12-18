package com.vnidrop.app.feature.send

import com.vnidrop.app.core.TransferStatus
import kotlin.test.Test
import kotlin.test.assertEquals

class SenderProgressDisplayTest {
	@Test
	fun sharingBeforeAnyoneAsksShowsNoProgress() {
		assertEquals(SenderProgressDisplay.Idle, senderProgressDisplay(TransferStatus.Sharing, importFraction = null, receiving = 0, deliveredCount = 0))
	}

	@Test
	fun sharingAfterADeviceReceivedShowsDelivered() {
		assertEquals(SenderProgressDisplay.Delivered, senderProgressDisplay(TransferStatus.Sharing, importFraction = null, receiving = 0, deliveredCount = 1))
	}

	@Test
	fun receiversDownloadingShowActivityWithoutAPercentage() {
		assertEquals(SenderProgressDisplay.Live(null), senderProgressDisplay(TransferStatus.Sharing, importFraction = null, receiving = 2, deliveredCount = 1))
	}

	@Test
	fun stoppedShareThatReachedADeviceStaysDelivered() {
		assertEquals(SenderProgressDisplay.Delivered, senderProgressDisplay(TransferStatus.Stopped, importFraction = null, receiving = 0, deliveredCount = 2))
	}

	@Test
	fun importingShowsItsProgress() {
		assertEquals(SenderProgressDisplay.Live(0.4f), senderProgressDisplay(TransferStatus.Importing, importFraction = 0.4f, receiving = 0, deliveredCount = 0))
		assertEquals(SenderProgressDisplay.Live(0f), senderProgressDisplay(TransferStatus.Importing, importFraction = null, receiving = 0, deliveredCount = 0))
	}
}
