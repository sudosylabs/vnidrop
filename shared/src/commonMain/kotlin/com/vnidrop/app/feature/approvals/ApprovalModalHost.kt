package com.vnidrop.app.feature.approvals

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.TextButton
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.ui.components.emphasizedValueText
import com.vnidrop.app.ui.platform.LocalUiPlatform
import vnidrop.shared.generated.resources.approval_scope_note
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.vnidrop.app.ui.components.PrimaryButton
import com.vnidrop.app.ui.components.NotificationEnableCallout
import com.vnidrop.app.ui.components.SecondaryButton
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.theme.LocalVniDropColors
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.approval_connection_request
import vnidrop.shared.generated.resources.approval_endpoint_id
import vnidrop.shared.generated.resources.approval_nearby_device
import vnidrop.shared.generated.resources.approval_pending_count
import vnidrop.shared.generated.resources.approval_request_body
import vnidrop.shared.generated.resources.button_approve
import vnidrop.shared.generated.resources.button_refuse

@Composable
fun ApprovalModalHost(
	state: ApprovalState,
	onAccept: (String) -> Unit,
	onRefuse: (String) -> Unit,
	showNotificationPrompt: Boolean = false,
	onEnableNotifications: () -> Unit = {},
) {
	val request = state.current ?: return
	val busy = request.id in state.respondingIds
	val receiver = request.receiverName
		?: request.receiverDeviceName
		?: stringResource(Res.string.approval_nearby_device)
	if (LocalUiPlatform.current == UiPlatform.Android) {
		AndroidApprovalDialog(state, request, receiver, busy, onAccept, onRefuse, showNotificationPrompt, onEnableNotifications)
		return
	}
	val colors = LocalVniDropColors.current
	Dialog(
		onDismissRequest = {},
		properties = DialogProperties(
			dismissOnBackPress = false,
			dismissOnClickOutside = false,
			usePlatformDefaultWidth = false,
		),
	) {
		Surface(
			modifier = Modifier.padding(24.dp).widthIn(max = 440.dp).fillMaxWidth(),
			shape = RoundedCornerShape(24.dp),
			color = colors.backgroundDialog,
			shadowElevation = 16.dp,
		) {
			Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
				Surface(shape = RoundedCornerShape(14.dp), color = colors.backgroundSelection) {
					PlatformIcon(
						AppIcon.ShieldCheck,
						contentDescription = null,
						tint = colors.brandLink,
						modifier = Modifier.padding(11.dp).size(24.dp),
					)
				}
				Text(
					stringResource(Res.string.approval_connection_request),
					style = MaterialTheme.typography.headlineSmall,
					fontWeight = FontWeight.Bold,
				)
				Text(
					stringResource(Res.string.approval_request_body, receiver, request.transferName),
					style = MaterialTheme.typography.bodyLarge,
					color = colors.foregroundLight,
				)
				// Trusted identity is the endpoint id; display names are peer-provided.
				Text(
					stringResource(Res.string.approval_endpoint_id, request.remoteEndpointId),
					style = MaterialTheme.typography.bodySmall,
					color = colors.foregroundLighter,
				)
				if (state.pending.size > 1) {
					Text(
						stringResource(Res.string.approval_pending_count, state.pending.size),
						style = MaterialTheme.typography.bodySmall,
						color = colors.foregroundLighter,
					)
				}
				if (showNotificationPrompt) {
					NotificationEnableCallout(onEnable = onEnableNotifications)
				}
				BoxWithConstraints(Modifier.fillMaxWidth()) {
					if (maxWidth < 330.dp) {
						Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
							PrimaryButton(stringResource(Res.string.button_approve), { onAccept(request.id) }, Modifier.fillMaxWidth(), !busy)
							SecondaryButton(stringResource(Res.string.button_refuse), { onRefuse(request.id) }, Modifier.fillMaxWidth(), !busy)
						}
					} else {
						Row(verticalAlignment = Alignment.CenterVertically) {
							if (busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
							Spacer(Modifier.weight(1f))
							SecondaryButton(stringResource(Res.string.button_refuse), { onRefuse(request.id) }, enabled = !busy)
							Spacer(Modifier.width(10.dp))
							PrimaryButton(stringResource(Res.string.button_approve), { onAccept(request.id) }, enabled = !busy)
						}
					}
				}
			}
		}
	}
}

@Composable
private fun AndroidApprovalDialog(
	state: ApprovalState,
	request: PendingApproval,
	receiver: String,
	busy: Boolean,
	onAccept: (String) -> Unit,
	onRefuse: (String) -> Unit,
	showNotificationPrompt: Boolean,
	onEnableNotifications: () -> Unit,
) {
	val scheme = MaterialTheme.colorScheme
	val scope = stringResource(Res.string.approval_scope_note)
	AlertDialog(
		// Nothing is served until the user decides, so the dialog can't be dismissed.
		onDismissRequest = {},
		properties = DialogProperties(dismissOnBackPress = false, dismissOnClickOutside = false),
		icon = { PlatformIcon(AppIcon.ShieldCheck, contentDescription = null) },
		title = { Text(stringResource(Res.string.approval_connection_request), textAlign = TextAlign.Center) },
		text = {
			Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
				Text(emphasizedValueText(stringResource(Res.string.approval_request_body, receiver, request.transferName), receiver))
				// Trusted identity is the endpoint id; display names are peer-provided, so show all of it.
				Surface(shape = RoundedCornerShape(12.dp), color = scheme.surfaceContainerHighest) {
					Text(
						stringResource(Res.string.approval_endpoint_id, groupedEndpointId(request.remoteEndpointId)),
						modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
						fontFamily = FontFamily.Monospace,
						style = MaterialTheme.typography.bodySmall,
					)
				}
				Text(
					if (state.pending.size > 1) scope + " " + stringResource(Res.string.approval_pending_count, state.pending.size) else scope,
					color = scheme.onSurfaceVariant,
					style = MaterialTheme.typography.bodySmall,
				)
				if (showNotificationPrompt) NotificationEnableCallout(onEnable = onEnableNotifications)
			}
		},
		dismissButton = { TextButton(onClick = { onRefuse(request.id) }, enabled = !busy) { Text(stringResource(Res.string.button_refuse)) } },
		confirmButton = { Button(onClick = { onAccept(request.id) }, enabled = !busy) { Text(stringResource(Res.string.button_approve)) } },
	)
}

private fun groupedEndpointId(endpointId: String): String = endpointId.chunked(4).joinToString(" ")
