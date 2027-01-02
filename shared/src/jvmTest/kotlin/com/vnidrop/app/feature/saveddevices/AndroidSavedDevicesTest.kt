package com.vnidrop.app.feature.saveddevices

import kotlin.test.assertTrue
import androidx.compose.ui.unit.dp
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.Modifier
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.Box
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.v2.runComposeUiTest
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.core.DeviceRelationshipModel
import com.vnidrop.app.core.DeviceRelationshipStateModel
import com.vnidrop.app.core.PairingEligibilityModel
import com.vnidrop.app.core.PendingTargetedOfferModel
import com.vnidrop.app.core.SavedDeviceModel
import com.vnidrop.app.core.TargetedTransferStateModel
import com.vnidrop.app.feature.transfers.TransfersHome
import com.vnidrop.app.feature.transfers.androidHomeHero
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.getString
import vnidrop.shared.generated.resources.android_forget_device
import vnidrop.shared.generated.resources.field_name
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_details
import vnidrop.shared.generated.resources.offer_accept
import vnidrop.shared.generated.resources.offer_decline
import vnidrop.shared.generated.resources.pairing_accept
import vnidrop.shared.generated.resources.pairing_decline
import vnidrop.shared.generated.resources.pairing_request_title
import vnidrop.shared.generated.resources.saved_devices_accept_pairing_action
import vnidrop.shared.generated.resources.saved_devices_forget_action
import vnidrop.shared.generated.resources.saved_devices_forget_confirm_title
import vnidrop.shared.generated.resources.saved_devices_label_action
import vnidrop.shared.generated.resources.button_retry
import vnidrop.shared.generated.resources.saved_devices_pending_outgoing
import vnidrop.shared.generated.resources.saved_devices_remember_action
import vnidrop.shared.generated.resources.saved_devices_transfer_cancel
import vnidrop.shared.generated.resources.saved_devices_transfer_delete
import vnidrop.shared.generated.resources.saved_devices_transfer_resume
import vnidrop.shared.generated.resources.status_pending
import vnidrop.shared.generated.resources.transfer_interrupted_title
import vnidrop.shared.generated.resources.windows_blocked_devices
import vnidrop.shared.generated.resources.windows_no_blocked_devices
import vnidrop.shared.generated.resources.windows_unblock

@OptIn(ExperimentalTestApi::class)
class AndroidSavedDevicesTest {
	private val calls = mutableListOf<String>()

	@Test
	fun listPutsDecisionsFirstAndSummarisesEachSavedDevice() = runComposeUiTest {
		setContent {
			Android {
				Screen(
					SavedDevicesState(
						isLoading = false,
						savedDevices = listOf(device("laptop", "Lena’s ThinkPad")),
						eligibilities = listOf(eligibility("ipad", "Kitchen iPad")),
						pendingRelationships = listOf(relationship("mac", DeviceRelationshipStateModel.PendingIncoming), relationship("tablet", DeviceRelationshipStateModel.PendingOutgoing)),
						targetedTransfers = listOf(
							transfer("t1", "laptop", TargetedTransferStateModel.Interrupted, listOf(SavedDeviceTransferAction.Resume, SavedDeviceTransferAction.Cancel)),
							transfer("t2", "laptop", TargetedTransferStateModel.AwaitingApproval, listOf(SavedDeviceTransferAction.Cancel)),
						),
					),
				)
			}
		}
		onNodeWithText("1 interrupted · 1 waiting for approval").assertExists()
		onNodeWithText(Res.string.saved_devices_pending_outgoing.value).assertExists()
		onNodeWithText(Res.string.status_pending.value).assertExists()
		onNodeWithText(Res.string.saved_devices_accept_pairing_action.value).performClick()
		onNodeWithText(Res.string.saved_devices_remember_action.value).performClick()
		runOnIdle { assertEquals(listOf("accept:mac", "remember:ipad"), calls) }
	}

