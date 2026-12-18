package com.vnidrop.app.feature.saveddevices

import com.vnidrop.app.ui.components.androidFilledButtonColors
import uniffi.vnidrop.DeviceFormFactor
import uniffi.vnidrop.DevicePlatform
import com.vnidrop.app.ui.components.AndroidBottomButtonHeight
import com.vnidrop.app.ui.components.AndroidSegments
import com.vnidrop.app.ui.components.AndroidListRow
import com.vnidrop.app.ui.components.AndroidHero
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.platform.LocalClipboardManager
import com.vnidrop.app.feature.send.deviceIcon
import com.vnidrop.app.ui.components.segmentItem
import com.vnidrop.app.ui.components.AndroidEmptyState
import com.vnidrop.app.ui.components.AndroidAvatar
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.DeviceRelationshipModel
import com.vnidrop.app.core.DeviceRelationshipStateModel
import com.vnidrop.app.core.SavedDeviceModel
import com.vnidrop.app.core.TargetedTransferStateModel
import com.vnidrop.app.ui.components.SegmentHeader
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.ui.components.StatusChip
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.platform.FullscreenDialog
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.state.relativeDayText
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.pluralStringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.*
import vnidrop.shared.generated.resources.progress_sending
import vnidrop.shared.generated.resources.format_separated_pair

/** Android Devices page: requests that need a decision, saved and pending devices, then blocked devices. */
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
	onUnblock: (String) -> Unit,
) {
	LazyColumn(Modifier.fillMaxSize().testTag("android-saved-devices"), contentPadding = PaddingValues(bottom = 96.dp)) {
		savedDeviceItems(
			state, onRetry, onRememberEligible, onDeclineEligible, onAcceptIncoming, onDeclineIncoming,
			onAcceptOffer, onDeclineOffer, onOpenDevice, emptyBody = Res.string.saved_devices_empty,
		)
		blockedDeviceItems(state, onUnblock)
	}
}

/**
 * Blocked devices, shown by ID: blocking deletes the relationship, so the core keeps no name.
 * "None" is only claimed after a successful read.
 */
