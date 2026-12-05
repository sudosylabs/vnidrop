package com.vnidrop.app.feature.send

import androidx.compose.foundation.Canvas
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.ui.components.StatusChip
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.theme.VniDropThemeTokens
import org.jetbrains.compose.resources.pluralStringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_back
import vnidrop.shared.generated.resources.button_download_invitation
import vnidrop.shared.generated.resources.button_native_share
import vnidrop.shared.generated.resources.invite_open_details
import vnidrop.shared.generated.resources.invite_pass_label
import vnidrop.shared.generated.resources.invite_privacy_hint
import vnidrop.shared.generated.resources.invite_title
import vnidrop.shared.generated.resources.send_new_transfer_title
import vnidrop.shared.generated.resources.transfer_event_preparing
import vnidrop.shared.generated.resources.transfer_event_ready
import vnidrop.shared.generated.resources.transfer_file_count
import vnidrop.shared.generated.resources.transfer_qr_accessibility
import vnidrop.shared.generated.resources.transfer_qr_unavailable
import vnidrop.shared.generated.resources.transfer_scan_qr

/** Full-screen invitation pass: QR, transfer summary, and the two ways to hand it over. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AndroidInvitePage(
	transfer: Transfer,
	actions: TransferShareActions,
	qrBitmap: ImageBitmap?,
	onQrRendered: (String, ImageBitmap) -> Unit,
	onResult: (InvitationAction, Result<Unit>) -> Unit,
	onBack: () -> Unit,
	onOpenDetails: () -> Unit,
) {
	val ticket = transfer.ticket
	val name = transfer.transferName ?: stringResource(Res.string.send_new_transfer_title)
	Scaffold(
		containerColor = MaterialTheme.colorScheme.surface,
		topBar = {
			TopAppBar(
				title = { Text(stringResource(Res.string.invite_title)) },
				navigationIcon = { IconButton(onClick = onBack) { PlatformIcon(AppIcon.ArrowBack, stringResource(Res.string.button_back)) } },
				colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surface),
			)
		},
	) { insets ->
		Column(
			Modifier.fillMaxSize().padding(insets).consumeWindowInsets(insets).verticalScroll(rememberScrollState())
				.padding(start = 16.dp, end = 16.dp, bottom = 24.dp).testTag("android-invite-page"),
			horizontalAlignment = Alignment.CenterHorizontally,
			verticalArrangement = Arrangement.spacedBy(16.dp),
		) {
			Column(Modifier.widthIn(max = 340.dp).fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainer, RoundedCornerShape(24.dp))) {
				Column(
					Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 16.dp),
					horizontalAlignment = Alignment.CenterHorizontally,
					verticalArrangement = Arrangement.spacedBy(12.dp),
				) {
					Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
						PlatformIcon(AppIcon.Send, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(20.dp))
						Text(stringResource(Res.string.invite_pass_label), Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
						if (ticket != null) StatusChip(stringResource(Res.string.transfer_event_ready), tone = PillTone.Success, icon = AppIcon.Check)
					}
					if (ticket == null) {
						QrFrame { CircularProgressIndicator() }
						Text(stringResource(Res.string.transfer_event_preparing), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
					} else when (val qr = rememberTransferQr(ticket, qrBitmap, onQrRendered)) {
						is TransferQrRenderState.Ready -> {
							val description = stringResource(Res.string.transfer_qr_accessibility)
							QrFrame(Modifier.semantics { contentDescription = description }) {
								Image(qr.bitmap, contentDescription = null, modifier = Modifier.fillMaxSize(), filterQuality = FilterQuality.None)
							}
							Text(stringResource(Res.string.transfer_scan_qr), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
						}
						TransferQrRenderState.Loading -> QrFrame { CircularProgressIndicator() }
						TransferQrRenderState.Unavailable -> Text(
							stringResource(Res.string.transfer_qr_unavailable),
							style = MaterialTheme.typography.bodyMedium,
							color = MaterialTheme.colorScheme.onSurfaceVariant,
							textAlign = TextAlign.Center,
						)
					}
				}
				TicketPerforation()
				Column(Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, top = 16.dp, bottom = 20.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
					Text(name, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.MiddleEllipsis)
					val count = transfer.fileCount.coerceAtMost(Int.MAX_VALUE.toULong()).toInt()
					Text(
						"${pluralStringResource(Res.plurals.transfer_file_count, count, count)} · ${formatBytes(transfer.totalSize)}",
						style = MaterialTheme.typography.bodyMedium,
						color = MaterialTheme.colorScheme.onSurfaceVariant,
					)
					Row(Modifier.padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
						val anyone = transfer.accessPolicy == ShareAccessPolicy.AnyoneWithTransfer
						PlatformIcon(if (anyone) AppIcon.Globe else AppIcon.Shield, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(16.dp))
						Text(accessPolicyLabel(transfer.accessPolicy), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.primary)
					}
				}
			}
			Row(Modifier.widthIn(max = 340.dp).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
				Button(
					onClick = { ticket?.let { actions.shareInvitation(it, transfer.transferName.orEmpty()) { result -> onResult(InvitationAction.Share, result) } } },
					enabled = ticket != null && actions.canUseNativeShare,
					modifier = Modifier.weight(1f).heightIn(min = 48.dp),
					contentPadding = PaddingValues(horizontal = 16.dp, vertical = 10.dp),
				) {
					PlatformIcon(AppIcon.Share, contentDescription = null, modifier = Modifier.size(ButtonDefaults.IconSize))
					Text(stringResource(Res.string.button_native_share), Modifier.padding(start = ButtonDefaults.IconSpacing), textAlign = TextAlign.Center)
				}
				OutlinedButton(
					onClick = { ticket?.let { actions.exportInvitation(it, transfer.transferName.orEmpty()) { result -> onResult(InvitationAction.Export, result) } } },
					enabled = ticket != null,
					modifier = Modifier.weight(1f).heightIn(min = 48.dp),
					contentPadding = PaddingValues(horizontal = 16.dp, vertical = 10.dp),
				) { Text(stringResource(Res.string.button_download_invitation), textAlign = TextAlign.Center) }
			}
			Text(
				stringResource(Res.string.invite_privacy_hint),
				Modifier.widthIn(max = 320.dp),
				style = MaterialTheme.typography.bodyMedium,
				color = MaterialTheme.colorScheme.onSurfaceVariant,
				textAlign = TextAlign.Center,
			)
			TextButton(onClick = onOpenDetails) { Text(stringResource(Res.string.invite_open_details)) }
		}
	}
}

@Composable
private fun QrFrame(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
	Box(
		modifier.size(232.dp).background(VniDropThemeTokens.qrBacking, RoundedCornerShape(16.dp)).padding(12.dp),
		contentAlignment = Alignment.Center,
	) { content() }
}

/** Dashed tear line with notches cut in the page colour, so the card reads as a pass. */
@Composable
private fun TicketPerforation() {
	val dash = MaterialTheme.colorScheme.outlineVariant
	val page = MaterialTheme.colorScheme.surface
	Canvas(Modifier.fillMaxWidth().height(20.dp)) {
		val y = size.height / 2
		val notch = 10.dp.toPx()
		drawLine(
			dash,
			Offset(notch + 8.dp.toPx(), y),
			Offset(size.width - notch - 8.dp.toPx(), y),
			strokeWidth = 2.dp.toPx(),
			pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx())),
		)
		drawCircle(page, notch, Offset(0f, y))
		drawCircle(page, notch, Offset(size.width, y))
	}
}
