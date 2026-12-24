package com.vnidrop.app.feature.send

import vnidrop.shared.generated.resources.android_keep_sharing
import vnidrop.shared.generated.resources.windows_stop_sharing_body
import vnidrop.shared.generated.resources.android_stop_sharing_title
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertWidthIsAtLeast
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.v2.runComposeUiTest
import androidx.compose.ui.unit.dp
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.feature.transfers.TransfersHome
import com.vnidrop.app.core.CoreState
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.getString
import vnidrop.shared.generated.resources.*

@OptIn(ExperimentalTestApi::class)
class AndroidSendFlowTest {
	@Test
	fun aReceiverRowShowsItsOutcomeButNeverTheCoreReasonCode() = runComposeUiTest {
		val failed = com.vnidrop.app.core.ReceiverRequestModel(
			id = "r1", transferId = 4u, remoteEndpointId = "peer", transferName = "Site notes",
			receiverName = "Market day", receiverDeviceName = null, appVersion = "1.0",
			status = com.vnidrop.app.core.ReceiverDeliveryStatus.Failed, reason = "repository-error",
			requestedAt = 1, respondedAt = 2, completedAt = null,
		)
		setContent { VniDropTheme(isDarkTheme = false) { ReceiverHistoryPanel(listOf(failed), loading = false) } }

		onNodeWithText("Market day").assertIsDisplayed()
		onAllNodesWithText("repository-error").assertCountEquals(0)
	}

	@Test
	fun longFileNamesStayOnOneLineWithMiddleEllipsis() = runComposeUiTest {
		val name = "CV_Abass_Hammed_McDonalds_Application_September_2026.pdf"
		val screen = mutableStateOf(0)
		setContent {
			Phone {
				if (screen.value == 1) Home(listOf(transfer().copy(transferName = name)))
				else if (screen.value == 2) Home(listOf(transfer().copy(transferName = name, direction = TransferDirection.Receive, status = TransferStatus.Done)))
				else if (screen.value == 3) SendScreen(
					CoreState(isInitialized = true, transfers = listOf(transfer().copy(transferName = name))),
					SendState(selectedTransferId = 9UL), WindowClass.Phone,
					home = {}, onCloseTransferDetails = {}, onCopyTicket = {},
				) else Composer(draft().copy(sources = draft().sources.map { it.copy(displayName = name) }))
			}
		}
		for (page in 0..3) {
			runOnIdle { screen.value = page }
			val layouts = mutableListOf<TextLayoutResult>()
			onNodeWithText(name).performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
			val layout = layouts.single()
			assertEquals(1, layout.lineCount)
			assertEquals(TextOverflow.MiddleEllipsis, layout.layoutInput.overflow)
			assertEquals(name, layout.layoutInput.text.text)
		}
	}

	@Test
	fun composerKeepsSubmitVisibleAndDisablesEditingWhileSubmitting() = runComposeUiTest {
		val state = mutableStateOf(draft())
		var submitted = 0
		setContent {
			Phone {
				Composer(state.value, onSubmit = { submitted++ }, onName = { state.value = state.value.copy(transferName = it) })
			}
		}
		onNodeWithTag("submit-transfer").assertIsDisplayed().assertIsEnabled()
		onNodeWithTag("transfer-name").performScrollTo().performTextReplacement("")
		onNodeWithTag("submit-transfer").assertIsDisplayed().assertIsNotEnabled()
		onNodeWithTag("transfer-name").performTextReplacement("Trip photos")
		onNodeWithTag("submit-transfer").performClick()
		runOnIdle {
			assertEquals(1, submitted)
			state.value = state.value.copy(isSubmitting = true)
		}
		onNodeWithTag("submit-transfer").assertIsNotEnabled()
		onNodeWithContentDescription(Res.string.button_back.value).assertIsNotEnabled()
		onNodeWithTag("transfer-name").performScrollTo().assertIsNotEnabled()
	}

	@Test
	fun targetedDraftKeepsReceiverAndOmitsInvitationControls() = runComposeUiTest {
		setContent {
			Phone {
				Composer(draft().copy(destination = TransferDraftDestination.Targeted(LockedSavedDevice("peer", "Office laptop"))))
			}
		}
		onNodeWithText("Office laptop", substring = true).performScrollTo().assertIsDisplayed()
		onAllNodesWithText(Res.string.field_sender_name.value).assertCountEquals(0)
		onAllNodesWithText(Res.string.send_access_title.value).assertCountEquals(0)
		onNodeWithTag("submit-transfer").assertIsDisplayed().assertIsEnabled()
	}

