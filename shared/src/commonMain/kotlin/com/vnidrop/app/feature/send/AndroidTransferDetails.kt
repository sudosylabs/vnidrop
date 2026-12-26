package com.vnidrop.app.feature.send

import vnidrop.shared.generated.resources.send_access_anyone
import vnidrop.shared.generated.resources.ios_waiting_for_you
import vnidrop.shared.generated.resources.mac_wants_to_receive
import vnidrop.shared.generated.resources.android_no_one_asked_body
import vnidrop.shared.generated.resources.android_no_one_asked
import vnidrop.shared.generated.resources.android_save_file
import vnidrop.shared.generated.resources.android_share
import vnidrop.shared.generated.resources.linux_invitation
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.ui.components.StatusChip
import com.vnidrop.app.ui.components.segmentItem
import com.vnidrop.app.ui.components.AndroidBottomButtonHeight
import com.vnidrop.app.ui.components.AndroidEmptyState
import com.vnidrop.app.ui.components.AndroidListRow
import com.vnidrop.app.ui.components.AndroidMenu
import com.vnidrop.app.ui.components.AndroidMenuItem
import com.vnidrop.app.ui.components.AndroidAvatar
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.border
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.ReceiverDeliveryStatus
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.feature.transfers.AnimatedDigits
import com.vnidrop.app.feature.transfers.transferContainer
import com.vnidrop.app.ui.components.HapticOnIncrease
import com.vnidrop.app.ui.components.SegmentHeader
import com.vnidrop.app.ui.components.finishPop
import com.vnidrop.app.ui.components.progressTrackColor
import com.vnidrop.app.ui.components.segmentContainerColor
import com.vnidrop.app.ui.components.segmentShape
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.TransferProgress
import com.vnidrop.app.ui.state.displayNameForStatus
import com.vnidrop.app.ui.state.percentLabel
import com.vnidrop.app.ui.state.progressForTransfer
import com.vnidrop.app.ui.state.senderActivityBytes
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.core.SenderProgressModel
import vnidrop.shared.generated.resources.format_separated_pair
import vnidrop.shared.generated.resources.progress_sending
import com.vnidrop.app.ui.state.transferSizeSummary
import com.vnidrop.app.ui.theme.LocalVniDropColors
import com.vnidrop.app.ui.theme.VniDropThemeTokens
import org.jetbrains.compose.resources.pluralStringResource
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.stringResource
import uniffi.vnidrop.DeviceFormFactor
import uniffi.vnidrop.DevicePlatform
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_back
import vnidrop.shared.generated.resources.button_delete_transfer
import vnidrop.shared.generated.resources.button_more_actions
import vnidrop.shared.generated.resources.invitation_scan_hint
import vnidrop.shared.generated.resources.progress_sending_to_count
import vnidrop.shared.generated.resources.progress_waiting_receivers
import vnidrop.shared.generated.resources.progress_waiting_receivers_hint
import vnidrop.shared.generated.resources.send_access_anyone_warning
import vnidrop.shared.generated.resources.send_access_approval
import vnidrop.shared.generated.resources.send_new_transfer_title
import vnidrop.shared.generated.resources.send_stop_sharing
import vnidrop.shared.generated.resources.transfer_nearby_device
import vnidrop.shared.generated.resources.transfer_qr_accessibility
import vnidrop.shared.generated.resources.transfer_qr_unavailable
import vnidrop.shared.generated.resources.transfer_receivers_title
import vnidrop.shared.generated.resources.transfer_sent_to
import vnidrop.shared.generated.resources.transfer_sent_to_count
import com.vnidrop.app.ui.state.sendingReceivers

