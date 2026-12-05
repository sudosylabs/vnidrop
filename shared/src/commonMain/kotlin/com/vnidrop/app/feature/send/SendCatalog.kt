package com.vnidrop.app.feature.send

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.ReceiverDeliveryStatus
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.isDesktop
import com.vnidrop.app.ui.components.AppContextMenuItem
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.ui.components.PlatformContextMenu
import com.vnidrop.app.ui.components.ProgressRow
import com.vnidrop.app.ui.components.StatusPill
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.state.TransferProgress
import com.vnidrop.app.ui.state.activeSendProgress
import com.vnidrop.app.ui.state.displayNameForStatus
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.state.progressForTransfer
import com.vnidrop.app.ui.theme.LocalVniDropColors
import org.jetbrains.compose.resources.decodeToImageBitmap
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_delete_transfer
import vnidrop.shared.generated.resources.button_more_actions
import vnidrop.shared.generated.resources.send_new_transfer_title
import vnidrop.shared.generated.resources.send_stop_sharing
import vnidrop.shared.generated.resources.transfer_share_title

@Composable
internal fun SendTransferRow(
	transfer: Transfer,
	thumbnailBytes: ByteArray?,
	receivers: List<ReceiverRequestModel>,
	events: List<CoreEventModel>,
	onClick: () -> Unit,
	onShare: () -> Unit,
	onStopSharing: () -> Unit,
	onDelete: () -> Unit,
) {
	val activeReceiverEndpointIds = receivers
		.filter { it.status == ReceiverDeliveryStatus.Accepted }
		.mapTo(mutableSetOf()) { it.progressKey }
	val progress = when (transfer.status) {
		TransferStatus.Importing -> progressForTransfer(events, transfer.transferId)
		TransferStatus.Sharing -> activeSendProgress(events, transfer.transferId, activeReceiverEndpointIds, transfer.totalSize)
		else -> null
	}
	TransferListItem(transfer, thumbnailBytes, progress, onClick, onShare, onStopSharing, onDelete)
}

@Composable
private fun TransferListItem(
	transfer: Transfer,
	thumbnailBytes: ByteArray?,
	progress: TransferProgress?,
	onClick: () -> Unit,
	onShare: () -> Unit,
	onStopSharing: () -> Unit,
	onDelete: () -> Unit,
) {
	if (LocalUiPlatform.current == UiPlatform.Android) {
		ListItem(
			modifier = Modifier.clickable(onClick = onClick),
			headlineContent = { Text(transfer.transferName ?: stringResource(Res.string.send_new_transfer_title), maxLines = 1, overflow = TextOverflow.MiddleEllipsis) },
			supportingContent = {
				Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
					Text("${formatBytes(transfer.totalSize)} · ${displayNameForStatus(transfer.status)}", style = MaterialTheme.typography.bodyMedium)
					if (progress != null) ProgressRow(label = progress.label, progress = progress.progress, detail = progress.detail)
				}
			},
			leadingContent = { FileArtwork(thumbnailBytes, Modifier.size(40.dp).clip(MaterialTheme.shapes.small)) },
			trailingContent = { TransferActionsMenu(transfer, onShare, onStopSharing, onDelete) },
			colors = ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.surface),
		)
		return
	}
	val colors = LocalVniDropColors.current
	val usesDesktopMenu = LocalUiPlatform.current.isDesktop
	val contextMenuItems = buildList {
		if (transfer.ticket != null) add(AppContextMenuItem(stringResource(Res.string.transfer_share_title), onShare))
		if (transfer.status == TransferStatus.Sharing) add(AppContextMenuItem(stringResource(Res.string.send_stop_sharing), onStopSharing))
		add(AppContextMenuItem(stringResource(Res.string.button_delete_transfer), onDelete))
	}
	PlatformContextMenu(if (usesDesktopMenu) contextMenuItems else emptyList()) {
		Surface(onClick = onClick, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(16.dp), color = colors.backgroundSurface200) {
			Row(modifier = Modifier.fillMaxWidth().padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
			Box(
				modifier = Modifier.size(44.dp).background(colors.backgroundSurface300, RoundedCornerShape(12.dp)),
				contentAlignment = Alignment.Center,
			) {
				FileArtwork(thumbnailBytes, Modifier.fillMaxSize())
			}
			Spacer(Modifier.width(12.dp))
			Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
				Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
					Text(
						transfer.transferName ?: stringResource(Res.string.send_new_transfer_title),
						modifier = Modifier.weight(1f, fill = false),
						style = MaterialTheme.typography.bodyLarge,
						fontWeight = FontWeight.SemiBold,
						maxLines = 1,
						overflow = TextOverflow.Ellipsis,
					)
					Spacer(Modifier.width(8.dp))
					StatusPill(displayNameForStatus(transfer.status), tone = transfer.status.pillTone())
				}
				Text(
					"${formatBytes(transfer.totalSize)} · ${accessPolicyLabel(transfer.accessPolicy)}",
					color = colors.foregroundLighter,
					style = MaterialTheme.typography.bodySmall,
					maxLines = 1,
					overflow = TextOverflow.Ellipsis,
				)
				if (progress != null && transfer.status in setOf(TransferStatus.Importing, TransferStatus.Sharing)) {
					ProgressRow(label = progress.label, progress = progress.progress, detail = progress.detail)
				}
			}
				if (!usesDesktopMenu) TransferActionsMenu(transfer, onShare, onStopSharing, onDelete)
			}
		}
	}
}