	@Test
	fun retryUsesThePendingPeerWithoutOfferingAnotherRememberDecision() = runComposeUiTest {
		val snapshot = SavedDevicesReadModel().derive(
			SavedDevicesReadInputs(
				eligibilities = listOf(eligibility("tablet", "Tablet")),
				relationships = listOf(relationship("tablet", DeviceRelationshipStateModel.PendingOutgoing)),
			),
		)
		setContent {
			Android {
				Screen(
					SavedDevicesState(
						isLoading = false,
						eligibilities = snapshot.eligibilities,
						pendingRelationships = snapshot.pendingRelationships,
						retryPeerIds = snapshot.retryPeerIds,
					),
				)
			}
		}
		onAllNodesWithText(Res.string.saved_devices_remember_action.value).assertCountEquals(0)
		onNodeWithText(Res.string.button_retry.value).performClick()
		runOnIdle { assertEquals(listOf("remember:tablet"), calls) }
	}

	@Test
	fun severalSessionsForOnePeerRenderOneDecisionThroughTheReadModel() = runComposeUiTest {
		val snapshot = SavedDevicesReadModel().derive(
			SavedDevicesReadInputs(
				eligibilities = listOf(
					PairingEligibilityModel("ipad", "Market day", "s1", 1u, 1, 9),
					PairingEligibilityModel("ipad", "Market day", "s2", 1u, 2, 9),
					PairingEligibilityModel("mac", "Site laptop", "s3", 1u, 3, 9),
				),
				relationships = listOf(relationship("mac", DeviceRelationshipStateModel.PendingIncoming)),
			),
		)
		setContent {
			Android {
				Screen(
					SavedDevicesState(
						isLoading = false,
						eligibilities = snapshot.eligibilities,
						pendingRelationships = snapshot.pendingRelationships,
					),
				)
			}
		}
		onAllNodesWithText(Res.string.saved_devices_remember_action.value).assertCountEquals(1)
		onAllNodesWithText(Res.string.saved_devices_accept_pairing_action.value).assertCountEquals(1)
		onNodeWithText("Site laptop").assertExists()
	}

	@Test
	fun blockedDevicesAreListedByIdWithUnblock() = runComposeUiTest {
		val peer = "a".repeat(64)
		setContent { Android { Screen(SavedDevicesState(isLoading = false, blockedPeerIds = listOf(peer))) } }
		onNodeWithText(Res.string.windows_blocked_devices.value).assertExists()
		onNodeWithText(peer).assertExists()
		onNodeWithText(Res.string.windows_unblock.value).performClick()
		runOnIdle { assertEquals(listOf("unblock:$peer"), calls) }
	}

	@Test
	fun noBlockedDevicesIsOnlyClaimedAfterASuccessfulRead() = runComposeUiTest {
		val state = mutableStateOf(SavedDevicesState(isLoading = false, loadFailed = true, savedDevices = listOf(device("laptop", "Site laptop"))))
		setContent { Android { Screen(state.value) } }
		onNodeWithText(Res.string.windows_no_blocked_devices.value).assertDoesNotExist()
		state.value = state.value.copy(loadFailed = false)
		waitForIdle()
		onNodeWithTag("android-saved-devices").performScrollToNode(hasText(Res.string.windows_no_blocked_devices.value))
		onNodeWithText(Res.string.windows_no_blocked_devices.value).assertExists()
	}

	@Test
	fun detailsOfferLabelForgetAndOneTonalActionPerTransfer() = runComposeUiTest {
		val state = mutableStateOf(
			SavedDevicesState(
				isLoading = false,
				savedDevices = listOf(device("laptop", "Lena’s ThinkPad")),
				targetedTransfers = listOf(
					transfer("t1", "laptop", TargetedTransferStateModel.Interrupted, listOf(SavedDeviceTransferAction.Resume, SavedDeviceTransferAction.Cancel)),
					transfer("t2", "laptop", TargetedTransferStateModel.Completed, listOf(SavedDeviceTransferAction.Delete)),
				),
			),
		)
		setContent { Android { Screen(state.value) } }

		// Another screen (the home card's Details) asks for the device; it opens once.
		runOnIdle { state.value = state.value.copy(requestedPeerId = "laptop") }
		onNodeWithText(Res.string.field_name.value).performClick()
		onNodeWithTag("android-saved-device-details").performScrollToNode(hasText(Res.string.saved_devices_transfer_resume.value))
		onNodeWithText(Res.string.saved_devices_transfer_resume.value).performClick()
		onNodeWithTag("android-saved-device-details").performScrollToNode(hasText(Res.string.saved_devices_transfer_cancel.value))
		onNodeWithText(Res.string.saved_devices_transfer_cancel.value).performClick()
		onNodeWithTag("android-saved-device-details").performScrollToNode(hasText(Res.string.saved_devices_transfer_delete.value))
		onNodeWithText(Res.string.saved_devices_transfer_delete.value).performClick()
		onNodeWithTag("android-saved-device-details").performScrollToNode(hasText(Res.string.android_forget_device.value))
		onNodeWithText(Res.string.android_forget_device.value).performClick()
		onNodeWithText(Res.string.saved_devices_forget_confirm_title.value).assertExists()
		runOnIdle { assertEquals(listOf("shown", "label:laptop", "t1:Resume", "t1:Cancel", "t2:Delete"), calls) }
	}

