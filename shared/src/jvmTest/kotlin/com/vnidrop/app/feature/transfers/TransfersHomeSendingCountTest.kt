package com.vnidrop.app.feature.transfers

import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.v2.runComposeUiTest
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.core.ReceiverDeliveryStatus
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.SenderProgressModel
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferIdentityModel
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test

@OptIn(ExperimentalTestApi::class)
class TransfersHomeSendingCountTest {
	@Test
	fun theSendingCountSaysItCountsDevices() = runComposeUiTest {
		val receivers = mutableStateOf(listOf(receiver("site")))
		setContent {
			CompositionLocalProvider(LocalUiPlatform provides UiPlatform.Android) {
				VniDropTheme(isDarkTheme = false) {
					TransfersHome(
						transfers = listOf(share), events = emptyList(), transferThumbnails = emptyMap(),
						receiversByTransfer = mapOf(1UL to receivers.value),
						senderProgress = receivers.value.map { SenderProgressModel(TransferIdentityModel.Invitation(1UL), it.progressKey!!, 1UL, 1_000UL) },
						listState = rememberLazyListState(), onSendFiles = {}, onSendFolder = {}, onReceive = {}, onScanQrCode = {}, onOpenInvitation = {},
						onOpenSentTransfer = {}, onShareSentTransfer = {}, onStopSharing = {}, onDeleteSentTransfer = {}, onDeleteReceivedTransfer = {},
					)
				}
			}
		}
		// "Sending to 1" left people asking one what; the count names devices.
		onNodeWithText("Sending to 1 device").assertExists()
		runOnIdle { receivers.value = listOf(receiver("site"), receiver("kitchen")) }
		onNodeWithText("Sending to 2 devices").assertExists()
	}

	private val share = Transfer(
		localId = "local-1", transferId = 1UL, direction = TransferDirection.Send, status = TransferStatus.Sharing, peerId = null,
		transferName = "Market day", contentHash = "hash-1", fileCount = 2UL, totalSize = 4_200_000UL, ticket = null,
		accessPolicy = ShareAccessPolicy.RequireApproval, createdAt = 0, updatedAt = 0,
	)

	private fun receiver(key: String) = ReceiverRequestModel(
		id = "r-$key", transferId = 1UL, remoteEndpointId = "endpoint-$key", transferName = "Market day", receiverName = key,
		receiverDeviceName = null, appVersion = "1", status = ReceiverDeliveryStatus.Accepted, reason = null,
		requestedAt = 0, respondedAt = 0, completedAt = null, progressKey = key,
	)
}
