package com.vnidrop.app.feature.send

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ButtonDefaults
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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.ReceiverDeliveryStatus
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.ui.components.StatusChip
import com.vnidrop.app.ui.components.tonalColors
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.displayNameForStatus
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.state.progressForReceiver
import org.jetbrains.compose.resources.pluralStringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_back
import vnidrop.shared.generated.resources.button_delete_transfer
import vnidrop.shared.generated.resources.button_invite
import vnidrop.shared.generated.resources.button_more_actions
import vnidrop.shared.generated.resources.format_percent
import vnidrop.shared.generated.resources.progress_sending_to_count
import vnidrop.shared.generated.resources.send_new_transfer_title
import vnidrop.shared.generated.resources.send_stop_sharing
import vnidrop.shared.generated.resources.transfer_activity_title
import vnidrop.shared.generated.resources.transfer_file_count
import vnidrop.shared.generated.resources.transfer_nearby_device
import vnidrop.shared.generated.resources.transfer_no_activity
import vnidrop.shared.generated.resources.transfer_no_receivers
import vnidrop.shared.generated.resources.transfer_receivers_description
import vnidrop.shared.generated.resources.transfer_receivers_pending
import vnidrop.shared.generated.resources.transfer_receivers_title

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
internal fun AndroidTransferDetails(
	transfer: Transfer,
	events: List<CoreEventModel>,
	receivers: List<ReceiverRequestModel>,
	loadingReceivers: Boolean,
	onBack: () -> Unit,
	onInvite: () -> Unit,
	onStopSharing: () -> Unit,
	onDelete: () -> Unit,
) {
	val live = transfer.status == TransferStatus.Importing || transfer.status == TransferStatus.Sharing
	Scaffold(
		containerColor = MaterialTheme.colorScheme.surface,
		topBar = {
			TopAppBar(
				title = { Text(transfer.transferName ?: stringResource(Res.string.send_new_transfer_title), maxLines = 1, overflow = TextOverflow.MiddleEllipsis) },
				navigationIcon = {
					IconButton(onClick = onBack) { PlatformIcon(AppIcon.ArrowBack, stringResource(Res.string.button_back)) }
				},
				actions = { DetailsOverflow(onDelete) },
				colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surface),
			)
		},
		bottomBar = {
			if (live) Row(
				Modifier.fillMaxWidth().navigationBarsPadding().padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 20.dp),
				horizontalArrangement = Arrangement.spacedBy(8.dp),
			) {
				if (transfer.status == TransferStatus.Sharing) {
					val error = MaterialTheme.colorScheme.error
					OutlinedButton(
						onClick = onStopSharing,
						modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("transfer-stop-sharing-action"),
						colors = ButtonDefaults.outlinedButtonColors(contentColor = error),
						border = BorderStroke(1.dp, error),
					) { Text(stringResource(Res.string.send_stop_sharing)) }
				}
				FilledTonalButton(onClick = onInvite, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
					PlatformIcon(AppIcon.QrCode, contentDescription = null, modifier = Modifier.size(ButtonDefaults.IconSize))
					Text(stringResource(Res.string.button_invite), Modifier.padding(start = ButtonDefaults.IconSpacing))
				}
			}
		},
	) { insets ->
		LazyColumn(
			modifier = Modifier.fillMaxSize().padding(insets).consumeWindowInsets(insets).testTag("android-transfer-details"),
			contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
			verticalArrangement = Arrangement.spacedBy(12.dp),
		) {
			item(key = "chips") { SummaryChips(transfer, receivers) }
			item(key = "receivers") { ReceiversCard(transfer, receivers, loadingReceivers, events) }
			item(key = "activity") { ActivityCard(transfer, events) }
		}
	}
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SummaryChips(transfer: Transfer, receivers: List<ReceiverRequestModel>) {
	val sending = receivers.count { it.status == ReceiverDeliveryStatus.Accepted }
	val waiting = receivers.count { it.status == ReceiverDeliveryStatus.Requested }
	FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
		if (transfer.status == TransferStatus.Sharing && sending > 0) {
			StatusChip(stringResource(Res.string.progress_sending_to_count, sending), tone = PillTone.Brand, icon = AppIcon.Send)
		} else {
			StatusChip(displayNameForStatus(transfer.status), tone = transfer.status.detailsTone())
		}
		if (waiting > 0) StatusChip(stringResource(Res.string.transfer_receivers_pending, waiting), tone = PillTone.Secondary)
		val count = transfer.fileCount.coerceAtMost(Int.MAX_VALUE.toULong()).toInt()
		StatusChip("${pluralStringResource(Res.plurals.transfer_file_count, count, count)} · ${formatBytes(transfer.totalSize)}")
	}
}