	@Test
	fun offerDialogAndRememberSheetReportBothChoices() = runComposeUiTest {
		val offers = TargetedOfferState(
			pending = listOf(PendingTargetedOfferModel("offer", "mac", "me", "m", "h", "Sketches.zip", 1u, 2048u, 3u, 1)),
			senderDisplayNames = mapOf("mac" to "Studio Mac"),
		)
		val showSheet = mutableStateOf(false)
		setContent {
			Android {
				if (!showSheet.value) TargetedOfferModalHost(offers, onAccept = { calls += "receive:$it" }, onDecline = { calls += "decline:$it" })
				else PairingPromptHost(
					PairingPromptState(PairingPrompt.IncomingRequest("mac", "Studio Mac")),
					onAccept = { calls += "remember" },
					onDecline = { calls += "not-now" },
					onDismiss = {},
				)
			}
		}
		onNodeWithText("1 file · ${formatBytes(2048u)}").assertExists()
		onNodeWithText(Res.string.offer_decline.value).performClick()
		onNodeWithText(Res.string.offer_accept.value).performClick()
		runOnIdle { showSheet.value = true }
		onNodeWithText(Res.string.pairing_request_title.value).assertExists()
		// The sheet may still be sliding in below the test window, so click through semantics.
		onNodeWithText(Res.string.pairing_decline.value).performSemanticsAction(SemanticsActions.OnClick)
		onNodeWithText(Res.string.pairing_accept.value).performSemanticsAction(SemanticsActions.OnClick)
		runOnIdle { assertEquals(listOf("decline:offer", "receive:offer", "not-now", "remember"), calls) }
	}

	@Test
	fun aDecisionKeepsItsButtonsUnderTheNameSoNarrowPhonesDoNotBreakIt() = runComposeUiTest {
		setContent {
			Android {
				Box(Modifier.width(360.dp)) {
					Screen(SavedDevicesState(isLoading = false, eligibilities = listOf(eligibility("ipad", "Kitchen iPad"))))
				}
			}
		}
		val name = onNodeWithText("Kitchen iPad").getUnclippedBoundsInRoot()
		val remember = onNodeWithText(Res.string.saved_devices_remember_action.value).getUnclippedBoundsInRoot()
		assertTrue(name.bottom - name.top < 30.dp, "the name keeps one line: $name")
		assertTrue(remember.top >= name.bottom && remember.left >= name.left, "Remember sits under the name: $name $remember")
	}

	@Test
	fun homeShowsConnectionLostForInterruptedDirectTransfers() = runComposeUiTest {
		val interrupted = mutableStateOf(emptyList<SavedDeviceTransferItem>())
		setContent {
			Android {
				TransfersHome(
					transfers = emptyList(), events = emptyList(), transferThumbnails = emptyMap(), receiversByTransfer = emptyMap(),
					listState = rememberLazyListState(), onSendFiles = {}, onSendFolder = {}, onReceive = {}, onScanQrCode = {}, onOpenInvitation = {}, onOpenSentTransfer = {}, onShareSentTransfer = {},
					onStopSharing = {}, onDeleteSentTransfer = {}, onDeleteReceivedTransfer = {},
					interruptedTransfers = interrupted.value,
					onInterruptedDetails = { calls += "details:$it" },
				)
			}
		}
		onAllNodesWithText(Res.string.transfer_interrupted_title.value).assertCountEquals(0)
		runOnIdle { interrupted.value = listOf(transfer("t1", "laptop", TargetedTransferStateModel.Interrupted, emptyList())) }
		onNodeWithTag("connection-lost").assertExists()
		onNodeWithText("“Sketches.zip” was interrupted at ${formatBytes(40u)} of ${formatBytes(100u)}", substring = true).assertExists()
		onNodeWithText(Res.string.button_details.value).performClick()
		runOnIdle { assertEquals(listOf("details:laptop"), calls) }
	}

