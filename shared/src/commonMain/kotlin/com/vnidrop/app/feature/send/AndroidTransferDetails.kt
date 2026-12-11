package com.vnidrop.app.feature.send

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ButtonGroup
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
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
import androidx.compose.material3.ToggleButton
import androidx.compose.material3.ToggleButtonDefaults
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
import com.vnidrop.app.ui.components.SegmentGap
import com.vnidrop.app.ui.components.SegmentHeader
import com.vnidrop.app.ui.components.progressTrackColor
import com.vnidrop.app.ui.components.segmentContainerColor
import com.vnidrop.app.ui.components.segmentShape
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.TransferProgress
import com.vnidrop.app.ui.state.activeSendProgress
import com.vnidrop.app.ui.state.displayNameForStatus
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.state.transferSizeSummary
import com.vnidrop.app.ui.state.percentLabel
import com.vnidrop.app.ui.state.progressForReceiver
import com.vnidrop.app.ui.state.progressForTransfer
import com.vnidrop.app.ui.state.sendFractionAcrossReceivers
import com.vnidrop.app.ui.theme.LocalVniDropColors
import com.vnidrop.app.ui.theme.VniDropThemeTokens
import org.jetbrains.compose.resources.pluralStringResource
import org.jetbrains.compose.resources.stringResource
import uniffi.vnidrop.DevicePlatform
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.access_anyone
import vnidrop.shared.generated.resources.button_back
import vnidrop.shared.generated.resources.button_delete_transfer
import vnidrop.shared.generated.resources.button_more_actions
import vnidrop.shared.generated.resources.button_native_share
import vnidrop.shared.generated.resources.button_save_invitation_file
import vnidrop.shared.generated.resources.invitation_scan_hint
import vnidrop.shared.generated.resources.progress_sending_to_count
import vnidrop.shared.generated.resources.progress_waiting_receivers
import vnidrop.shared.generated.resources.progress_waiting_receivers_hint
import vnidrop.shared.generated.resources.send_access_anyone_warning
import vnidrop.shared.generated.resources.send_access_approval
import vnidrop.shared.generated.resources.send_access_approval_description
import vnidrop.shared.generated.resources.send_access_title
import vnidrop.shared.generated.resources.send_new_transfer_title
import vnidrop.shared.generated.resources.send_stop_sharing
import vnidrop.shared.generated.resources.transfer_file_count
import vnidrop.shared.generated.resources.transfer_nearby_device
import vnidrop.shared.generated.resources.transfer_no_requests_yet
import vnidrop.shared.generated.resources.transfer_qr_accessibility
import vnidrop.shared.generated.resources.transfer_qr_unavailable
import vnidrop.shared.generated.resources.transfer_receivers_title
import vnidrop.shared.generated.resources.transfer_sent_to
import vnidrop.shared.generated.resources.transfer_sent_to_count