@Composable
private fun DetailsCard(content: @Composable () -> Unit) {
	Column(
		Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainer, RoundedCornerShape(20.dp)).padding(vertical = 4.dp),
	) { content() }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ReceiversCard(transfer: Transfer, receivers: List<ReceiverRequestModel>, loading: Boolean, events: List<CoreEventModel>) {
	DetailsCard {
		Text(stringResource(Res.string.transfer_receivers_title), Modifier.padding(start = 16.dp, end = 16.dp, top = 12.dp), style = MaterialTheme.typography.titleSmall)
		Text(
			stringResource(Res.string.transfer_receivers_description),
			Modifier.padding(start = 16.dp, end = 16.dp, bottom = 4.dp),
			style = MaterialTheme.typography.bodyMedium,
			color = MaterialTheme.colorScheme.onSurfaceVariant,
		)
		when {
			loading && receivers.isEmpty() -> Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) {
				CircularProgressIndicator(Modifier.size(24.dp))
			}
			receivers.isEmpty() -> Text(
				stringResource(Res.string.transfer_no_receivers),
				Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
				style = MaterialTheme.typography.bodyMedium,
				color = MaterialTheme.colorScheme.onSurfaceVariant,
			)
			else -> receivers.forEach { receiver ->
				val progress = when (receiver.status) {
					ReceiverDeliveryStatus.Accepted -> progressForReceiver(events, receiver.transferId, receiver.progressKey, transfer.totalSize)
					else -> null
				}
				val (tone, icon) = receiver.status.receiverTone()
				val (avatarBg, avatarFg) = tone.tonalColors()
				val status = receiverStatusText(receiver.status)
				Row(
					Modifier.fillMaxWidth().heightIn(min = 72.dp).padding(horizontal = 16.dp, vertical = 12.dp),
					verticalAlignment = Alignment.CenterVertically,
					horizontalArrangement = Arrangement.spacedBy(16.dp),
				) {
					Box(Modifier.size(40.dp).background(avatarBg, CircleShape), contentAlignment = Alignment.Center) {
						PlatformIcon(icon, contentDescription = null, tint = avatarFg, modifier = Modifier.size(20.dp))
					}
					Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
						Text(
							receiver.receiverName ?: receiver.receiverDeviceName ?: stringResource(Res.string.transfer_nearby_device),
							style = MaterialTheme.typography.titleMedium,
							maxLines = 1,
							overflow = TextOverflow.Ellipsis,
						)
						val fraction = progress?.progress
						Text(
							listOfNotNull(status, progress?.detail, fraction?.let { stringResource(Res.string.format_percent, (it * 100).toInt()) }).joinToString(" · "),
							style = MaterialTheme.typography.bodyMedium,
							color = MaterialTheme.colorScheme.onSurfaceVariant,
						)
						receiver.reason?.takeIf(String::isNotBlank)?.let {
							Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
						}
						if (fraction != null) LinearWavyProgressIndicator(progress = { fraction }, modifier = Modifier.fillMaxWidth().padding(top = 2.dp))
					}
				}
			}
		}
	}
}

@Composable
private fun ActivityCard(transfer: Transfer, events: List<CoreEventModel>) {
	val visible = events.filter { it.transferId == transfer.transferId && it.isMeaningfulActivity() }.sortedByDescending(CoreEventModel::timestamp)
	DetailsCard {
		Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
			Text(stringResource(Res.string.transfer_activity_title), style = MaterialTheme.typography.titleSmall)
			if (visible.isEmpty()) {
				Text(stringResource(Res.string.transfer_no_activity), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
			} else visible.forEach { event ->
				Text(eventTitle(event), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
			}
		}
	}
}

@Composable
private fun DetailsOverflow(onDelete: () -> Unit) {
	var expanded by remember { mutableStateOf(false) }
	Box {
		IconButton(onClick = { expanded = true }) { PlatformIcon(AppIcon.MoreVertical, stringResource(Res.string.button_more_actions)) }
		DropdownMenu(expanded, onDismissRequest = { expanded = false }) {
			DropdownMenuItem(
				text = { Text(stringResource(Res.string.button_delete_transfer)) },
				onClick = {
					expanded = false
					onDelete()
				},
				modifier = Modifier.testTag("transfer-delete-action"),
				leadingIcon = { PlatformIcon(AppIcon.Delete, contentDescription = null, tint = MaterialTheme.colorScheme.error) },
			)
		}
	}
}

private fun TransferStatus.detailsTone(): PillTone = when (this) {
	TransferStatus.Importing, TransferStatus.Sharing, TransferStatus.Receiving -> PillTone.Brand
	TransferStatus.Done -> PillTone.Success
	TransferStatus.Failed -> PillTone.Destructive
	TransferStatus.Cancelled, TransferStatus.Stopped -> PillTone.Neutral
}

private fun ReceiverDeliveryStatus.receiverTone(): Pair<PillTone, AppIcon> = when (this) {
	ReceiverDeliveryStatus.Requested -> PillTone.Brand to AppIcon.Shield
	ReceiverDeliveryStatus.Accepted -> PillTone.Secondary to AppIcon.Download
	ReceiverDeliveryStatus.Completed -> PillTone.Success to AppIcon.Check
	ReceiverDeliveryStatus.Failed -> PillTone.Destructive to AppIcon.Close
	ReceiverDeliveryStatus.Refused, ReceiverDeliveryStatus.Expired, ReceiverDeliveryStatus.Unknown -> PillTone.Neutral to AppIcon.Device
}
