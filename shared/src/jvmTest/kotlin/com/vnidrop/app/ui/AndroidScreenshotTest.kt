package com.vnidrop.app.ui

import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toAwtImage
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.runDesktopComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.core.DeviceRelationshipModel
import com.vnidrop.app.core.DeviceRelationshipStateModel
import com.vnidrop.app.core.PairingEligibilityModel
import com.vnidrop.app.core.ReceiverDeliveryStatus
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.SavedDeviceModel
import com.vnidrop.app.core.SenderProgressModel
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.TargetedTransferStateModel
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferIdentityModel
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.feature.app.StartupErrorPage
import com.vnidrop.app.feature.app.StartupRecovery
import com.vnidrop.app.feature.approvals.ApprovalModalHost
import com.vnidrop.app.feature.approvals.ApprovalState
import com.vnidrop.app.feature.approvals.PendingApproval
import com.vnidrop.app.feature.saveddevices.SavedDeviceTransferAction
import com.vnidrop.app.feature.saveddevices.SavedDeviceTransferDirection
import com.vnidrop.app.feature.saveddevices.SavedDeviceTransferItem
import com.vnidrop.app.feature.saveddevices.SavedDevicesScreen
import com.vnidrop.app.feature.saveddevices.SavedDevicesState
import com.vnidrop.app.feature.saveddevices.savedDeviceItems
import com.vnidrop.app.feature.transfers.AndroidHistory
import com.vnidrop.app.feature.transfers.TransfersHome
import com.vnidrop.app.feature.transfers.androidHomeHero
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.theme.LocalVniDropColors
import com.vnidrop.app.ui.theme.VniDropTheme
import java.awt.image.BufferedImage
import java.io.File
import java.util.Locale
import javax.imageio.ImageIO
import kotlin.test.Test
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.android_no_saved_devices_body

/**
 * Renders Android screens from sample fixtures for visual acceptance, the way the
 * Apple PhoneScreenshotTests do. Skipped unless VNIDROP_UI_SCREENSHOTS names an output
 * folder; VNIDROP_UI_LOCALE picks a language. Names and devices are samples only.
 */
@OptIn(ExperimentalTestApi::class)
class AndroidScreenshotTest {
	private val output = System.getenv("VNIDROP_UI_SCREENSHOTS")?.takeIf { it.isNotBlank() }?.let(::File)
	private val language = System.getenv("VNIDROP_UI_LOCALE")?.takeIf { it.isNotBlank() } ?: "en"

	@Test
	fun populatedScreens() {
		val folder = output ?: return
		Locale.setDefault(Locale.forLanguageTag(language))
		for (dark in listOf(false, true)) {
			val suffix = if (dark) "dark" else "light"
			render(folder, "home-$suffix", dark) { Home() }
			render(folder, "device-$suffix", dark) { Devices(state(requested = Pixel)) }
			render(folder, "history-$suffix", dark) { History(historySamples) }
		}
		render(folder, "history-empty", dark = false) { History(emptyList()) }
		render(folder, "home-font-2x", dark = false, fontScale = 2f) { Home() }
		render(folder, "devices-blocked", dark = false) { Devices(state().copy(savedDevices = emptyList(), blockedPeerIds = listOf(Blocked))) }
		render(folder, "approval", dark = false) {
			Home()
			ApprovalModalHost(
				ApprovalState(listOf(PendingApproval("r1", 1UL, "Market day", "Ana", "Site laptop", SiteLaptop, 0))),
				onAccept = {}, onRefuse = {},
			)
		}
		render(folder, "recovery-strict-relay", dark = false) {
			StartupErrorPage(UiText.Dynamic("Address already in use."), onRetry = {}, onReportBug = {}, recovery = StartupRecovery.StrictRelayUnreachable)
		}
		render(folder, "recovery-secure-storage", dark = true) {
			StartupErrorPage(UiText.Dynamic("credential store is unavailable"), onRetry = {}, onReportBug = {}, recovery = StartupRecovery.SecureStorageUnavailable)
		}
	}