/**
 * The page a sent transfer opens into: invitation, progress, receivers and access on one scroll,
 * so nothing a sender needs sits behind another sheet.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AndroidTransferDetails(
	transfer: Transfer,
	events: List<CoreEventModel>,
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
				title = { Text(transfer.transferName ?: stringResource(Res.string.send_new_transfer_title), maxLines = 1, overflow = TextOverflow.MiddleEllipsis) },
				navigationIcon = {
					IconButton(onClick = onBack) { PlatformIcon(AppIcon.ArrowBack, stringResource(Res.string.button_back)) }
				},
				actions = { DetailsOverflow(onDelete) },
				colors = TopAppBarDefaults.topAppBarColors(containerColor = page, scrolledContainerColor = page),
			)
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
			progressSection(transfer, events, receivers)
			receiverSection(transfer, receivers, loadingReceivers, events)
			if (sharing) {
				item(key = "access") { AccessSection(transfer.accessPolicy, onAccessPolicyChange) }
				item(key = "stop") {
					val error = MaterialTheme.colorScheme.error
					OutlinedButton(
						onClick = onStopSharing,
						modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 28.dp).heightIn(min = 40.dp)
							.testTag("transfer-stop-sharing-action"),
						colors = ButtonDefaults.outlinedButtonColors(contentColor = error),
					) { Text(stringResource(Res.string.send_stop_sharing)) }
				}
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
			Modifier.size(248.dp).background(VniDropThemeTokens.qrBacking, RoundedCornerShape(28.dp)).padding(20.dp),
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
		Text(
			stringResource(Res.string.invitation_scan_hint),
			modifier = Modifier.padding(top = 16.dp),
			style = MaterialTheme.typography.bodyMedium,
			color = MaterialTheme.colorScheme.onSurfaceVariant,
		)
		Row(Modifier.fillMaxWidth().padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
			Button(
				onClick = { actions.shareInvitation(ticket, name) { onResult(InvitationAction.Share, it) } },
				enabled = actions.canUseNativeShare,
				modifier = Modifier.weight(1f).height(56.dp),
				contentPadding = ButtonDefaults.ButtonWithIconContentPadding,
			) {
				PlatformIcon(AppIcon.Share, contentDescription = null, modifier = Modifier.size(24.dp))
				Text(stringResource(Res.string.button_native_share), Modifier.padding(start = 8.dp), style = MaterialTheme.typography.titleMedium)
			}
			FilledTonalButton(
				onClick = { actions.exportInvitation(ticket, name) { onResult(InvitationAction.Export, it) } },
				modifier = Modifier.size(56.dp),
				contentPadding = PaddingValues(0.dp),
			) {
				PlatformIcon(AppIcon.Download, stringResource(Res.string.button_save_invitation_file), modifier = Modifier.size(24.dp))
			}
		}
	}
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
private fun LazyListScope.progressSection(transfer: Transfer, events: List<CoreEventModel>, receivers: List<ReceiverRequestModel>) {
	item(key = "progress") {
		val downloading = receivers.filter { it.status == ReceiverDeliveryStatus.Accepted }
		val progress: TransferProgress? = when (transfer.status) {
			TransferStatus.Importing -> progressForTransfer(events, transfer.transferId)
			TransferStatus.Sharing -> activeSendProgress(events, transfer.transferId, downloading.mapTo(mutableSetOf()) { it.progressKey }, transfer.totalSize)
			else -> null
		}
		val delivered = receivers.filter { it.status == ReceiverDeliveryStatus.Completed }
		val title = when {
			transfer.status == TransferStatus.Importing -> progress?.let { stringResource(it.label) } ?: displayNameForStatus(transfer.status)
			transfer.status == TransferStatus.Sharing && downloading.isNotEmpty() -> stringResource(Res.string.progress_sending_to_count, downloading.size)
			transfer.status == TransferStatus.Failed || transfer.status == TransferStatus.Receiving -> displayNameForStatus(transfer.status)
			delivered.size == 1 -> stringResource(Res.string.transfer_sent_to, delivered.single().let { it.receiverName ?: it.receiverDeviceName } ?: stringResource(Res.string.transfer_nearby_device))
			delivered.size > 1 -> pluralStringResource(Res.plurals.transfer_sent_to_count, delivered.size, delivered.size)
			transfer.status == TransferStatus.Sharing -> stringResource(Res.string.progress_waiting_receivers)
			else -> displayNameForStatus(transfer.status)
		}
		val display = senderProgressDisplay(
			status = transfer.status,
			liveFraction = when (transfer.status) {
				TransferStatus.Importing -> progress?.progress ?: 0f
				TransferStatus.Sharing ->
					sendFractionAcrossReceivers(events, transfer.transferId, downloading.map { it.progressKey }, transfer.totalSize)
						?: if (downloading.isNotEmpty()) 0f else null
				else -> null
			},
			deliveredCount = delivered.size,
		)
		val fraction = (display as? SenderProgressDisplay.Live)?.fraction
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
								PlatformIcon(AppIcon.CheckCircle, contentDescription = null, tint = LocalVniDropColors.current.successDefault, modifier = Modifier.size(20.dp))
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
					}
					if (detail != null) {
						Text(detail, Modifier.padding(top = 10.dp), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
					}
				}
			}
		}
	}
}

private fun LazyListScope.receiverSection(
	transfer: Transfer,
	receivers: List<ReceiverRequestModel>,
	loading: Boolean,
	events: List<CoreEventModel>,
) {
	item(key = "receivers-header") { SegmentHeader(stringResource(Res.string.transfer_receivers_title)) }
	if (receivers.isEmpty()) {
		item(key = "receivers-empty") {
			Surface(Modifier.fillMaxWidth().padding(horizontal = 16.dp), shape = segmentShape(0, 1), color = segmentContainerColor) {
				Box(Modifier.heightIn(min = 56.dp).padding(horizontal = 16.dp), contentAlignment = Alignment.CenterStart) {
					if (loading) {
						CircularProgressIndicator(Modifier.size(24.dp))
					} else {
						Text(stringResource(Res.string.transfer_no_requests_yet), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
					}
				}
			}
		}
		return
	}
	itemsIndexed(receivers, key = { _, receiver -> "receiver-${receiver.id}" }) { index, receiver ->
		val progress = if (receiver.status == ReceiverDeliveryStatus.Accepted) {
			progressForReceiver(events, receiver.transferId, receiver.progressKey, transfer.totalSize)
		} else {
			null
		}
		val failed = receiver.status in setOf(ReceiverDeliveryStatus.Failed, ReceiverDeliveryStatus.Refused, ReceiverDeliveryStatus.Expired)
		Surface(
			Modifier.animateItem().fillMaxWidth().padding(horizontal = 16.dp, vertical = SegmentGap / 2),
			shape = segmentShape(index, receivers.size),
			color = segmentContainerColor,
		) {
			Row(
				Modifier.heightIn(min = 72.dp).padding(start = 16.dp, end = 24.dp, top = 8.dp, bottom = 8.dp),
				verticalAlignment = Alignment.CenterVertically,
				horizontalArrangement = Arrangement.spacedBy(16.dp),
			) {
				PlatformIcon(deviceIcon(receiver.receiverPlatform), contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
				Column(Modifier.weight(1f)) {
					Text(
						receiver.receiverName ?: receiver.receiverDeviceName ?: stringResource(Res.string.transfer_nearby_device),
						style = MaterialTheme.typography.bodyLarge,
						maxLines = 1,
						overflow = TextOverflow.Ellipsis,
					)
					Text(
						listOfNotNull(receiverStatusText(receiver.status), progress?.progress?.let { percentLabel(it) }).joinToString(" · "),
						style = MaterialTheme.typography.bodyMedium,
						color = if (failed) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
						maxLines = 1,
						overflow = TextOverflow.Ellipsis,
					)
				}
			}
		}
	}
}

/** Two connected toggle buttons; the pressed one widens, as ButtonGroup does in system apps. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun AccessSection(policy: ShareAccessPolicy, onChange: (ShareAccessPolicy) -> Unit) {
	Column {
		SegmentHeader(stringResource(Res.string.send_access_title))
		ButtonGroup(
			overflowIndicator = {},
			modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp).testTag("transfer-access"),
			horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween),
		) {
			listOf(ShareAccessPolicy.RequireApproval, ShareAccessPolicy.AnyoneWithTransfer).forEachIndexed { index, option ->
				customItem(
					buttonGroupContent = {
						val interaction = remember { MutableInteractionSource() }
						val checked = policy == option
						ToggleButton(
							checked = checked,
							onCheckedChange = { if (it) onChange(option) },
							modifier = Modifier.weight(1f).animateWidth(interaction),
							shapes = if (index == 0) ButtonGroupDefaults.connectedLeadingButtonShapes() else ButtonGroupDefaults.connectedTrailingButtonShapes(),
							colors = ToggleButtonDefaults.colors(
								containerColor = segmentContainerColor,
								contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
							),
							interactionSource = interaction,
						) {
							if (checked) PlatformIcon(AppIcon.Check, contentDescription = null, modifier = Modifier.size(18.dp))
							Text(
								stringResource(if (option == ShareAccessPolicy.RequireApproval) Res.string.send_access_approval else Res.string.access_anyone),
								Modifier.padding(start = if (checked) 8.dp else 0.dp),
							)
						}
					},
					menuContent = {},
				)
			}
		}
		val warning = policy == ShareAccessPolicy.AnyoneWithTransfer
		Text(
			stringResource(if (warning) Res.string.send_access_anyone_warning else Res.string.send_access_approval_description),
			modifier = Modifier.fillMaxWidth().padding(start = 32.dp, end = 32.dp, top = 8.dp),
			style = MaterialTheme.typography.bodyMedium,
			color = if (warning) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
		)
	}
}

@Composable
private fun DetailsOverflow(onDelete: () -> Unit) {
	var expanded by remember { mutableStateOf(false) }
	Box {
		IconButton(onClick = { expanded = true }) { PlatformIcon(AppIcon.MoreVertical, stringResource(Res.string.button_more_actions)) }
		DropdownMenu(expanded, onDismissRequest = { expanded = false }) {
			DropdownMenuItem(
				text = { Text(stringResource(Res.string.button_delete_transfer), color = MaterialTheme.colorScheme.error) },
				onClick = {
					expanded = false
					onDelete()
				},
				modifier = Modifier.testTag("transfer-delete-action"),
			)
		}
	}
}

/**
 * What the sender's progress card shows. A percentage and bar only while bytes move:
 * "0%" and an empty bar before anyone asked, or once a device had already received,
 * read as a transfer still under way.
 */
internal sealed interface SenderProgressDisplay {
	data class Live(val fraction: Float) : SenderProgressDisplay
	data object Delivered : SenderProgressDisplay
	data object Idle : SenderProgressDisplay
}

internal fun senderProgressDisplay(status: TransferStatus, liveFraction: Float?, deliveredCount: Int): SenderProgressDisplay = when {
	liveFraction != null && (status == TransferStatus.Importing || status == TransferStatus.Sharing) -> SenderProgressDisplay.Live(liveFraction)
	deliveredCount > 0 -> SenderProgressDisplay.Delivered
	else -> SenderProgressDisplay.Idle
}

internal fun deviceIcon(platform: DevicePlatform): AppIcon = when (platform) {
	DevicePlatform.ANDROID, DevicePlatform.IOS -> AppIcon.Phone
	DevicePlatform.MACOS, DevicePlatform.WINDOWS, DevicePlatform.LINUX -> AppIcon.Laptop
	DevicePlatform.UNKNOWN -> AppIcon.Device
}