	@Test
	fun removingLastFileReturnsToSourceChoicesWithoutClosingComposer() = runComposeUiTest {
		val state = mutableStateOf(draft())
		var picked = 0
		setContent {
			Phone {
				Composer(
					state.value,
					onRemove = { state.value = state.value.copy(sources = emptyList(), transferName = "") },
					onFiles = { picked++ },
				)
			}
		}
		onNodeWithContentDescription(Res.string.button_remove_file.value).performClick()
		onNodeWithText(Res.string.send_choose_file_body.value).assertIsDisplayed()
		onNodeWithText(Res.string.button_choose_files.value).performClick()
		runOnIdle { assertEquals(1, picked) }
	}

	@Test
	fun detailsBackReturnsToListAndDeletionRequiresConfirmation() = runComposeUiTest {
		val state = mutableStateOf(SendState())
		var deleted = 0
		setContent {
			Phone {
				SendScreen(
					coreState = CoreState(isInitialized = true, transfers = listOf(transfer())),
					state = state.value, windowClass = WindowClass.Phone,
					home = { Home(listOf(transfer()), it) { id -> state.value = state.value.copy(selectedTransferId = id) } },
					onCopyTicket = {},
					onCloseTransferDetails = { state.value = SendState() },
					onRequestDelete = { state.value = state.value.copy(isDeleteConfirmationOpen = true, deleteTargetTransferId = 9UL) },
					onDismissDelete = { state.value = state.value.copy(isDeleteConfirmationOpen = false) },
					onConfirmDelete = { deleted++ },
				)
			}
		}
		onNodeWithText("Photos").performClick()
		onNodeWithText(Res.string.invitation_scan_hint.value).assertIsDisplayed()
		onNodeWithContentDescription(Res.string.button_back.value).performClick()
		onNodeWithTag("transfers-fab").assertIsDisplayed()
		onNodeWithText("Photos").performClick()
		onNodeWithContentDescription(Res.string.button_more_actions.value).performClick()
		onNodeWithTag("transfer-delete-action").performClick()
		onNodeWithText(Res.string.transfer_delete_title.value).assertIsDisplayed()
		runOnIdle { assertEquals(0, deleted) }
		onNodeWithText(Res.string.button_cancel.value).performClick()
		onNodeWithContentDescription(Res.string.button_back.value).assertIsDisplayed()
		runOnIdle { assertEquals(0, deleted) }
	}

	@Test
	fun returningFromDetailsPreservesListPosition() = runComposeUiTest {
		val state = mutableStateOf(SendState())
		val transfers = (1..30).map { transfer().copy(localId = "local-$it", transferId = it.toULong(), transferName = "Transfer $it") }
		setContent {
			Phone {
				SendScreen(
					CoreState(isInitialized = true, transfers = transfers), state.value, WindowClass.Phone,
					home = { Home(transfers, it) { id -> state.value = state.value.copy(selectedTransferId = id) } },
					onCopyTicket = {},
					onCloseTransferDetails = { state.value = SendState() },
				)
			}
		}
		// Items: the "In progress" header, then 30 rows.
		onNodeWithTag("transfers-list").performScrollToIndex(30)
		onNodeWithText("Transfer 30").performClick()
		onNodeWithContentDescription(Res.string.button_back.value).performClick()
		onNodeWithText("Transfer 30").assertIsDisplayed()
		onAllNodesWithText("Transfer 1").assertCountEquals(0)
	}

	@Test
	fun homeActionMenuOffersEveryWayToStartATransfer() = runComposeUiTest {
		val calls = mutableListOf<String>()
		setContent {
			Phone {
				Home(
					listOf(transfer()),
					onSend = { calls += "files" },
					onSendFolder = { calls += "folder" },
					onScan = { calls += "scan" },
					onOpenInvitation = { calls += "invitation" },
				)
			}
		}
		onAllNodesWithText(Res.string.button_send_folder.value).assertCountEquals(0)
		onNodeWithTag("transfers-fab").performClick()
		onNodeWithText(Res.string.button_send_folder.value).assertIsDisplayed().performClick()
		onNodeWithTag("transfers-fab").performClick()
		onNodeWithText(Res.string.receive_method_scan.value).performClick()
		onNodeWithTag("transfers-fab").performClick()
		onNodeWithText(Res.string.button_open_invitation.value).performClick()
		onNodeWithTag("transfers-fab").performClick()
		onNodeWithText(Res.string.button_send_files.value).performClick()
		runOnIdle { assertEquals(listOf("folder", "scan", "invitation", "files"), calls) }
	}