	private fun render(folder: File, name: String, dark: Boolean, fontScale: Float = 1f, content: @Composable () -> Unit) =
		runDesktopComposeUiTest(width = 824, height = 1830) {
			setContent {
				CompositionLocalProvider(LocalDensity provides Density(2f, fontScale), LocalUiPlatform provides UiPlatform.Android) {
					VniDropTheme(isDarkTheme = dark) {
						// The app's scaffold supplies the content colour; a bare box would leave text black in dark mode.
						Surface(Modifier.requiredSize(412.dp, 915.dp), color = LocalVniDropColors.current.backgroundDefault) { content() }
					}
				}
			}
			waitForIdle()
			folder.mkdirs()
			// Sheets and dialogs are separate roots; draw them over the screen in order.
			val layers = onAllNodes(isRoot()).fetchSemanticsNodes().indices.map { onAllNodes(isRoot())[it].captureToImage().toAwtImage() }
			val image = BufferedImage(layers[0].width, layers[0].height, BufferedImage.TYPE_INT_ARGB)
			image.createGraphics().apply { layers.forEach { drawImage(it, 0, 0, null) }; dispose() }
			ImageIO.write(image, "png", File(folder, "android-$language-$name.png"))
		}

	@Composable
	private fun Home() {
		val devices = state()
		TransfersHome(
			transfers = listOf(
				transfer(1UL, "Market day", TransferDirection.Send, TransferStatus.Sharing),
				transfer(2UL, "Site notes", TransferDirection.Receive, TransferStatus.Receiving),
			),
			events = emptyList(), transferThumbnails = emptyMap(),
			receiversByTransfer = mapOf(
				1UL to listOf(
					ReceiverRequestModel(
						id = "r-site", transferId = 1UL, remoteEndpointId = SiteLaptop, transferName = "Market day", receiverName = "Site laptop",
						receiverDeviceName = null, appVersion = "1", status = ReceiverDeliveryStatus.Accepted, reason = null,
						requestedAt = now - 50_000, respondedAt = now - 45_000, completedAt = null, progressKey = "receiver",
					),
				),
			),
			listState = rememberLazyListState(),
			senderProgress = listOf(SenderProgressModel(TransferIdentityModel.Invitation(1UL), "receiver", 1UL, 1_900_000UL)),
			onSendFiles = {}, onSendFolder = {}, onReceive = {}, onScanQrCode = {}, onOpenInvitation = {},
			onOpenSentTransfer = {}, onShareSentTransfer = {}, onStopSharing = {}, onDeleteSentTransfer = {}, onDeleteReceivedTransfer = {},
			activeReceiveTransferId = 2UL,
			interruptedTransfers = devices.targetedTransfers.filter { it.state == TargetedTransferStateModel.Interrupted },
			hero = { androidHomeHero(onSend = {}, onReceive = {}) },
			trailing = {
				savedDeviceItems(
					state = devices, onRetry = {}, onRememberEligible = {}, onDeclineEligible = {}, onAcceptIncoming = {},
					onDeclineIncoming = {}, onAcceptOffer = {}, onDeclineOffer = {}, onOpenDevice = {},
					emptyBody = Res.string.android_no_saved_devices_body,
				)
			},
		)
	}

	@Composable
	private fun History(transfers: List<Transfer>) = AndroidHistory(
		transfers = transfers, events = emptyList(), transferThumbnails = emptyMap(), receiversByTransfer = emptyMap(),
		senderProgress = emptyList(), onOpenSentTransfer = {}, onDeleteSentTransfer = {}, onDeleteReceivedTransfer = {}, onOpenReceivedTransfer = {},
	)

	private val historySamples = listOf(
		transfer(2UL, "Site notes", TransferDirection.Receive, TransferStatus.Done),
		transfer(1UL, "Market day", TransferDirection.Send, TransferStatus.Done),
		transfer(3UL, "Invoice sample", TransferDirection.Send, TransferStatus.Failed),
		transfer(4UL, "Crowd.jpg", TransferDirection.Receive, TransferStatus.Cancelled),
	)

	@Composable
	private fun Devices(state: SavedDevicesState) = SavedDevicesScreen(
		state = state, windowClass = WindowClass.Phone, onRetry = {}, onRememberEligible = {}, onDeclineEligible = {},
		onAcceptIncoming = {}, onDeclineIncoming = {}, onAcceptOffer = {}, onDeclineOffer = {}, onSend = {}, onOpenLabel = {},
		onForget = {}, onBlock = {}, onTransferAction = { _, _ -> }, onLabelDraftChanged = {}, onSaveLabel = {}, onClearLabel = {},
		onDismissLabel = {},
	)

