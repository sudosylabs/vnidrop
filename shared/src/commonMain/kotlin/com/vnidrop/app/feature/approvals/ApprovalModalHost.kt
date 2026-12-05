package com.vnidrop.app.feature.approvals

import vnidrop.shared.generated.resources.device_id_label
import androidx.compose.ui.platform.testTag
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.height
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.SheetValue
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.material3.Button
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.ui.components.emphasizedValueText
import com.vnidrop.app.ui.platform.LocalUiPlatform
import vnidrop.shared.generated.resources.approval_sheet_warning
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

/** Receive request as a modal bottom sheet; nothing is served until the user decides. */
@OptIn(ExperimentalMaterial3Api::class)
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
	val scope = stringResource(Res.string.approval_sheet_warning)
	val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true, confirmValueChange = { it != SheetValue.Hidden })
	ModalBottomSheet(
		onDismissRequest = {},
		sheetState = sheetState,
		properties = ModalBottomSheetProperties(shouldDismissOnBackPress = false),
	) {
		Column(Modifier.fillMaxWidth().padding(start = 24.dp, end = 24.dp, bottom = 24.dp).testTag("approval-sheet")) {
			Text(
				stringResource(Res.string.approval_connection_request),
				style = MaterialTheme.typography.labelLarge,
				color = scheme.primary,
			)
			Text(
				stringResource(Res.string.approval_request_body, receiver, request.transferName),
				modifier = Modifier.padding(top = 8.dp),
				style = MaterialTheme.typography.headlineSmall,
			)
			HorizontalDivider(Modifier.padding(top = 20.dp), color = scheme.outlineVariant)
			Row(Modifier.padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
				Text(stringResource(Res.string.device_id_label), style = MaterialTheme.typography.bodyMedium, color = scheme.onSurfaceVariant)
				// Display names are peer-provided; the endpoint id is the trusted identity, so show all of it.
				Text(
					groupedEndpointId(request.remoteEndpointId),
					modifier = Modifier.weight(1f),
					fontFamily = FontFamily.Monospace,
					style = MaterialTheme.typography.bodyMedium,
					textAlign = TextAlign.End,
				)
			}
			HorizontalDivider(color = scheme.outlineVariant)
			Text(
				if (state.pending.size > 1) scope + " " + stringResource(Res.string.approval_pending_count, state.pending.size) else scope,
				modifier = Modifier.padding(top = 12.dp),
				color = scheme.onSurfaceVariant,
				style = MaterialTheme.typography.bodyMedium,
			)
			if (showNotificationPrompt) {
				Box(Modifier.padding(top = 12.dp)) { NotificationEnableCallout(onEnable = onEnableNotifications) }
			}
			Row(Modifier.fillMaxWidth().padding(top = 24.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
				OutlinedButton(
					onClick = { onRefuse(request.id) },
					enabled = !busy,
					modifier = Modifier.weight(1f).height(56.dp),
				) { Text(stringResource(Res.string.button_refuse), style = MaterialTheme.typography.titleMedium) }
				Button(
					onClick = { onAccept(request.id) },
					enabled = !busy,
					modifier = Modifier.weight(1f).height(56.dp),
				) { Text(stringResource(Res.string.button_approve), style = MaterialTheme.typography.titleMedium) }
			}
		}
	}
}

private fun groupedEndpointId(endpointId: String): String = endpointId.chunked(4).joinToString(" ")