/**
 * The page a sent transfer opens into: invitation, progress, receivers and access on one scroll,
 * so nothing a sender needs sits behind another sheet.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AndroidTransferDetails(
	transfer: Transfer,
	events: List<CoreEventModel>,
	senderProgress: List<SenderProgressModel>,
	receivers: List<ReceiverRequestModel>,
	loadingReceivers: Boolean,
	shareActions: TransferShareActions,
	qrBitmap: ImageBitmap?,
	onQrRendered: (String, ImageBitmap) -> Unit,
	onInvitationResult: (InvitationAction, Result<Unit>) -> Unit,
	onBack: () -> Unit,
	onStopSharing: () -> Unit,
	onDelete: () -> Unit,
	onAccessPolicyChange: (ShareAccessPolicy) -> Unit,
) {
	val sharing = transfer.status == TransferStatus.Sharing
	val page = MaterialTheme.colorScheme.background
	Scaffold(
		modifier = Modifier.transferContainer(transfer.transferId),
		containerColor = page,
		topBar = {
			TopAppBar(
				title = {
					Text(
						if (sharing && transfer.ticket != null) stringResource(Res.string.linux_invitation)
						else transfer.transferName ?: stringResource(Res.string.send_new_transfer_title),
						maxLines = 1,
						overflow = TextOverflow.MiddleEllipsis,
					)
				},
				navigationIcon = {
					IconButton(onClick = onBack) { PlatformIcon(AppIcon.ArrowBack, stringResource(Res.string.button_back)) }
				},
				actions = { DetailsOverflow(if (sharing) transfer.accessPolicy else null, onAccessPolicyChange, onDelete) },
				colors = TopAppBarDefaults.topAppBarColors(containerColor = page, scrolledContainerColor = page),
			)
		},
		bottomBar = {
			if (sharing) OutlinedButton(
				onClick = onStopSharing,
				modifier = Modifier.fillMaxWidth().navigationBarsPadding().padding(16.dp).height(AndroidBottomButtonHeight)
					.testTag("transfer-stop-sharing-action"),
			) { Text(stringResource(Res.string.send_stop_sharing), style = MaterialTheme.typography.titleMedium) }
		},
	) { insets ->
		LazyColumn(
			modifier = Modifier.fillMaxSize().padding(insets).consumeWindowInsets(insets).testTag("android-transfer-details"),
			contentPadding = PaddingValues(bottom = 40.dp),
		) {
			val ticket = transfer.ticket
			if (sharing && ticket != null) {
				item(key = "invitation") {
					Invitation(transfer, ticket, shareActions, qrBitmap, onQrRendered, onInvitationResult)
				}
			}
			// While sharing, each receiver row carries its own progress; the summary card is for after.
			if (!sharing || ticket == null) progressSection(transfer, events, receivers, senderProgress)
			else item(key = "delivered") { HapticOnIncrease(receivers.count { it.status == ReceiverDeliveryStatus.Completed }) }
			receiverSection(transfer, receivers, loadingReceivers, senderProgress)
			if (sharing && transfer.accessPolicy == ShareAccessPolicy.AnyoneWithTransfer) item(key = "access-warning") {
				Text(
					stringResource(Res.string.send_access_anyone_warning),
					Modifier.fillMaxWidth().padding(start = 32.dp, end = 32.dp, top = 12.dp).testTag("transfer-access"),
					style = MaterialTheme.typography.bodyMedium,
					color = MaterialTheme.colorScheme.error,
				)
			}
		}
	}
}

@Composable
private fun Invitation(
	transfer: Transfer,
	ticket: String,
	actions: TransferShareActions,
	qrBitmap: ImageBitmap?,
	onQrRendered: (String, ImageBitmap) -> Unit,
	onResult: (InvitationAction, Result<Unit>) -> Unit,
) {
	val name = transfer.transferName.orEmpty()
	Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
		Box(
			Modifier.size(240.dp)
				.background(VniDropThemeTokens.qrBacking, RoundedCornerShape(28.dp))
				.border(1.dp, MaterialTheme.colorScheme.outlineVariant, RoundedCornerShape(28.dp))
				// The bitmap already carries the quiet zone scanners need, so this only clears the corners.
				.padding(12.dp),
			contentAlignment = Alignment.Center,
		) {
			when (val qr = rememberTransferQr(ticket, qrBitmap, onQrRendered)) {
				is TransferQrRenderState.Ready -> Image(qr.bitmap, contentDescription = stringResource(Res.string.transfer_qr_accessibility), modifier = Modifier.fillMaxSize(), filterQuality = FilterQuality.None)
				TransferQrRenderState.Loading -> CircularProgressIndicator()
				TransferQrRenderState.Unavailable -> Text(
					stringResource(Res.string.transfer_qr_unavailable),
					style = MaterialTheme.typography.bodyMedium,
					color = MaterialTheme.colorScheme.onSurfaceVariant,
				)
			}
		}
		Text(name, Modifier.padding(top = 16.dp), style = MaterialTheme.typography.headlineSmall, maxLines = 1, overflow = TextOverflow.MiddleEllipsis, textAlign = TextAlign.Center)
		Text(
			stringResource(Res.string.invitation_scan_hint),
			modifier = Modifier.padding(top = 4.dp),
			style = MaterialTheme.typography.bodyMedium,
			color = MaterialTheme.colorScheme.onSurfaceVariant,
		)
		Row(Modifier.fillMaxWidth().padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
			FilledTonalButton(
				onClick = { actions.shareInvitation(ticket, name) { onResult(InvitationAction.Share, it) } },
				enabled = actions.canUseNativeShare,
				modifier = Modifier.weight(1f),
				contentPadding = ButtonDefaults.ButtonWithIconContentPadding,
			) {
				PlatformIcon(AppIcon.Share, contentDescription = null, modifier = Modifier.size(18.dp))
				Text(stringResource(Res.string.android_share), Modifier.padding(start = 8.dp))
			}
			FilledTonalButton(
				onClick = { actions.exportInvitation(ticket, name) { onResult(InvitationAction.Export, it) } },
				modifier = Modifier.weight(1f),
				contentPadding = ButtonDefaults.ButtonWithIconContentPadding,
			) {
				PlatformIcon(AppIcon.Save, contentDescription = null, modifier = Modifier.size(18.dp))
				Text(stringResource(Res.string.android_save_file), Modifier.padding(start = 8.dp))
			}
		}
	}
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
private fun LazyListScope.progressSection(
	transfer: Transfer,
	events: List<CoreEventModel>,
	receivers: List<ReceiverRequestModel>,
	senderProgress: List<SenderProgressModel>,
) {
	item(key = "progress") {
		val downloading = sendingReceivers(receivers, senderProgress)
		val progress: TransferProgress? =
			if (transfer.status == TransferStatus.Importing) progressForTransfer(events, transfer.transferId) else null
		val delivered = receivers.filter { it.status == ReceiverDeliveryStatus.Completed }
		HapticOnIncrease(delivered.size)
		val title = when {
			transfer.status == TransferStatus.Importing -> progress?.let { stringResource(it.label) } ?: displayNameForStatus(transfer.status)
			transfer.status == TransferStatus.Sharing && downloading.isNotEmpty() -> pluralStringResource(Res.plurals.progress_sending_to_count, downloading.size, downloading.size)
			transfer.status == TransferStatus.Failed || transfer.status == TransferStatus.Receiving -> displayNameForStatus(transfer.status)
			delivered.size == 1 -> stringResource(Res.string.transfer_sent_to, delivered.single().let { it.receiverName ?: it.receiverDeviceName } ?: stringResource(Res.string.transfer_nearby_device))
			delivered.size > 1 -> pluralStringResource(Res.plurals.transfer_sent_to_count, delivered.size, delivered.size)
			transfer.status == TransferStatus.Sharing -> stringResource(Res.string.progress_waiting_receivers)
			else -> displayNameForStatus(transfer.status)
		}
		val display = senderProgressDisplay(
			status = transfer.status,
			importFraction = progress?.progress,
			receiving = downloading.size,
			deliveredCount = delivered.size,
		)
		val live = display as? SenderProgressDisplay.Live
		val fraction = live?.fraction
		val summary = transferSizeSummary(transfer.fileCount, transfer.totalSize)
		val detail = when {
			progress?.detail != null -> progress.detail
			transfer.status == TransferStatus.Sharing && downloading.isEmpty() && delivered.isEmpty() &&
				transfer.accessPolicy == ShareAccessPolicy.RequireApproval ->
				stringResource(Res.string.progress_waiting_receivers_hint)
			else -> null
		}
		Column {
			SegmentHeader(title, Modifier.padding(top = 8.dp))
			Surface(
				Modifier.fillMaxWidth().padding(horizontal = 16.dp),
				shape = segmentShape(0, 1),
				color = segmentContainerColor,
			) {
				Column(Modifier.padding(start = 20.dp, end = 20.dp, top = 16.dp, bottom = 18.dp)) {
					Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.SpaceBetween) {
						if (fraction != null) {
							AnimatedDigits(percentLabel(fraction), MaterialTheme.typography.displaySmall, MaterialTheme.colorScheme.onSurface)
						}
						if (display == SenderProgressDisplay.Delivered) {
							Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
								PlatformIcon(AppIcon.CheckCircle, contentDescription = null, tint = LocalVniDropColors.current.successDefault, modifier = Modifier.size(20.dp).finishPop())
								Text(summary, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
							}
						} else {
							Text(summary, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
						}
					}
					if (fraction != null) {
						val animated by animateFloatAsState(fraction, MaterialTheme.motionScheme.defaultSpatialSpec(), label = "page-progress")
						LinearWavyProgressIndicator(
							progress = { animated },
							modifier = Modifier.fillMaxWidth().padding(top = 10.dp).testTag("transfer-page-progress"),
							color = MaterialTheme.colorScheme.primary,
							trackColor = progressTrackColor,
						)
					} else if (live != null) {
						LinearWavyProgressIndicator(
							modifier = Modifier.fillMaxWidth().padding(top = 10.dp).testTag("transfer-page-progress"),
							color = MaterialTheme.colorScheme.primary,
							trackColor = progressTrackColor,
						)
					}
					if (detail != null) {
						Text(detail, Modifier.padding(top = 10.dp), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
					}
				}
			}
		}
	}
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
private fun LazyListScope.receiverSection(
	transfer: Transfer,
	receivers: List<ReceiverRequestModel>,
	loading: Boolean,
	senderProgress: List<SenderProgressModel>,
) {
	item(key = "receivers-header") { SegmentHeader(stringResource(Res.string.transfer_receivers_title)) }
	if (receivers.isEmpty()) {
		item(key = "receivers-empty") {
			if (loading) Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(24.dp)) }
			else AndroidEmptyState(AppIcon.People, stringResource(Res.string.android_no_one_asked), stringResource(Res.string.android_no_one_asked_body))
		}
		return
	}
	itemsIndexed(receivers, key = { _, receiver -> "receiver-${receiver.id}" }) { index, receiver ->
		// Sending only while a current sample exists; approval alone reads Approved.
		val requestBytes = if (receiver.status == ReceiverDeliveryStatus.Accepted) {
			senderActivityBytes(senderProgress, receiver.transferId, receiver.progressKey)
		} else {
			null
		}
		val sending = requestBytes != null
		val failed = receiver.status in setOf(ReceiverDeliveryStatus.Failed, ReceiverDeliveryStatus.Refused, ReceiverDeliveryStatus.Expired)
		val subtitle = when (receiver.status) {
			ReceiverDeliveryStatus.Requested -> stringResource(Res.string.mac_wants_to_receive)
			ReceiverDeliveryStatus.Accepted -> requestBytes
				?.let { stringResource(Res.string.format_separated_pair, stringResource(Res.string.progress_sending), formatBytes(it)) }
				?: receiverStatusText(receiver.status)
			else -> receiverStatusText(receiver.status)
		}
		AndroidListRow(
			receiver.receiverName ?: receiver.receiverDeviceName ?: stringResource(Res.string.transfer_nearby_device),
			Modifier.animateItem().segmentItem(index, receivers.size),
			subtitle = subtitle,
			leading = { AndroidAvatar(deviceIcon(receiver.receiverPlatform, receiver.receiverFormFactor)) },
			trailing = {
				when {
					receiver.status == ReceiverDeliveryStatus.Requested ->
						StatusChip(stringResource(Res.string.ios_waiting_for_you), tone = PillTone.Brand)
					receiver.status == ReceiverDeliveryStatus.Completed -> PlatformIcon(
						AppIcon.CheckCircle,
						contentDescription = null,
						tint = LocalVniDropColors.current.successDefault,
						modifier = Modifier.size(24.dp).finishPop(),
					)
					sending -> LinearWavyProgressIndicator(
						modifier = Modifier.width(96.dp),
						color = MaterialTheme.colorScheme.primary,
						trackColor = progressTrackColor,
					)
					failed -> PlatformIcon(AppIcon.Error, contentDescription = null, tint = MaterialTheme.colorScheme.error)
				}
			},
		)
	}
}

/** Who can receive and Delete sit in the overflow: the canvas keeps the page to the invitation and its receivers. */
@Composable
private fun DetailsOverflow(policy: ShareAccessPolicy?, onAccessPolicyChange: (ShareAccessPolicy) -> Unit, onDelete: () -> Unit) {
	var expanded by remember { mutableStateOf(false) }
	Box {
		IconButton(onClick = { expanded = true }) { PlatformIcon(AppIcon.MoreVertical, stringResource(Res.string.button_more_actions)) }
		AndroidMenu(
			expanded,
			onDismiss = { expanded = false },
			groups = listOf(
				if (policy == null) emptyList() else listOf(
					accessItem(ShareAccessPolicy.RequireApproval, Res.string.send_access_approval, AppIcon.ShieldCheck, policy, onAccessPolicyChange),
					accessItem(ShareAccessPolicy.AnyoneWithTransfer, Res.string.send_access_anyone, AppIcon.People, policy, onAccessPolicyChange),
				),
				listOf(
					AndroidMenuItem(
						stringResource(Res.string.button_delete_transfer),
						AppIcon.Delete,
						destructive = true,
						testTag = "transfer-delete-action",
						onClick = onDelete,
					),
				),
			),
		)
	}
}

