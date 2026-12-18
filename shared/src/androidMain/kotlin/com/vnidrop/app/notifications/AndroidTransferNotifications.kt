package com.vnidrop.app.notifications

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import com.vnidrop.app.shared.R
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Process-wide state shared by the notification service, the foreground service and the
 * action receiver, which Android creates on its own and cannot be handed the app graph.
 */
internal object AndroidTransferNotifications {
	const val RuntimeChannelId = "vnidrop-active-sharing"
	const val RuntimeNotificationId = 0x564E44

	private val _actions = MutableSharedFlow<NotificationAction>(extraBufferCapacity = 16)
	val actions: SharedFlow<NotificationAction> = _actions.asSharedFlow()

	private val _ongoing = MutableStateFlow<OngoingTransferNotice?>(null)
	val ongoing: StateFlow<OngoingTransferNotice?> = _ongoing.asStateFlow()

	@Volatile
	var runtimeServiceRunning = false

	fun emit(action: NotificationAction) {
		_actions.tryEmit(action)
	}

	/** Whether a running app graph is listening; false in a process started only for a broadcast. */
	val hasActionCollector: Boolean get() = _actions.subscriptionCount.value > 0

	fun setOngoing(notice: OngoingTransferNotice?) {
		_ongoing.value = notice
	}

	fun actionIntent(context: Context, notificationId: Int, action: NotificationAction): PendingIntent {
		val intent = Intent(context, NotificationActionReceiver::class.java)
			.setAction(ActionPrefix + notificationId + ":" + action.kind)
			.putExtra(ExtraKind, action.kind)
			.putExtra(ExtraNotificationId, notificationId)
		when (action) {
			is NotificationAction.Approve -> intent.putExtra(ExtraRequestId, action.requestId)
			is NotificationAction.Deny -> intent.putExtra(ExtraRequestId, action.requestId)
			is NotificationAction.CancelTransfer -> intent.putExtra(ExtraTransferId, action.transferId.toLong())
		}
		return PendingIntent.getBroadcast(
			context,
			intent.action.hashCode(),
			intent,
			PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
		)
	}

