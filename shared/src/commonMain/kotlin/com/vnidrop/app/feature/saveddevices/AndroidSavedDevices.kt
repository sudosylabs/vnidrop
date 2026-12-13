package com.vnidrop.app.feature.saveddevices

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.DeviceRelationshipModel
import com.vnidrop.app.core.DeviceRelationshipStateModel
import com.vnidrop.app.core.SavedDeviceModel
import com.vnidrop.app.core.TargetedTransferStateModel
import com.vnidrop.app.ui.components.SegmentHeader
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.ui.components.StatusChip
import com.vnidrop.app.ui.components.tonalColors
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.platform.FullscreenDialog
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.state.relativeDayText
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.pluralStringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.*

/** Android Devices tab: requests that need a decision first, then saved and pending devices. */
@Composable
internal fun AndroidSavedDevicesList(
	state: SavedDevicesState,
	onRetry: () -> Unit,
	onRememberEligible: (String) -> Unit,
	onDeclineEligible: (String) -> Unit,
	onAcceptIncoming: (String) -> Unit,
	onDeclineIncoming: (String) -> Unit,
	onAcceptOffer: (String) -> Unit,
	onDeclineOffer: (String) -> Unit,
	onOpenDevice: (String) -> Unit,
) {
	LazyColumn(Modifier.fillMaxSize().testTag("android-saved-devices"), contentPadding = PaddingValues(bottom = 96.dp)) {
		savedDeviceItems(
			state, onRetry, onRememberEligible, onDeclineEligible, onAcceptIncoming, onDeclineIncoming,
			onAcceptOffer, onDeclineOffer, onOpenDevice,
		)
	}
}

/**
 * Requests that need a decision, then saved and pending devices, as list items:
 * the Devices page and the Android home show the same rows.
 */