@Composable
private fun TransferActionsMenu(
	transfer: Transfer,
	onShare: () -> Unit,
	onStopSharing: () -> Unit,
	onDelete: () -> Unit,
) {
	var expanded by remember { mutableStateOf(false) }
	val moreActionsLabel = stringResource(Res.string.button_more_actions)
	Box {
		IconButton(
			onClick = { expanded = true },
			modifier = Modifier.semantics {
				contentDescription = moreActionsLabel
			},
		) {
			PlatformIcon(
				AppIcon.MoreVertical,
				contentDescription = null,
				tint = LocalVniDropColors.current.foregroundLighter,
			)
		}
		DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
			if (transfer.ticket != null) {
				DropdownMenuItem(
					text = { Text(stringResource(Res.string.transfer_share_title)) },
					onClick = {
						expanded = false
						onShare()
					},
					leadingIcon = { PlatformIcon(AppIcon.Share, contentDescription = null) },
				)
			}
			if (transfer.status == TransferStatus.Sharing) {
				DropdownMenuItem(
					text = { Text(stringResource(Res.string.send_stop_sharing)) },
					onClick = {
						expanded = false
						onStopSharing()
					},
					leadingIcon = { PlatformIcon(AppIcon.StopCircle, contentDescription = null) },
				)
			}
			DropdownMenuItem(
				text = { Text(stringResource(Res.string.button_delete_transfer)) },
				onClick = {
					expanded = false
					onDelete()
				},
				leadingIcon = {
					PlatformIcon(
						AppIcon.Delete,
						contentDescription = null,
						tint = LocalVniDropColors.current.destructiveDefault,
					)
				},
			)
		}
	}
}

@Composable
internal fun FileArtwork(thumbnailBytes: ByteArray?, modifier: Modifier = Modifier) {
	val bitmap = remember(thumbnailBytes) { thumbnailBytes?.let { runCatching { it.decodeToImageBitmap() }.getOrNull() } }
	if (bitmap != null) {
		androidx.compose.foundation.Image(
			bitmap = bitmap,
			contentDescription = null,
			modifier = modifier.clip(RoundedCornerShape(10.dp)),
			contentScale = ContentScale.Crop,
		)
	} else {
		Box(modifier, contentAlignment = Alignment.Center) {
			PlatformIcon(AppIcon.File, contentDescription = null, tint = LocalVniDropColors.current.foregroundLight, modifier = Modifier.size(22.dp))
		}
	}
}

private fun TransferStatus.pillTone(): PillTone = when (this) {
	TransferStatus.Sharing, TransferStatus.Done -> PillTone.Brand
	TransferStatus.Importing, TransferStatus.Receiving -> PillTone.Warning
	TransferStatus.Failed, TransferStatus.Cancelled -> PillTone.Destructive
	TransferStatus.Stopped -> PillTone.Neutral
}
