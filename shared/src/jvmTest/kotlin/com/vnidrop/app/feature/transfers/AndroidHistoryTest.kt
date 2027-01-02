package com.vnidrop.app.feature.transfers

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.v2.runComposeUiTest
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test
import kotlin.test.assertEquals

@OptIn(ExperimentalTestApi::class)
class AndroidHistoryTest {
	@Test
	fun historyListsFinishedTransfersInBothDirectionsNewestFirst() {
		val transfers = listOf(
			transfer(1, TransferDirection.Send, TransferStatus.Done, updatedAt = 10),
			transfer(2, TransferDirection.Send, TransferStatus.Sharing, updatedAt = 90),
			transfer(3, TransferDirection.Receive, TransferStatus.Failed, updatedAt = 40),
			transfer(4, TransferDirection.Receive, TransferStatus.Receiving, updatedAt = 80),
			transfer(5, TransferDirection.Send, TransferStatus.Stopped, updatedAt = 30),
			transfer(6, TransferDirection.Receive, TransferStatus.Cancelled, updatedAt = 50),
			transfer(7, TransferDirection.Send, TransferStatus.Importing, updatedAt = 70),
			transfer(8, TransferDirection.Receive, TransferStatus.Done, updatedAt = 5),
		)
		assertEquals(listOf(6, 3, 5, 1, 8), transferHistory(transfers).map { it.transferId.toInt() })
	}

	@Test
	fun aTransferJoinsHistoryWhenItFinishes() = runComposeUiTest {
		val transfers = mutableStateOf(listOf(transfer(1, TransferDirection.Send, TransferStatus.Sharing, updatedAt = 1)))
		setContent {
			CompositionLocalProvider(LocalUiPlatform provides UiPlatform.Android) {
				VniDropTheme(isDarkTheme = false) {
					AndroidHistory(
						transfers = transfers.value, events = emptyList(), transferThumbnails = emptyMap(), receiversByTransfer = emptyMap(),
						senderProgress = emptyList(), onOpenSentTransfer = {}, onDeleteSentTransfer = {}, onDeleteReceivedTransfer = {},
						onOpenReceivedTransfer = null,
					)
				}
			}
		}
		onNodeWithText("No finished transfers").assertExists()
		onNodeWithText("Transfer 1").assertDoesNotExist()
		runOnIdle { transfers.value = listOf(transfer(1, TransferDirection.Send, TransferStatus.Done, updatedAt = 2)) }
		onNodeWithText("Transfer 1").assertExists()
		onNodeWithText("Removing an item keeps the received files.").assertExists()
		onNodeWithText("No finished transfers").assertDoesNotExist()
	}

	private fun transfer(id: Int, direction: TransferDirection, status: TransferStatus, updatedAt: Long) = Transfer(
		localId = "local-$id", transferId = id.toULong(), direction = direction, status = status, peerId = null,
		transferName = "Transfer $id", contentHash = "hash-$id", fileCount = 1UL, totalSize = 1_000UL, ticket = null,
		accessPolicy = ShareAccessPolicy.RequireApproval, createdAt = 0, updatedAt = updatedAt,
	)
}