internal fun LazyListScope.savedDeviceItems(
	state: SavedDevicesState,
	onRetry: () -> Unit,
	onRememberEligible: (String) -> Unit,
	onDeclineEligible: (String) -> Unit,
	onAcceptIncoming: (String) -> Unit,
	onDeclineIncoming: (String) -> Unit,
	onAcceptOffer: (String) -> Unit,
	onDeclineOffer: (String) -> Unit,
	onOpenDevice: (String) -> Unit,
	emptyBody: StringResource? = null,
) {
	val incoming = state.pendingRelationships.filter { it.state == DeviceRelationshipStateModel.PendingIncoming }
	val outgoing = state.pendingRelationships.filter { it.state != DeviceRelationshipStateModel.PendingIncoming }
	val needsAttention = state.targetedOffers.pending.isNotEmpty() || state.eligibilities.isNotEmpty() || incoming.isNotEmpty()
	val hasDevices = state.savedDevices.isNotEmpty() || outgoing.isNotEmpty()
	if (state.isLoading) item(key = "loading") { LinearProgressIndicator(Modifier.fillMaxWidth()) }
	if (state.loadFailed) item(key = "load-failed") {
		Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
			Text(stringResource(Res.string.saved_devices_load_failed), Modifier.weight(1f), color = MaterialTheme.colorScheme.onSurfaceVariant)
			TextButton(onClick = onRetry) { Text(stringResource(Res.string.button_retry)) }
		}
	}
	if (needsAttention) {
		item(key = "attention") { SegmentHeader(stringResource(Res.string.saved_devices_attention_title)) }
		items(state.targetedOffers.pending, key = { "offer-${it.transferId}" }) { offer ->
			val busy = offer.transferId in state.targetedOffers.respondingIds
			DeviceRow(
				icon = AppIcon.Download,
				title = offer.transferName.ifBlank { stringResource(Res.string.saved_devices_unnamed) },
				subtitle = stringResource(Res.string.saved_devices_transfer_direction_incoming, deviceName(state.targetedOffers.senderDisplayNames[offer.senderEndpointId])),
				busy = busy,
			) {
				TextButton(onClick = { onDeclineOffer(offer.transferId) }, enabled = !busy) { Text(stringResource(Res.string.offer_decline)) }
				FilledTonalButton(onClick = { onAcceptOffer(offer.transferId) }, enabled = !busy) { Text(stringResource(Res.string.offer_accept)) }
			}
		}
		items(incoming, key = { "incoming-${it.remoteEndpointId}" }) { relationship ->
			val busy = relationship.remoteEndpointId in state.busyPeerIds
			DeviceRow(
				icon = AppIcon.Device,
				title = deviceName(state.remoteNameOf(relationship)),
				subtitle = stringResource(Res.string.saved_devices_pending_incoming),
				busy = busy,
			) {
				TextButton(onClick = { onDeclineIncoming(relationship.remoteEndpointId) }, enabled = !busy) { Text(stringResource(Res.string.saved_devices_decline_action)) }
				FilledTonalButton(onClick = { onAcceptIncoming(relationship.remoteEndpointId) }, enabled = !busy) { Text(stringResource(Res.string.saved_devices_accept_pairing_action)) }
			}
		}
		items(state.eligibilities, key = { "eligible-${it.peerEndpointId}" }) { eligibility ->
			val busy = eligibility.peerEndpointId in state.busyPeerIds
			DeviceRow(
				icon = AppIcon.Device,
				title = deviceName(eligibility.remoteDisplayName),
				subtitle = stringResource(Res.string.saved_devices_eligibility_title),
				busy = busy,
				avatar = PillTone.Secondary,
			) {
				TextButton(onClick = { onDeclineEligible(eligibility.peerEndpointId) }, enabled = !busy) { Text(stringResource(Res.string.saved_devices_decline_action)) }
				FilledTonalButton(onClick = { onRememberEligible(eligibility.peerEndpointId) }, enabled = !busy) { Text(stringResource(Res.string.saved_devices_remember_action)) }
			}
		}
	}
	if (hasDevices) {
		item(key = "saved") { SegmentHeader(stringResource(Res.string.saved_devices_list_title)) }
		items(state.savedDevices, key = { "saved-${it.endpointId}" }) { device ->
			val busy = device.endpointId in state.busyPeerIds
			DeviceRow(
				icon = AppIcon.Device,
				title = device.displayName(),
				subtitle = deviceTransferSummary(state.targetedTransfers.filter { it.peerEndpointId == device.endpointId })
					?: device.lastAuthenticatedAt?.let {
						stringResource(Res.string.saved_devices_last_seen, relativeDayText(it))
					},
				busy = busy,
				modifier = Modifier.testTag("saved-device-${device.endpointId}").clickable { onOpenDevice(device.endpointId) },
			) { if (!busy) PlatformIcon(AppIcon.ChevronRight, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant) }
		}
		items(outgoing, key = { "outgoing-${it.remoteEndpointId}" }) { relationship ->
			DeviceRow(
				icon = AppIcon.Device,
				title = deviceName(state.remoteNameOf(relationship)),
				subtitle = stringResource(Res.string.saved_devices_pending_outgoing),
				busy = false,
				avatar = PillTone.Neutral,
			) { StatusChip(stringResource(Res.string.status_pending), tone = PillTone.Neutral) }
		}
	}
	if (!needsAttention && !hasDevices && !state.isLoading) {
		if (emptyBody == null) {
			item(key = "empty") { SavedDevicesEmpty(Modifier.fillParentMaxHeight(0.8f)) }
		} else {
			item(key = "saved") { SegmentHeader(stringResource(Res.string.saved_devices_list_title)) }
			item(key = "empty") { SavedDevicesEmpty(Modifier.padding(vertical = 32.dp), stringResource(emptyBody)) }
		}
	}
}

private fun SavedDevicesState.remoteNameOf(relationship: DeviceRelationshipModel): String? =
	eligibilities.firstOrNull { it.peerEndpointId == relationship.remoteEndpointId }?.remoteDisplayName
		?: relationship.remoteDisplayName

@Composable
private fun deviceName(name: String?): String = name?.takeIf(String::isNotBlank) ?: stringResource(Res.string.saved_devices_unnamed)