private fun LazyListScope.blockedDeviceItems(state: SavedDevicesState, onUnblock: (String) -> Unit) {
	val blocked = state.blockedPeerIds
	if (blocked.isEmpty() && (state.isLoading || state.loadFailed)) return
	item(key = "blocked") { SegmentHeader(stringResource(Res.string.windows_blocked_devices), Modifier.animateItem()) }
	itemsIndexed(blocked, key = { _, it -> "blocked-$it" }) { index, peer ->
		val busy = peer in state.busyPeerIds
		Row(
			Modifier.animateItem().segmentItem(index, blocked.size).fillMaxWidth()
				.heightIn(min = 72.dp).padding(horizontal = 16.dp, vertical = 8.dp)
				.testTag("blocked-device-$peer"),
			verticalAlignment = Alignment.CenterVertically,
			horizontalArrangement = Arrangement.spacedBy(16.dp),
		) {
			AndroidAvatar(AppIcon.Block, tone = PillTone.Neutral)
			Text(
				peer,
				Modifier.weight(1f),
				style = MaterialTheme.typography.bodyMedium,
				fontFamily = FontFamily.Monospace,
				maxLines = 1,
				overflow = TextOverflow.MiddleEllipsis,
			)
			if (busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
			TextButton(onClick = { onUnblock(peer) }, enabled = !busy) { Text(stringResource(Res.string.windows_unblock)) }
		}
	}
	item(key = "blocked-note") {
		Text(
			stringResource(if (blocked.isEmpty()) Res.string.windows_no_blocked_devices else Res.string.linux_unblock_description),
			// Aligned with the section header, as a note belonging to it.
			Modifier.animateItem().fillMaxWidth().padding(horizontal = 32.dp, vertical = 8.dp),
			style = MaterialTheme.typography.bodySmall,
			color = MaterialTheme.colorScheme.onSurfaceVariant,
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
		item(key = "attention") { SegmentHeader(stringResource(Res.string.saved_devices_attention_title), Modifier.animateItem()) }
		val attention = state.targetedOffers.pending.size + incoming.size + state.eligibilities.size
		itemsIndexed(state.targetedOffers.pending, key = { _, it -> "offer-${it.transferId}" }) { index, offer ->
			val busy = offer.transferId in state.targetedOffers.respondingIds
			DeviceRow(
				icon = AppIcon.Download,
				title = offer.transferName.ifBlank { stringResource(Res.string.saved_devices_unnamed) },
				subtitle = stringResource(Res.string.saved_devices_transfer_direction_incoming, deviceName(state.targetedOffers.senderDisplayNames[offer.senderEndpointId])),
				busy = busy,
				modifier = Modifier.animateItem().segmentItem(index, attention),
				actions = {
					TextButton(onClick = { onDeclineOffer(offer.transferId) }, enabled = !busy) { Text(stringResource(Res.string.offer_decline)) }
					FilledTonalButton(onClick = { onAcceptOffer(offer.transferId) }, enabled = !busy) { Text(stringResource(Res.string.offer_accept)) }
				},
			)
		}
		itemsIndexed(incoming, key = { _, it -> "incoming-${it.remoteEndpointId}" }) { index, relationship ->
			val busy = relationship.remoteEndpointId in state.busyPeerIds
			DeviceRow(
				icon = AppIcon.Device,
				title = deviceName(state.remoteNameOf(relationship)),
				subtitle = stringResource(Res.string.saved_devices_pending_incoming),
				busy = busy,
				modifier = Modifier.animateItem().segmentItem(state.targetedOffers.pending.size + index, attention),
				actions = {
					TextButton(onClick = { onDeclineIncoming(relationship.remoteEndpointId) }, enabled = !busy) { Text(stringResource(Res.string.saved_devices_decline_action)) }
					FilledTonalButton(onClick = { onAcceptIncoming(relationship.remoteEndpointId) }, enabled = !busy) { Text(stringResource(Res.string.saved_devices_accept_pairing_action)) }
				},
			)
		}
		itemsIndexed(state.eligibilities, key = { _, it -> "eligible-${it.peerEndpointId}" }) { index, eligibility ->
			val busy = eligibility.peerEndpointId in state.busyPeerIds
			DeviceRow(
				icon = AppIcon.Device,
				title = deviceName(eligibility.remoteDisplayName),
				subtitle = stringResource(Res.string.saved_devices_eligibility_title),
				busy = busy,
				modifier = Modifier.animateItem().segmentItem(state.targetedOffers.pending.size + incoming.size + index, attention),
				avatar = PillTone.Secondary,
				actions = {
					TextButton(onClick = { onDeclineEligible(eligibility.peerEndpointId) }, enabled = !busy) { Text(stringResource(Res.string.saved_devices_decline_action)) }
					FilledTonalButton(onClick = { onRememberEligible(eligibility.peerEndpointId) }, enabled = !busy) { Text(stringResource(Res.string.saved_devices_remember_action)) }
				},
			)
		}
	}
	if (hasDevices) {
		item(key = "saved") { SegmentHeader(stringResource(Res.string.saved_devices_list_title), Modifier.animateItem()) }
		val listed = state.savedDevices.size + outgoing.size
		itemsIndexed(state.savedDevices, key = { _, it -> "saved-${it.endpointId}" }) { index, device ->
			val busy = device.endpointId in state.busyPeerIds
			DeviceRow(
				icon = deviceIcon(device.remotePlatform, device.remoteFormFactor),
				title = device.displayName(),
				subtitle = deviceTransferSummary(state.targetedTransfers.filter { it.peerEndpointId == device.endpointId })
					?: device.lastAuthenticatedAt?.let {
						stringResource(Res.string.saved_devices_last_seen, relativeDayText(it))
					},
				busy = busy,
				modifier = Modifier.animateItem().segmentItem(index, listed).testTag("saved-device-${device.endpointId}"),
				onClick = { onOpenDevice(device.endpointId) },
			) { if (!busy) PlatformIcon(AppIcon.ChevronRight, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant) }
		}
		itemsIndexed(outgoing, key = { _, it -> "outgoing-${it.remoteEndpointId}" }) { index, relationship ->
			DeviceRow(
				icon = AppIcon.Device,
				title = deviceName(state.remoteNameOf(relationship)),
				subtitle = stringResource(Res.string.saved_devices_pending_outgoing),
				busy = relationship.remoteEndpointId in state.busyPeerIds,
				modifier = Modifier.animateItem().segmentItem(state.savedDevices.size + index, listed),
				avatar = PillTone.Neutral,
			) {
				val peer = relationship.remoteEndpointId
				if (peer in state.retryPeerIds) {
					TextButton(onClick = { onRememberEligible(peer) }, enabled = peer !in state.busyPeerIds) {
						Text(stringResource(Res.string.button_retry))
					}
				} else {
					StatusChip(stringResource(Res.string.status_pending), tone = PillTone.Neutral)
				}
			}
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

/** The read model already put the best known name on each pending request. */
@Suppress("UnusedReceiverParameter")
private fun SavedDevicesState.remoteNameOf(relationship: DeviceRelationshipModel): String? = relationship.remoteDisplayName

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
	onClick: (() -> Unit)? = null,
	// A decision's two buttons go under the text: beside it they squeeze names and
	// status into broken lines on a phone.
	actions: (@Composable RowScope.() -> Unit)? = null,
	trailing: @Composable RowScope.() -> Unit = {},
) {
	Row(
		modifier.fillMaxWidth()
			.then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
			.heightIn(min = 72.dp).padding(horizontal = 16.dp, vertical = 8.dp),
		verticalAlignment = if (actions == null) Alignment.CenterVertically else Alignment.Top,
		horizontalArrangement = Arrangement.spacedBy(16.dp),
	) {
		AndroidAvatar(icon, tone = avatar)
		Column(Modifier.weight(1f)) {
			Text(title, style = MaterialTheme.typography.bodyLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
			subtitle?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant) }
			if (actions != null) {
				Row(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically, content = actions)
			}
		}
		if (busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
		trailing()
	}
}

@Composable
private fun SavedDevicesEmpty(modifier: Modifier = Modifier, body: String? = null) {
	AndroidEmptyState(
		AppIcon.People,
		stringResource(Res.string.saved_devices_empty_title),
		body ?: "${stringResource(Res.string.saved_devices_empty)} ${stringResource(Res.string.saved_devices_empty_approval_note)}",
		modifier.testTag("saved-devices-empty"),
		iconTestTag = "saved-devices-empty-icon",
	)
}

/** Full-screen saved device: identity, name and ID, Block and Forget, direct transfers, and Send at the bottom. */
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
	var pendingAction by remember(device.endpointId) { mutableStateOf<DeviceDestructiveAction?>(null) }
	val title = device.displayName()
	FullscreenDialog(onDismiss) {
		Scaffold(
			containerColor = MaterialTheme.colorScheme.surface,
			topBar = {
				TopAppBar(
					title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
					navigationIcon = { IconButton(onClick = onDismiss) { PlatformIcon(AppIcon.ArrowBack, stringResource(Res.string.button_back)) } },
					actions = { if (busy) CircularProgressIndicator(Modifier.padding(end = 16.dp).size(20.dp), strokeWidth = 2.dp) },
					colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surface),
				)
			},
			bottomBar = {
				Button(
					colors = androidFilledButtonColors(),
					onClick = onSend,
					enabled = !busy,
					modifier = Modifier.fillMaxWidth().navigationBarsPadding().padding(16.dp).height(AndroidBottomButtonHeight),
				) {
					PlatformIcon(AppIcon.ArrowUp, contentDescription = null, modifier = Modifier.size(18.dp))
					Text(stringResource(Res.string.saved_devices_send_action), Modifier.padding(start = 8.dp), style = MaterialTheme.typography.titleMedium)
				}
			},
		) { insets ->
			LazyColumn(
				Modifier.fillMaxSize().padding(insets).consumeWindowInsets(insets).testTag("android-saved-device-details"),
				contentPadding = PaddingValues(bottom = 24.dp),
			) {
				item(key = "identity") {
					val seen = device.lastAuthenticatedAt?.let { stringResource(Res.string.saved_devices_last_seen, relativeDayText(it)) }
					AndroidHero(
						deviceIcon(device.remotePlatform, device.remoteFormFactor),
						title,
						Modifier.semantics { heading() },
						subtitle = listOfNotNull(platformName(device.remotePlatform, device.remoteFormFactor), seen).joinToString(" · ").ifEmpty { null },
						size = 80.dp,
						iconSize = 36.dp,
					)
				}
				item(key = "about") {
					val clipboard = LocalClipboardManager.current
					AndroidSegments(
						listOf(
							{
								AndroidListRow(
									stringResource(Res.string.field_name),
									subtitle = title,
									onClick = onOpenLabel,
									enabled = !busy,
									leading = { AndroidAvatar(AppIcon.Edit) },
								)
							},
							{
								AndroidListRow(
									stringResource(Res.string.device_id_label),
									leading = { AndroidAvatar(AppIcon.Lock) },
									trailing = {
										IconButton(onClick = { clipboard.setText(AnnotatedString(device.endpointId)) }) {
											PlatformIcon(AppIcon.Copy, stringResource(Res.string.button_copy), tint = MaterialTheme.colorScheme.onSurfaceVariant)
										}
									},
									subtitleContent = {
										Text(
											device.endpointId,
											style = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace),
											color = MaterialTheme.colorScheme.onSurfaceVariant,
										)
									},
								)
							},
						),
					)
					Text(
						stringResource(Res.string.saved_devices_approval_note),
						Modifier.padding(start = 32.dp, end = 32.dp, top = 8.dp, bottom = 16.dp),
						style = MaterialTheme.typography.bodySmall,
						color = MaterialTheme.colorScheme.onSurfaceVariant,
					)
				}
				item(key = "danger") {
					val error = MaterialTheme.colorScheme.error
					AndroidSegments(
						listOf(
							{
								AndroidListRow(
									stringResource(Res.string.android_block_device),
									titleColor = error,
									onClick = { pendingAction = DeviceDestructiveAction.Block },
									enabled = !busy,
									leading = { AndroidAvatar(AppIcon.Block, tone = PillTone.Destructive) },
								)
							},
							{
								AndroidListRow(
									stringResource(Res.string.android_forget_device),
									titleColor = error,
									onClick = { pendingAction = DeviceDestructiveAction.Forget },
									enabled = !busy,
									leading = { AndroidAvatar(AppIcon.Delete, tone = PillTone.Destructive) },
								)
							},
						),
					)
				}
				if (transfers.isNotEmpty()) item(key = "transfers-title") {
					SegmentHeader(stringResource(Res.string.saved_devices_transfers_title))
				}
				items(transfers, key = { "targeted-${it.id}" }) { transfer ->
					DirectTransferCard(
						transfer,
						busy = transfer.id in busyTransferIds || transfer.id in pullingTransferIds,
						cancelEnabled = transfer.id !in busyTransferIds,
						onAction = { onTransferAction(transfer.id, it) },
						modifier = Modifier.animateItem().padding(start = 16.dp, end = 16.dp, bottom = 8.dp),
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

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun DirectTransferCard(
	transfer: SavedDeviceTransferItem,
	busy: Boolean,
	cancelEnabled: Boolean,
	onAction: (SavedDeviceTransferAction) -> Unit,
	modifier: Modifier = Modifier,
) {
	val incoming = transfer.direction == SavedDeviceTransferDirection.Incoming
	Surface(modifier, color = MaterialTheme.colorScheme.surfaceContainer, shape = RoundedCornerShape(16.dp)) {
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
					val sending = transfer.sendingBytes
					val amount = if (sending != null) {
						stringResource(Res.string.format_separated_pair, stringResource(Res.string.progress_sending), formatBytes(sending))
					} else if (transfer.progressFraction != null) {
						stringResource(Res.string.saved_devices_transfer_progress, formatBytes(transfer.verifiedBytes), formatBytes(transfer.totalSize))
					} else {
						"${pluralStringResource(Res.plurals.transfer_file_count, count, count)} · ${formatBytes(transfer.totalSize)}"
					}
					Text("$peer · $amount", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
				}
				if (busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
				StatusChip(stringResource(transfer.state.labelResource()), tone = transfer.state.tone())
			}
			transfer.progressFraction?.let { fraction ->
				val animated by animateFloatAsState(fraction, MaterialTheme.motionScheme.defaultSpatialSpec(), label = "direct-progress")
				LinearProgressIndicator(progress = { animated }, modifier = Modifier.fillMaxWidth())
			}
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

/** Product names stay as they are in every language, so they are not in the string catalog. */
private fun platformName(platform: DevicePlatform, formFactor: DeviceFormFactor): String? = when (platform) {
	DevicePlatform.ANDROID -> "Android"
	DevicePlatform.IOS -> if (formFactor == DeviceFormFactor.TABLET) "iPad" else "iPhone"
	DevicePlatform.MACOS -> "Mac"
	DevicePlatform.WINDOWS -> "Windows"
	DevicePlatform.LINUX -> "Linux"
	DevicePlatform.UNKNOWN -> null
}