	private fun state(requested: String? = null) = SavedDevicesState(
		isLoading = false,
		savedDevices = listOf(
			SavedDeviceModel(Pixel, null, "Pixel 9", now - 400_000_000, now - 3_600_000),
			SavedDeviceModel(Studio, "Studio Mac", "Studio", now - 900_000_000, now - 90_000_000),
			SavedDeviceModel(FrontDesk, null, "Front desk reception computer on the second floor", now - 1_000_000_000, null),
		),
		eligibilities = listOf(PairingEligibilityModel(SiteLaptop, "Site laptop", "session", 1u, now - 120_000, now + 3_600_000)),
		pendingRelationships = listOf(
			DeviceRelationshipModel(Kitchen, DeviceRelationshipStateModel.PendingIncoming, 1u, 1u, now, now, "Kitchen tablet"),
			DeviceRelationshipModel(Field, DeviceRelationshipStateModel.PendingOutgoing, 1u, 1u, now, now, "Field phone"),
		),
		retryPeerIds = setOf(Field),
		targetedTransfers = listOf(
			direct("out", SavedDeviceTransferDirection.Outgoing, "Market day", TargetedTransferStateModel.Approved, 0UL, listOf(SavedDeviceTransferAction.Cancel), sending = 21_000_000UL),
			direct("in", SavedDeviceTransferDirection.Incoming, "Site notes", TargetedTransferStateModel.Transferring, 5_400_000UL, listOf(SavedDeviceTransferAction.Cancel)),
			direct("cut", SavedDeviceTransferDirection.Incoming, "Invoice sample", TargetedTransferStateModel.Interrupted, 2_000_000UL, listOf(SavedDeviceTransferAction.Resume, SavedDeviceTransferAction.Cancel)),
		),
		requestedPeerId = requested,
	)

	private fun direct(
		id: String, direction: SavedDeviceTransferDirection, name: String, state: TargetedTransferStateModel, verified: ULong,
		actions: List<SavedDeviceTransferAction>, sending: ULong? = null,
	) = SavedDeviceTransferItem(
		id = id, peerEndpointId = Pixel, peerDisplayName = "Pixel 9", direction = direction, transferName = name,
		fileCount = 3UL, totalSize = 9_000_000UL, verifiedBytes = verified, state = state, createdAt = now - 300_000, updatedAt = now - 10_000,
		availableActions = actions, progressFraction = if (direction == SavedDeviceTransferDirection.Incoming) verified.toFloat() / 9_000_000f else null,
		sendingBytes = sending,
	)

	private fun transfer(id: ULong, name: String, direction: TransferDirection, status: TransferStatus) = Transfer(
		localId = "local-$id", transferId = id, direction = direction, status = status, peerId = null, transferName = name,
		contentHash = "hash-$id", fileCount = id + 1UL, totalSize = 4_200_000UL * id, ticket = null,
		accessPolicy = ShareAccessPolicy.RequireApproval, createdAt = now - 60_000, updatedAt = now - 60_000,
	)

	private companion object {
		val now = System.currentTimeMillis()
		const val Pixel = "a1f9c2e7d4b84a6e9c0d1e2f3a4b5c6d7e8f9a0b1c2d3e4f5a6b7c8d9e0f1a2b3"
		const val Studio = "b2e8d3f6c5a94b7f8d1e2f3a4b5c6d7e8f9a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4"
		const val FrontDesk = "c3d7e4a5b6c74d8e9f0a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3"
		const val SiteLaptop = "d4c6f5b4a3e24c9d8e7f6a5b4c3d2e1f0a9b8c7d6e5f4a3b2c1d0e9f8a7b6c5d4"
		const val Kitchen = "e5b7a6c5d4f34e2a1b0c9d8e7f6a5b4c3d2e1f0a9b8c7d6e5f4a3b2c1d0e9f8a7"
		const val Field = "f6a8b7c6d5e44f3b2c1d0e9f8a7b6c5d4e3f2a1b0c9d8e7f6a5b4c3d2e1f0a9b8"
		const val Blocked = "9e8d7c6b5a4f3e2d1c0b9a8f7e6d5c4b3a2f1e0d9c8b7a6f5e4d3c2b1a0f9e8d7"
	}
}