	/** The foreground service notification: plain while idle, live progress while receiving. */
	fun runtimeNotification(context: Context, notice: OngoingTransferNotice?): Notification {
		val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
		val contentIntent = launchIntent?.let {
			PendingIntent.getActivity(context, RuntimeNotificationId, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
		}
		val builder = NotificationCompat.Builder(context, RuntimeChannelId)
			.setSmallIcon(R.drawable.ic_stat_vnidrop)
			.setOngoing(true)
			.setOnlyAlertOnce(true)
			.setShowWhen(false)
			.setContentIntent(contentIntent)
		if (notice == null) {
			return builder.setContentTitle(context.applicationInfo.loadLabel(context.packageManager)).build()
		}
		val fraction = notice.fraction
		val style = NotificationCompat.ProgressStyle()
			.setStyledByProgress(true)
			.setProgressSegments(listOf(NotificationCompat.ProgressStyle.Segment(ProgressMax)))
		if (fraction == null) style.setProgressIndeterminate(true) else style.setProgress((fraction * ProgressMax).toInt())
		builder
			.setContentTitle(notice.title)
			.setContentText(notice.text)
			.setCategory(NotificationCompat.CATEGORY_PROGRESS)
			.setStyle(style)
			// Promoted ongoing notifications become Live Updates on Android 16: the percent shows as a status bar chip.
			.setRequestPromotedOngoing(true)
			.addAction(0, notice.cancelLabel, actionIntent(context, RuntimeNotificationId, NotificationAction.CancelTransfer(notice.transferId)))
		notice.percent?.let(builder::setShortCriticalText)
		return builder.build()
	}

	/** Replaces the runtime notice once Android has stopped the service for its background limit. */
	fun showPaused(context: Context, title: String, body: String) {
		if (runtimeServiceRunning) return
		val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
		val contentIntent = launchIntent?.let {
			PendingIntent.getActivity(context, RuntimeNotificationId, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
		}
		ensureRuntimeChannel(context)
		val notification = NotificationCompat.Builder(context, RuntimeChannelId)
			.setSmallIcon(R.drawable.ic_stat_vnidrop)
			.setContentTitle(title)
			.setContentText(body)
			.setStyle(NotificationCompat.BigTextStyle().bigText(body))
			.setOnlyAlertOnce(true)
			.setAutoCancel(true)
			.setContentIntent(contentIntent)
			.build()
		runCatching { context.getSystemService(NotificationManager::class.java).notify(RuntimeNotificationId, notification) }
	}

	fun ensureRuntimeChannel(context: Context) {
		context.getSystemService(NotificationManager::class.java).createNotificationChannel(
			NotificationChannel(RuntimeChannelId, context.applicationInfo.loadLabel(context.packageManager), NotificationManager.IMPORTANCE_LOW),
		)
	}

	/** Re-posts the runtime notification, or removes it when nothing needs to show. */
	fun refreshRuntimeNotification(context: Context, notice: OngoingTransferNotice?) {
		val manager = context.getSystemService(NotificationManager::class.java)
		ensureRuntimeChannel(context)
		runCatching {
			when {
				notice != null || runtimeServiceRunning -> manager.notify(RuntimeNotificationId, runtimeNotification(context, notice))
				else -> manager.cancel(RuntimeNotificationId)
			}
		}
	}

	private val NotificationAction.kind: String
		get() = when (this) {
			is NotificationAction.Approve -> KindApprove
			is NotificationAction.Deny -> KindDeny
			is NotificationAction.CancelTransfer -> KindCancel
		}

	internal fun actionFrom(intent: Intent): NotificationAction? {
		val requestId = intent.getStringExtra(ExtraRequestId)
		return when (intent.getStringExtra(ExtraKind)) {
			KindApprove -> requestId?.let(NotificationAction::Approve)
			KindDeny -> requestId?.let(NotificationAction::Deny)
			KindCancel -> intent.getLongExtra(ExtraTransferId, -1L).takeIf { it >= 0 }?.let { NotificationAction.CancelTransfer(it.toULong()) }
			else -> null
		}
	}

	private const val ActionPrefix = "com.vnidrop.app.notification-action:"
	private const val ExtraKind = "kind"
	const val ExtraNotificationId = "notification-id"
	private const val ExtraRequestId = "request-id"
	private const val ExtraTransferId = "transfer-id"
	private const val KindApprove = "approve"
	private const val KindDeny = "deny"
	private const val KindCancel = "cancel"
	private const val ProgressMax = 1000
}

internal enum class NotificationActionOutcome {
	/** The running app acts on it; the coordinator dismisses the notification once decided. */
	Deliver,
	/** Allow while locked, before Android 12 could demand unlock: open VniDrop to decide there. */
	OpenApp,
	/** No app is running to act: the request belonged to a process that has ended. */
	DiscardStale,
}

/**
 * Decides what a notification button may do. A locked device never approves: from Android 12
 * the Allow action requires unlock before it fires, and earlier versions open the app instead
 * of silently ignoring the tap. Nothing is queued for later, because a decision must be made
 * against the request as it stands when the app runs again.
 */
internal fun notificationActionOutcome(
	action: NotificationAction,
	deviceLocked: Boolean,
	hasCollector: Boolean,
): NotificationActionOutcome = when {
	!hasCollector -> NotificationActionOutcome.DiscardStale
	action is NotificationAction.Approve && deviceLocked -> NotificationActionOutcome.OpenApp
	else -> NotificationActionOutcome.Deliver
}

class NotificationActionReceiver : BroadcastReceiver() {
	override fun onReceive(context: Context, intent: Intent) {
		val action = AndroidTransferNotifications.actionFrom(intent) ?: return
		val locked = context.getSystemService(KeyguardManager::class.java)?.isDeviceLocked != false
		when (notificationActionOutcome(action, locked, AndroidTransferNotifications.hasActionCollector)) {
			NotificationActionOutcome.Deliver -> AndroidTransferNotifications.emit(action)
			NotificationActionOutcome.OpenApp -> context.packageManager.getLaunchIntentForPackage(context.packageName)
				?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
				?.let(context::startActivity)
			NotificationActionOutcome.DiscardStale -> {
				val id = intent.getIntExtra(AndroidTransferNotifications.ExtraNotificationId, 0)
				// The runtime notification belongs to the foreground service, which owns it.
				if (id != 0 && id != AndroidTransferNotifications.RuntimeNotificationId) {
					context.getSystemService(NotificationManager::class.java).cancel(id)
				}
			}
		}
	}
}