	@Test
	fun emptyHomeOffersSendAndReceiveWithoutTheActionMenu() = runComposeUiTest {
		var sent = 0
		var received = 0
		setContent {
			Phone { Home(emptyList(), onSend = { sent++ }, onReceive = { received++ }) }
		}
		onAllNodesWithTag("transfers-fab").assertCountEquals(0)
		onNodeWithText(Res.string.button_send_files.value).assertIsDisplayed().performClick()
		onNodeWithText(Res.string.nav_receive.value).assertIsDisplayed().performClick()
		runOnIdle {
			assertEquals(1, sent)
			assertEquals(1, received)
		}
	}

	@Test
	fun stoppingFromDetailsAsksForConfirmationFirst() = runComposeUiTest {
		val state = mutableStateOf(SendState(selectedTransferId = 9UL))
		var stopped = 0
		setContent {
			Phone {
				SendScreen(
					CoreState(isInitialized = true, transfers = listOf(transfer())), state.value, WindowClass.Phone,
					home = {}, onCopyTicket = {}, onCloseTransferDetails = {},
					onStopSharing = { state.value = state.value.copy(stopTargetTransferId = it) },
					onDismissStopSharing = { state.value = state.value.copy(stopTargetTransferId = null) },
					onConfirmStopSharing = { stopped++; state.value = state.value.copy(stopTargetTransferId = null) },
				)
			}
		}
		onNodeWithTag("transfer-stop-sharing-action").assertIsDisplayed().performClick()
		onNodeWithText(Res.string.android_stop_sharing_title.value).assertIsDisplayed()
		onNodeWithText(Res.string.windows_stop_sharing_body.value).assertIsDisplayed()
		onNodeWithText(Res.string.android_keep_sharing.value).performClick()
		onAllNodesWithText(Res.string.android_stop_sharing_title.value).assertCountEquals(0)
		runOnIdle { assertEquals(0, stopped) }

		onNodeWithTag("transfer-stop-sharing-action").performClick()
		onNodeWithTag("confirm-stop-sharing").performClick()
		runOnIdle { assertEquals(1, stopped) }
	}

	@Test
	fun transferPageCarriesTheInvitationAndChangesWhoCanReceive() = runComposeUiTest {
		val state = mutableStateOf(SendState(selectedTransferId = 9UL))
		val core = mutableStateOf(CoreState(isInitialized = true, transfers = listOf(transfer())))
		val changes = mutableListOf<Pair<ULong, ShareAccessPolicy>>()
		setContent {
			Phone {
				SendScreen(
					core.value, state.value, WindowClass.Phone,
					home = { Home(core.value.transfers, it) }, onCopyTicket = {},
					onCloseTransferDetails = { state.value = SendState() },
					onAccessPolicyChange = { id, policy ->
						changes += id to policy
						core.value = core.value.copy(transfers = core.value.transfers.map { it.copy(accessPolicy = policy) })
					},
				)
			}
		}
		waitUntil(timeoutMillis = 5_000) {
			onAllNodesWithContentDescription(Res.string.transfer_qr_accessibility.value).fetchSemanticsNodes().isNotEmpty()
		}
		// Extra padding here shrinks a dense code until cameras struggle with it.
		onNodeWithContentDescription(Res.string.transfer_qr_accessibility.value).assertWidthIsAtLeast(216.dp)
		onNodeWithText(Res.string.invitation_scan_hint.value).assertIsDisplayed()
		onNodeWithTag("android-transfer-details").performScrollToNode(hasText(Res.string.android_no_one_asked.value))
		onAllNodesWithText(Res.string.send_access_anyone_warning.value).assertCountEquals(0)
		onNodeWithContentDescription(Res.string.button_more_actions.value).performClick()
		onNodeWithTag("transfer-access-AnyoneWithTransfer").performClick()
		runOnIdle { assertEquals(listOf(9UL to ShareAccessPolicy.AnyoneWithTransfer), changes) }
		onNodeWithTag("android-transfer-details").performScrollToNode(hasText(Res.string.send_access_anyone_warning.value))
		onNodeWithText(Res.string.send_access_anyone_warning.value).assertIsDisplayed()

		onNodeWithContentDescription(Res.string.button_back.value).performClick()
		onNodeWithTag("transfers-fab").assertIsDisplayed()
		runOnIdle { assertEquals(null, state.value.selectedTransferId) }
	}