@Composable
private fun accessItem(
	option: ShareAccessPolicy,
	label: StringResource,
	icon: AppIcon,
	current: ShareAccessPolicy,
	onChange: (ShareAccessPolicy) -> Unit,
) = AndroidMenuItem(
	stringResource(label),
	icon,
	selected = option == current,
	testTag = "transfer-access-${option.name}",
	onClick = { if (option != current) onChange(option) },
)

/**
 * What the sender's progress card shows. A percentage and bar only while bytes move:
 * "0%" and an empty bar before anyone asked, or once a device had already received,
 * read as a transfer still under way.
 */
internal sealed interface SenderProgressDisplay {
	/** Bytes are moving. [fraction] is known while importing; a sender never knows a receiver's share. */
	data class Live(val fraction: Float?) : SenderProgressDisplay
	data object Delivered : SenderProgressDisplay
	data object Idle : SenderProgressDisplay
}

internal fun senderProgressDisplay(
	status: TransferStatus,
	importFraction: Float?,
	receiving: Int,
	deliveredCount: Int,
): SenderProgressDisplay = when {
	status == TransferStatus.Importing -> SenderProgressDisplay.Live(importFraction ?: 0f)
	status == TransferStatus.Sharing && receiving > 0 -> SenderProgressDisplay.Live(null)
	deliveredCount > 0 -> SenderProgressDisplay.Delivered
	else -> SenderProgressDisplay.Idle
}

/** The icon for a device from what it said it is: its shape first, else its platform. */
internal fun deviceIcon(platform: DevicePlatform, formFactor: DeviceFormFactor = DeviceFormFactor.UNKNOWN): AppIcon = when (formFactor) {
	DeviceFormFactor.PHONE -> AppIcon.Phone
	DeviceFormFactor.TABLET -> AppIcon.Tablet
	DeviceFormFactor.LAPTOP -> AppIcon.Laptop
	DeviceFormFactor.DESKTOP -> AppIcon.Desktop
	DeviceFormFactor.UNKNOWN -> when (platform) {
		DevicePlatform.ANDROID, DevicePlatform.IOS -> AppIcon.Phone
		DevicePlatform.MACOS, DevicePlatform.WINDOWS, DevicePlatform.LINUX -> AppIcon.Laptop
		DevicePlatform.UNKNOWN -> AppIcon.Device
	}
}
