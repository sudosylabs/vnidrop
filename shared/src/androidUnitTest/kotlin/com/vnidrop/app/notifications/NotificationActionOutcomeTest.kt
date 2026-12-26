package com.vnidrop.app.notifications

import kotlin.test.Test
import kotlin.test.assertEquals

class NotificationActionOutcomeTest {
	@Test
	fun allowOnALockedDeviceOpensTheAppInsteadOfApproving() {
		assertEquals(
			NotificationActionOutcome.OpenApp,
			notificationActionOutcome(NotificationAction.Approve("request"), deviceLocked = true, hasCollector = true),
		)
		assertEquals(
			NotificationActionOutcome.Deliver,
			notificationActionOutcome(NotificationAction.Approve("request"), deviceLocked = false, hasCollector = true),
		)
	}

	@Test
	fun declineAndCancelStillWorkWhileLocked() {
		assertEquals(
			NotificationActionOutcome.Deliver,
			notificationActionOutcome(NotificationAction.Deny("request"), deviceLocked = true, hasCollector = true),
		)
		assertEquals(
			NotificationActionOutcome.Deliver,
			notificationActionOutcome(NotificationAction.CancelTransfer(7u), deviceLocked = true, hasCollector = true),
		)
	}

	@Test
	fun aButtonFromAnEndedProcessIsDiscardedNotQueued() {
		listOf(NotificationAction.Approve("request"), NotificationAction.Deny("request"), NotificationAction.CancelTransfer(7u)).forEach { action ->
			listOf(true, false).forEach { locked ->
				assertEquals(
					NotificationActionOutcome.DiscardStale,
					notificationActionOutcome(action, deviceLocked = locked, hasCollector = false),
					"$action locked=$locked",
				)
			}
		}
	}
}
