package com.vnidrop.app.notifications

import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.state.shortPeerId
import org.jetbrains.compose.resources.getPluralString
import org.jetbrains.compose.resources.getString
import vnidrop.shared.generated.resources.android_notify_from_progress
import vnidrop.shared.generated.resources.android_notify_wants_receive
import vnidrop.shared.generated.resources.android_notify_request_public
import vnidrop.shared.generated.resources.approval_endpoint_id
import vnidrop.shared.generated.resources.format_separated_pair
import vnidrop.shared.generated.resources.button_cancel
import vnidrop.shared.generated.resources.format_percent
import vnidrop.shared.generated.resources.ios_allow_body
import vnidrop.shared.generated.resources.button_refuse
import vnidrop.shared.generated.resources.button_approve
import vnidrop.shared.generated.resources.live_activity_receiving_from
import vnidrop.shared.generated.resources.notifications_progress_receiving_title
import vnidrop.shared.generated.resources.progress_receiving
import vnidrop.shared.generated.resources.saved_devices_transfer_progress
import vnidrop.shared.generated.resources.transfer_file_count
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.approval_nearby_device
import vnidrop.shared.generated.resources.notifications_receive_completed_body
import vnidrop.shared.generated.resources.notifications_receive_completed_title
import vnidrop.shared.generated.resources.notifications_receive_failed_body
import vnidrop.shared.generated.resources.notifications_receive_failed_title
import vnidrop.shared.generated.resources.notifications_receiver_completed_body
import vnidrop.shared.generated.resources.notifications_receiver_completed_title
import vnidrop.shared.generated.resources.notifications_receiver_failed_body
import vnidrop.shared.generated.resources.notifications_receiver_failed_title
import vnidrop.shared.generated.resources.notifications_send_failed_body
import vnidrop.shared.generated.resources.notifications_send_failed_title
import vnidrop.shared.generated.resources.pairing_request_body
import vnidrop.shared.generated.resources.pairing_request_title
import vnidrop.shared.generated.resources.receive_unknown_transfer
import vnidrop.shared.generated.resources.targeted_offer_body
import vnidrop.shared.generated.resources.targeted_offer_title

internal data class NotificationText(
	val title: String,
	val body: String,
	val lockScreenTitle: String? = null,
)

internal interface NotificationTextFormatter {
	/** [deviceId] is the requester's full endpoint ID; the text shows only a short prefix of it. */
	suspend fun approvalRequest(receiver: String?, deviceId: String, transferName: String, size: TransferSize?): NotificationText

	suspend fun ongoingReceive(receive: OngoingReceive): OngoingTransferNotice

	suspend fun deny(): String

	suspend fun allow(): String

	suspend fun transfer(plan: PlannedTransferNotification): NotificationText

	suspend fun savedDevice(plan: PlannedSavedDeviceNotification): NotificationText
}

internal object LocalizedNotificationTextFormatter : NotificationTextFormatter {
	override suspend fun approvalRequest(receiver: String?, deviceId: String, transferName: String, size: TransferSize?): NotificationText {
		val displayReceiver = receiver ?: getString(Res.string.approval_nearby_device)
		val detail = size?.let { "${getPluralString(Res.plurals.transfer_file_count, it.fileCount.toInt(), it.fileCount.toInt())}, ${formatBytes(it.totalBytes)}" }
			?: getString(Res.string.ios_allow_body)
		// Names are chosen by the requester, so two can match; the ID prefix matches the request in the app.
		val id = getString(Res.string.approval_endpoint_id, shortPeerId(deviceId))
		return NotificationText(
			title = getString(Res.string.android_notify_wants_receive, displayReceiver, transferName),
			body = getString(Res.string.format_separated_pair, detail, id),
			lockScreenTitle = getString(Res.string.android_notify_request_public),
		)
	}

	override suspend fun deny(): String = getString(Res.string.button_refuse)

	override suspend fun allow(): String = getString(Res.string.button_approve)