@Composable
private fun deviceTransferSummary(transfers: List<SavedDeviceTransferItem>): String? {
	val interrupted = transfers.count { it.state == TargetedTransferStateModel.Interrupted }
	val waiting = transfers.count { it.state == TargetedTransferStateModel.AwaitingApproval }
	return listOfNotNull(
		interrupted.takeIf { it > 0 }?.let { pluralStringResource(Res.plurals.saved_devices_interrupted_count, it, it) },
		waiting.takeIf { it > 0 }?.let { stringResource(Res.string.saved_devices_waiting_approval_count, it) },
	).joinToString(" · ").ifEmpty { null }
}

@Composable
private fun DeviceRow(
	icon: AppIcon,
	title: String,
	subtitle: String?,
	busy: Boolean,
	modifier: Modifier = Modifier,
	avatar: PillTone = PillTone.Brand,
	trailing: @Composable RowScope.() -> Unit,
) {
	Row(
		modifier.fillMaxWidth().heightIn(min = 72.dp).padding(horizontal = 16.dp, vertical = 8.dp),
		verticalAlignment = Alignment.CenterVertically,
		horizontalArrangement = Arrangement.spacedBy(12.dp),
	) {
		val (background, foreground) = avatar.tonalColors()
		Box(Modifier.size(40.dp).background(background, CircleShape), contentAlignment = Alignment.Center) {
			PlatformIcon(icon, contentDescription = null, tint = foreground, modifier = Modifier.size(20.dp))
		}
		Column(Modifier.weight(1f)) {
			Text(title, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
			subtitle?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant) }
		}
		if (busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
		trailing()
	}
}

@Composable
private fun SavedDevicesEmpty(modifier: Modifier = Modifier, body: String? = null) {
	Column(
		modifier.fillMaxWidth().padding(horizontal = 40.dp),
		horizontalAlignment = Alignment.CenterHorizontally,
		verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically),
	) {
		PlatformIcon(AppIcon.Device, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(48.dp).testTag("saved-devices-empty-icon"))
		Text(stringResource(Res.string.saved_devices_empty_title), Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge, textAlign = TextAlign.Center)
		Text(
			body ?: "${stringResource(Res.string.saved_devices_empty)} ${stringResource(Res.string.saved_devices_empty_approval_note)}",
			style = MaterialTheme.typography.bodyMedium,
			color = MaterialTheme.colorScheme.onSurfaceVariant,
			textAlign = TextAlign.Center,
		)
	}
}

