package com.vnidrop.app.notifications

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.emptyFlow

enum class NotificationPermission {
	NotDetermined,
	Granted,
	Denied,
	Unsupported,
}

data class LocalNotification(
	val id: String,
	val title: String,
	val body: String,
	val actions: List<LocalNotificationAction> = emptyList(),
	/**
	 * What a secure lock screen shows instead of [title] and [body], or null to let the system
	 * decide. Set it when the full text names people or files.
	 */
	val lockScreenTitle: String? = null,
)

/** A button on a notification; platforms without notification buttons ignore it. */
data class LocalNotificationAction(
	val label: String,
	val action: NotificationAction,
)

sealed interface NotificationAction {
	data class Approve(val requestId: String) : NotificationAction
	data class Deny(val requestId: String) : NotificationAction
	data class CancelTransfer(val transferId: ULong) : NotificationAction
}

/** The transfer running now, shown as one ongoing notification with live progress. */
data class OngoingTransferNotice(
	val transferId: ULong,
	val title: String,
	val text: String,
	val fraction: Float?,
	val percent: String?,
	val cancelLabel: String,
)

interface LocalNotificationService {
	val permission: StateFlow<NotificationPermission>

	suspend fun refreshPermission(): NotificationPermission
	suspend fun requestPermission(): NotificationPermission
	suspend fun openSettings(): Result<Unit>
	suspend fun publish(notification: LocalNotification): Result<Unit>
	suspend fun cancel(id: String)
	suspend fun cancelAll()

	/** Buttons tapped on this app's notifications. */
	val actions: Flow<NotificationAction> get() = emptyFlow()

	/** Shows, updates or (with null) removes the ongoing transfer notification. */
	fun showOngoingTransfer(notice: OngoingTransferNotice?) = Unit
}
