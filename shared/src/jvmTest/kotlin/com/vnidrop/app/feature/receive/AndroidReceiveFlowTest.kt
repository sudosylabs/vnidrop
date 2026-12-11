package com.vnidrop.app.feature.receive

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.v2.runComposeUiTest
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.CoreState
import com.vnidrop.app.core.FolderAccessStatus
import com.vnidrop.app.core.ReceiveFolder
import com.vnidrop.app.core.ReceiveFolderKind
import com.vnidrop.app.core.TicketInspectionModel
import com.vnidrop.app.core.TransferMetadataModel
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.getString
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_cancel_receive
import vnidrop.shared.generated.resources.button_change_folder
import vnidrop.shared.generated.resources.button_hide
import vnidrop.shared.generated.resources.button_receive_files
import vnidrop.shared.generated.resources.button_retry
import vnidrop.shared.generated.resources.button_scan_again
import vnidrop.shared.generated.resources.button_show_in_files
import vnidrop.shared.generated.resources.common_done
import vnidrop.shared.generated.resources.error_destination_exists
import vnidrop.shared.generated.resources.error_generic
import vnidrop.shared.generated.resources.folder_status_writable
import vnidrop.shared.generated.resources.notifications_receive_failed_title
import vnidrop.shared.generated.resources.progress_downloading
import vnidrop.shared.generated.resources.receive_choose_method_title
import vnidrop.shared.generated.resources.receive_completed
import vnidrop.shared.generated.resources.receive_invitation_unusable_title
import vnidrop.shared.generated.resources.receive_method_file
import vnidrop.shared.generated.resources.receive_steps_title

@OptIn(ExperimentalTestApi::class)
class AndroidReceiveFlowTest {
	private val folder = ReceiveFolder(ReceiveFolderKind.FileSystemPath, "/downloads", "Downloads")
	private val inspection = TicketInspectionModel("collection", TransferMetadataModel(7u, "Holiday photos", "Studio Mac", "hash", 3u, 2048u))
	private val calls = mutableListOf<String>()
	private val callbacks = ReceiveAcquisitionCallbacks(
		onDismiss = { calls += "dismiss" },
		onHide = { calls += "hide" },
		onNameChanged = {},
		onResult = { method, _ -> calls += "result:$method" },
		onReceive = { calls += "receive" },
		onCancelReceive = { calls += "cancel" },
		onChangeFolder = { calls += "folder" },
		onClearOutcome = { calls += "clear" },
		onRetry = { calls += "retry" },
		onRevealFolder = { calls += "reveal" },
	)
	private val actions = object : ReceiveInvitationActions {
		override val fileAvailability = ReceiveMethodAvailability.Available
		override val qrAvailability = ReceiveMethodAvailability.Available
		override fun pickInvitation(onResult: (Result<String>) -> Unit) = onResult(Result.success("file"))
		override fun scanQrCode(onResult: (Result<String>) -> Unit) = onResult(Result.success("qr"))
		override fun cancel() = Unit
	}

	@Test
	fun connectSheetThenReviewThenReceivingWithHideAndCancel() = runComposeUiTest {
		val state = mutableStateOf(ReceiveState(isAcquisitionOpen = true, receiveFolder = folder))
		val core = mutableStateOf(CoreState(isInitialized = true))
		setContent { Acquisition(core.value, state.value) }

		onNodeWithText(Res.string.receive_choose_method_title.value).assertExists()
		onNodeWithText(Res.string.receive_method_file.value).performClick()

		runOnIdle {
			state.value = state.value.copy(ticket = "ticket", inspection = inspection, folderAccessStatus = FolderAccessStatus.Writable)
		}
		onNodeWithText("Studio Mac").assertExists()
		onAllNodesWithText(Res.string.folder_status_writable.value).assertCountEquals(0)
		onNodeWithText(Res.string.button_change_folder.value).performClick()
		onNodeWithText(Res.string.button_receive_files.value).performClick()

		runOnIdle {
			state.value = state.value.copy(isReceiving = true, activeReceiveTransferId = 7u)
			core.value = core.value.copy(events = listOf(downloadEvent(downloaded = 1024, total = 2048)))
		}
		onNodeWithTag("receive-receiving").assertExists()
		onNodeWithText(Res.string.receive_steps_title.value).assertExists()
		// The catalog stores the sign as `%%`; the page must show a single one.
		onNodeWithText("50%").assertExists()
		onAllNodesWithText(Res.string.progress_downloading.value).assertCountEquals(3)
		onNodeWithText(Res.string.button_hide.value).performClick()
		onNodeWithText(Res.string.button_cancel_receive.value).performClick()

		runOnIdle { assertEquals(listOf("result:InvitationFile", "folder", "receive", "hide", "cancel"), calls) }
	}

	@Test
	fun outcomePagesOfferOnlyTheActionsThatApply() = runComposeUiTest {
		val state = mutableStateOf(
			ReceiveState(isAcquisitionOpen = true, outcome = ReceiveOutcome.Received("Holiday photos", 3u, 2048u, folder, canRevealFolder = true)),
		)
		setContent { Acquisition(CoreState(isInitialized = true), state.value) }

		onNodeWithText(Res.string.receive_completed.value).assertExists()
		onNodeWithText(Res.string.button_show_in_files.value).performClick()
		onNodeWithText(Res.string.common_done.value).performClick()

		runOnIdle { state.value = state.value.copy(outcome = ReceiveOutcome.Received("Holiday photos", 3u, 2048u, folder, canRevealFolder = false)) }
		onAllNodesWithText(Res.string.button_show_in_files.value).assertCountEquals(0)

		runOnIdle {
			state.value = state.value.copy(outcome = ReceiveOutcome.DownloadFailed(UiText.Resource(Res.string.error_destination_exists), canRetry = false))
		}
		onNodeWithText(Res.string.notifications_receive_failed_title.value).assertExists()
		onNodeWithText(Res.string.error_destination_exists.value).assertExists()
		onAllNodesWithText(Res.string.button_retry.value).assertCountEquals(0)

		runOnIdle { state.value = state.value.copy(outcome = ReceiveOutcome.DownloadFailed(UiText.Resource(Res.string.error_generic), canRetry = true)) }
		onNodeWithText(Res.string.button_retry.value).performClick()

		runOnIdle {
			state.value = state.value.copy(outcome = ReceiveOutcome.InvitationUnusable(UiText.Resource(Res.string.error_generic), ReceiveMethod.QrCode))
		}
		onNodeWithText(Res.string.receive_invitation_unusable_title.value).assertExists()
		onNodeWithText(Res.string.button_scan_again.value).performClick()

		runOnIdle { assertEquals(listOf("reveal", "dismiss", "retry", "clear", "result:QrCode"), calls) }
	}

	@androidx.compose.runtime.Composable
	private fun Acquisition(core: CoreState, state: ReceiveState) {
		CompositionLocalProvider(LocalUiPlatform provides UiPlatform.Android) {
			VniDropTheme(isDarkTheme = false) {
				AndroidReceiveAcquisition(core, state, WindowClass.Phone, actions, callbacks, messages = null)
			}
		}
	}

	private fun downloadEvent(downloaded: Long, total: Long) = CoreEventModel(
		id = "event", revision = 1u, timestamp = 1, scope = "transfer", transferId = 7u, direction = "receive",
		phase = "download", kind = "progress", dataJson = """{"downloaded":$downloaded,"total_size":$total}""",
	)
}

private val StringResource.value: String get() = runBlocking { getString(this@value) }