	@Test
	fun connectionLostStandsApartFromTheHomeButtons() = runComposeUiTest {
		setContent {
			Android {
				TransfersHome(
					transfers = emptyList(), events = emptyList(), transferThumbnails = emptyMap(), receiversByTransfer = emptyMap(),
					listState = rememberLazyListState(), onSendFiles = {}, onSendFolder = {}, onReceive = {}, onScanQrCode = {}, onOpenInvitation = {}, onOpenSentTransfer = {}, onShareSentTransfer = {},
					onStopSharing = {}, onDeleteSentTransfer = {}, onDeleteReceivedTransfer = {},
					interruptedTransfers = listOf(transfer("t1", "laptop", TargetedTransferStateModel.Interrupted, emptyList())),
					hero = { androidHomeHero(onSend = {}, onReceive = {}) },
				)
			}
		}
		val button = onNodeWithTag("home-send").getUnclippedBoundsInRoot()
		val card = onNodeWithTag("connection-lost").getUnclippedBoundsInRoot()
		assertTrue(card.top - button.bottom >= 16.dp, "the card needs space above it: $button $card")
	}

	@Composable
	private fun Android(content: @Composable () -> Unit) {
		CompositionLocalProvider(LocalUiPlatform provides UiPlatform.Android) { VniDropTheme(isDarkTheme = false, content = content) }
	}

	@Composable
	private fun Screen(state: SavedDevicesState) = SavedDevicesScreen(
		state = state,
		windowClass = WindowClass.Phone,
		onRetry = {},
		onRememberEligible = { calls += "remember:$it" },
		onDeclineEligible = { calls += "decline-eligible:$it" },
		onAcceptIncoming = { calls += "accept:$it" },
		onDeclineIncoming = { calls += "decline-incoming:$it" },
		onAcceptOffer = {},
		onDeclineOffer = {},
		onSend = {},
		onOpenLabel = { calls += "label:$it" },
		onForget = { calls += "forget:$it" },
		onBlock = {},
		onUnblock = { calls += "unblock:$it" },
		onTransferAction = { id, action -> calls += "$id:$action" },
		onLabelDraftChanged = {},
		onSaveLabel = {},
		onClearLabel = {},
		onDismissLabel = {},
		onDeviceShown = { calls += "shown" },
	)

	private fun device(endpoint: String, name: String) = SavedDeviceModel(endpoint, localLabel = null, remoteDisplayName = name, createdAt = 1, lastAuthenticatedAt = 2)

	private fun eligibility(endpoint: String, name: String) = PairingEligibilityModel(endpoint, name, "session", 1u, 1, 2)

	private fun relationship(endpoint: String, state: DeviceRelationshipStateModel) = DeviceRelationshipModel(endpoint, state, 1u, 1u, 1, 2)

	private fun transfer(id: String, peer: String, state: TargetedTransferStateModel, actions: List<SavedDeviceTransferAction>) = SavedDeviceTransferItem(
		id = id, peerEndpointId = peer, peerDisplayName = "Lena’s ThinkPad", direction = SavedDeviceTransferDirection.Incoming,
		transferName = "Sketches.zip", fileCount = 1u, totalSize = 100u, verifiedBytes = 40u, state = state, createdAt = 1, updatedAt = 2,
		availableActions = actions, progressFraction = if (state == TargetedTransferStateModel.Interrupted) 0.4f else null,
	)
}

private val StringResource.value: String get() = runBlocking { getString(this@value) }