	override suspend fun ongoingReceive(receive: OngoingReceive): OngoingTransferNotice {
		val progress = receive.verifiedBytes?.let { getString(Res.string.saved_devices_transfer_progress, formatBytes(it), formatBytes(receive.totalBytes)) }
		val text = when {
			receive.sender != null && progress != null -> getString(Res.string.android_notify_from_progress, receive.sender, progress)
			receive.sender != null -> getString(Res.string.live_activity_receiving_from, receive.sender)
			else -> progress ?: getString(Res.string.progress_receiving)
		}
		return OngoingTransferNotice(
			transferId = receive.transferId,
			title = getString(Res.string.notifications_progress_receiving_title, receive.transferName ?: getString(Res.string.receive_unknown_transfer)),
			text = text,
			fraction = receive.fraction,
			percent = receive.fraction?.let { getString(Res.string.format_percent, (it * 100).toInt()).replace("%%", "%") },
			cancelLabel = getString(Res.string.button_cancel),
		)
	}

	override suspend fun transfer(plan: PlannedTransferNotification): NotificationText {
		val transferName = plan.transferName ?: getString(Res.string.receive_unknown_transfer)
		return when (plan.kind) {
			TransferNotificationKind.SendFailed -> NotificationText(
				getString(Res.string.notifications_send_failed_title),
				getString(Res.string.notifications_send_failed_body, transferName),
			)
			TransferNotificationKind.ReceiveCompleted -> NotificationText(
				getString(Res.string.notifications_receive_completed_title),
				getString(Res.string.notifications_receive_completed_body, transferName),
			)
			TransferNotificationKind.ReceiveFailed -> NotificationText(
				getString(Res.string.notifications_receive_failed_title),
				getString(Res.string.notifications_receive_failed_body, transferName),
			)
			TransferNotificationKind.ReceiverCompleted -> {
				val receiver = plan.receiver ?: getString(Res.string.approval_nearby_device)
				NotificationText(
					getString(Res.string.notifications_receiver_completed_title),
					getString(Res.string.notifications_receiver_completed_body, receiver, transferName),
				)
			}
			TransferNotificationKind.ReceiverFailed -> {
				val receiver = plan.receiver ?: getString(Res.string.approval_nearby_device)
				NotificationText(
					getString(Res.string.notifications_receiver_failed_title),
					getString(Res.string.notifications_receiver_failed_body, receiver, transferName),
				)
			}
		}
	}

	override suspend fun savedDevice(plan: PlannedSavedDeviceNotification): NotificationText {
		val device = plan.deviceName ?: getString(Res.string.approval_nearby_device)
		val transferName = plan.transferName ?: getString(Res.string.receive_unknown_transfer)
		return when (plan.kind) {
			SavedDeviceNotificationKind.PairingRequest -> NotificationText(
				getString(Res.string.pairing_request_title),
				getString(Res.string.pairing_request_body, device),
			)
			SavedDeviceNotificationKind.TargetedOffer -> NotificationText(
				getString(Res.string.targeted_offer_title),
				getString(Res.string.targeted_offer_body, device, transferName),
			)
			SavedDeviceNotificationKind.TargetedReceiveCompleted -> NotificationText(
				getString(Res.string.notifications_receive_completed_title),
				getString(Res.string.notifications_receive_completed_body, transferName),
			)
			SavedDeviceNotificationKind.TargetedReceiveFailed -> NotificationText(
				getString(Res.string.notifications_receive_failed_title),
				getString(Res.string.notifications_receive_failed_body, transferName),
			)
			SavedDeviceNotificationKind.TargetedSendCompleted -> NotificationText(
				getString(Res.string.notifications_receiver_completed_title),
				getString(Res.string.notifications_receiver_completed_body, device, transferName),
			)
			SavedDeviceNotificationKind.TargetedSendFailed -> NotificationText(
				getString(Res.string.notifications_receiver_failed_title),
				getString(Res.string.notifications_receiver_failed_body, device, transferName),
			)
		}
	}
}