/** Full-screen saved device: identity, Send / Label / Forget, Block in the overflow, then direct transfers. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AndroidSavedDeviceDetails(
	device: SavedDeviceModel,
	transfers: List<SavedDeviceTransferItem>,
	busy: Boolean,
	busyTransferIds: Set<String>,
	pullingTransferIds: Set<String>,
	onDismiss: () -> Unit,
	onSend: () -> Unit,
	onOpenLabel: () -> Unit,
	onForget: () -> Unit,
	onBlock: () -> Unit,
	onTransferAction: (String, SavedDeviceTransferAction) -> Unit,
) {
	var menuExpanded by remember(device.endpointId) { mutableStateOf(false) }
	var pendingAction by remember(device.endpointId) { mutableStateOf<DeviceDestructiveAction?>(null) }
	val title = device.displayName()
	FullscreenDialog(onDismiss) {
		Scaffold(
			containerColor = MaterialTheme.colorScheme.surface,
			topBar = {
				TopAppBar(
					title = {},
					navigationIcon = { IconButton(onClick = onDismiss) { PlatformIcon(AppIcon.ArrowBack, stringResource(Res.string.button_back)) } },
					actions = {
						if (busy) CircularProgressIndicator(Modifier.padding(end = 8.dp).size(20.dp), strokeWidth = 2.dp)
						Box {
							IconButton(onClick = { menuExpanded = true }, enabled = !busy) {
								PlatformIcon(AppIcon.MoreVertical, stringResource(Res.string.saved_devices_more_actions, title))
							}
							DropdownMenu(menuExpanded, onDismissRequest = { menuExpanded = false }) {
								DropdownMenuItem(
									text = { Text(stringResource(Res.string.saved_devices_block_action)) },
									onClick = { menuExpanded = false; pendingAction = DeviceDestructiveAction.Block },
									leadingIcon = { PlatformIcon(AppIcon.Lock, contentDescription = null) },
								)
							}
						}
					},
					colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surface),
				)
			},
		) { insets ->
			LazyColumn(
				Modifier.fillMaxSize().padding(insets).consumeWindowInsets(insets),
				contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
				verticalArrangement = Arrangement.spacedBy(12.dp),
			) {
				item(key = "identity") {
					Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
						Box(Modifier.size(64.dp).background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(20.dp)), contentAlignment = Alignment.Center) {
							PlatformIcon(AppIcon.Device, contentDescription = null, tint = MaterialTheme.colorScheme.onPrimaryContainer, modifier = Modifier.size(28.dp))
						}
						Column(Modifier.weight(1f)) {
							Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
							val remote = device.remoteDisplayName?.takeIf { device.localLabel?.isNotBlank() == true && it.isNotBlank() }
								?.let { stringResource(Res.string.saved_devices_authenticated_name, it) }
							val endpoint = stringResource(Res.string.saved_devices_endpoint, shortDeviceEndpoint(device.endpointId))
							Text(
								remote?.let { stringResource(Res.string.format_separated_pair, it, endpoint) } ?: endpoint,
								style = MaterialTheme.typography.bodySmall,
								color = MaterialTheme.colorScheme.onSurfaceVariant,
							)
						}
					}
				}
				item(key = "actions") {
					Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
						Button(onClick = onSend, enabled = !busy, modifier = Modifier.weight(1f)) {
							PlatformIcon(AppIcon.Send, contentDescription = null, modifier = Modifier.size(ButtonDefaults.IconSize))
							Text(stringResource(Res.string.saved_devices_send_action), Modifier.padding(start = ButtonDefaults.IconSpacing))
						}
						FilledTonalButton(onClick = onOpenLabel, enabled = !busy) { Text(stringResource(Res.string.saved_devices_label_action)) }
						FilledTonalButton(onClick = { pendingAction = DeviceDestructiveAction.Forget }, enabled = !busy) {
							Text(stringResource(Res.string.saved_devices_forget_action))
						}
					}
				}
				item(key = "transfers-title") {
					Text(
						stringResource(Res.string.saved_devices_transfers_title),
						Modifier.padding(top = 8.dp).semantics { heading() },
						style = MaterialTheme.typography.titleSmall,
					)
				}
				if (transfers.isEmpty()) item(key = "transfers-empty") {
					Text(stringResource(Res.string.saved_devices_transfer_empty), color = MaterialTheme.colorScheme.onSurfaceVariant)
				}
				items(transfers, key = { "targeted-${it.id}" }) { transfer ->
					DirectTransferCard(
						transfer,
						busy = transfer.id in busyTransferIds || transfer.id in pullingTransferIds,
						cancelEnabled = transfer.id !in busyTransferIds,
						onAction = { onTransferAction(transfer.id, it) },
					)
				}
			}
		}
	}
	pendingAction?.let { action ->
		val isBlock = action == DeviceDestructiveAction.Block
		AlertDialog(
			onDismissRequest = { pendingAction = null },
			title = { Text(stringResource(if (isBlock) Res.string.saved_devices_block_confirm_title else Res.string.saved_devices_forget_confirm_title)) },
			text = { Text(stringResource(if (isBlock) Res.string.saved_devices_block_confirm_body else Res.string.saved_devices_forget_confirm_body, title)) },
			confirmButton = {
				TextButton(
					onClick = {
						pendingAction = null
						onDismiss()
						if (isBlock) onBlock() else onForget()
					},
				) { Text(stringResource(if (isBlock) Res.string.saved_devices_block_action else Res.string.saved_devices_forget_action), color = MaterialTheme.colorScheme.error) }
			},
			dismissButton = { TextButton(onClick = { pendingAction = null }) { Text(stringResource(Res.string.button_cancel)) } },
		)
	}
}

@Composable
private fun DirectTransferCard(
	transfer: SavedDeviceTransferItem,
	busy: Boolean,
	cancelEnabled: Boolean,
	onAction: (SavedDeviceTransferAction) -> Unit,
) {
	val incoming = transfer.direction == SavedDeviceTransferDirection.Incoming
	Surface(color = MaterialTheme.colorScheme.surfaceContainer, shape = RoundedCornerShape(16.dp)) {
		Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 12.dp, top = 12.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
			Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
				PlatformIcon(if (incoming) AppIcon.Download else AppIcon.Send, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(24.dp))
				Column(Modifier.weight(1f)) {
					Text(
						transfer.transferName.ifBlank { stringResource(Res.string.saved_devices_unnamed) },
						style = MaterialTheme.typography.titleSmall,
						maxLines = 1,
						overflow = TextOverflow.MiddleEllipsis,
					)
					val peer = stringResource(
						if (incoming) Res.string.saved_devices_transfer_direction_incoming else Res.string.saved_devices_transfer_direction_outgoing,
						deviceName(transfer.peerDisplayName),
					)
					val count = transfer.fileCount.coerceAtMost(Int.MAX_VALUE.toULong()).toInt()
					val amount = if (transfer.progressFraction != null) {
						stringResource(Res.string.saved_devices_transfer_progress, formatBytes(transfer.verifiedBytes), formatBytes(transfer.totalSize))
					} else {
						"${pluralStringResource(Res.plurals.transfer_file_count, count, count)} · ${formatBytes(transfer.totalSize)}"
					}
					Text("$peer · $amount", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
				}
				if (busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
				StatusChip(stringResource(transfer.state.labelResource()), tone = transfer.state.tone())
			}
			transfer.progressFraction?.let { LinearProgressIndicator(progress = { it }, modifier = Modifier.fillMaxWidth()) }
			DirectTransferActions(transfer.availableActions, busy, cancelEnabled, onAction)
		}
	}
}

/** One tonal primary action (Receive, Resume, or Cancel when it is the only one); the rest as text buttons. */
@Composable
private fun DirectTransferActions(
	actions: List<SavedDeviceTransferAction>,
	busy: Boolean,
	cancelEnabled: Boolean,
	onAction: (SavedDeviceTransferAction) -> Unit,
) {
	if (actions.isEmpty()) return
	val primary = actions.firstOrNull { it == SavedDeviceTransferAction.Receive || it == SavedDeviceTransferAction.Resume }
		?: actions.firstOrNull { it == SavedDeviceTransferAction.Cancel }
	Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)) {
		actions.filter { it != primary }.forEach { action ->
			TextButton(onClick = { onAction(action) }, enabled = action.enabled(busy, cancelEnabled)) { Text(stringResource(action.label())) }
		}
		primary?.let { action ->
			FilledTonalButton(onClick = { onAction(action) }, enabled = action.enabled(busy, cancelEnabled)) { Text(stringResource(action.label())) }
		}
	}
}