	@Test
	fun composerCollapsesLongSelectionsAndWarnsForOpenAccess() = runComposeUiTest {
		val sources = (1..6).map { TransferDraftSource(DraftSourceId("s$it"), "file-$it.txt", 10UL, null, false) }
		val state = mutableStateOf(draft().copy(sources = sources))
		setContent {
			Phone {
				TransferComposer(
					true, state.value, WindowClass.Phone,
					onSelectFile = {}, onSelectFolder = {}, onClearFile = {}, onRemoveFile = {},
					onTransferNameChanged = {}, onSenderNameChanged = {},
					onAccessPolicyChanged = { state.value = state.value.copy(accessPolicy = it) }, onSubmit = {},
				)
			}
		}
		onNodeWithText("6 files · 60 B").assertIsDisplayed()
		onAllNodesWithText(Res.string.field_sender_name.value).assertCountEquals(0)
		onAllNodesWithText("file-5.txt").assertCountEquals(0)
		onNodeWithText(Res.string.send_more_count.value(2)).performClick()
		onNodeWithText("file-6.txt").performScrollTo().assertIsDisplayed()

		onAllNodesWithText(Res.string.send_access_anyone_warning.value).assertCountEquals(0)
		onNode(hasScrollToNodeAction()).performScrollToNode(hasText(Res.string.send_access_anyone.value))
		onNodeWithText(Res.string.send_access_anyone.value).performClick()
		onNodeWithText(Res.string.send_access_anyone_warning.value).performScrollTo().assertIsDisplayed()
	}

	@Composable
	private fun Home(
		transfers: List<Transfer>,
		listState: LazyListState? = null,
		onSend: () -> Unit = {},
		onReceive: () -> Unit = {},
		onSendFolder: () -> Unit = {},
		onScan: () -> Unit = {},
		onOpenInvitation: () -> Unit = {},
		onOpen: (ULong) -> Unit = {},
	) {
		TransfersHome(
			transfers = transfers, events = emptyList(), transferThumbnails = emptyMap(), receiversByTransfer = emptyMap(),
			listState = listState ?: rememberLazyListState(), onSendFiles = onSend, onSendFolder = onSendFolder, onReceive = onReceive,
			onScanQrCode = onScan, onOpenInvitation = onOpenInvitation,
			onOpenSentTransfer = onOpen, onShareSentTransfer = {}, onStopSharing = {},
			onDeleteSentTransfer = {}, onDeleteReceivedTransfer = {},
		)
	}

	@Composable
	private fun Phone(content: @Composable () -> Unit) {
		CompositionLocalProvider(LocalUiPlatform provides UiPlatform.Android) {
			VniDropTheme(isDarkTheme = false) { Box(Modifier.size(393.dp, 640.dp)) { content() } }
		}
	}

	@Composable
	private fun Composer(
		state: TransferDraftState,
		onSubmit: () -> Unit = {},
		onName: (String) -> Unit = {},
		onRemove: (DraftSourceId) -> Unit = {},
		onFiles: () -> Unit = {},
	) {
		TransferComposer(
			true, state, WindowClass.Phone,
			onSelectFile = onFiles, onSelectFolder = {}, onClearFile = {}, onRemoveFile = onRemove,
			onTransferNameChanged = onName, onSenderNameChanged = {}, onAccessPolicyChanged = {}, onSubmit = onSubmit,
		)
	}

	private fun draft() = TransferDraftState(
		destination = TransferDraftDestination.Invitation,
		sources = listOf(TransferDraftSource(DraftSourceId("source"), "Photos from the weekend.zip", 1536UL, null, false)),
		transferName = "Photos", senderName = "My phone",
	)

	private fun transfer() = Transfer(
		localId = "local-9", transferId = 9UL, direction = TransferDirection.Send, status = TransferStatus.Sharing,
		peerId = null, transferName = "Photos", contentHash = "hash", fileCount = 1UL, totalSize = 1536UL,
		ticket = "ticket", accessPolicy = ShareAccessPolicy.RequireApproval, createdAt = 1L, updatedAt = 1L,
	)
}

private val StringResource.value: String get() = runBlocking { getString(this@value) }
private fun StringResource.value(vararg args: Any): String = runBlocking { getString(this@value, *args) }