private fun SavedDeviceTransferAction.enabled(busy: Boolean, cancelEnabled: Boolean): Boolean =
	if (this == SavedDeviceTransferAction.Cancel) cancelEnabled else !busy

private fun SavedDeviceTransferAction.label() = when (this) {
	SavedDeviceTransferAction.Receive -> Res.string.saved_devices_transfer_receive
	SavedDeviceTransferAction.Resume -> Res.string.saved_devices_transfer_resume
	SavedDeviceTransferAction.Cancel -> Res.string.saved_devices_transfer_cancel
	SavedDeviceTransferAction.Delete -> Res.string.saved_devices_transfer_delete
}

private fun TargetedTransferStateModel.tone(): PillTone = when (this) {
	TargetedTransferStateModel.Preparing,
	TargetedTransferStateModel.Offering,
	TargetedTransferStateModel.AwaitingApproval,
	TargetedTransferStateModel.Approved -> PillTone.Secondary
	TargetedTransferStateModel.Connecting,
	TargetedTransferStateModel.Transferring -> PillTone.Brand
	TargetedTransferStateModel.Interrupted -> PillTone.Warning
	TargetedTransferStateModel.Completed -> PillTone.Success
	TargetedTransferStateModel.Failed -> PillTone.Destructive
	TargetedTransferStateModel.Declined,
	TargetedTransferStateModel.Cancelled,
	TargetedTransferStateModel.Deleted -> PillTone.Neutral
}
