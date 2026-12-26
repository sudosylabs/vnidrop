package com.vnidrop.app.feature.app

import com.vnidrop.app.ui.components.androidFilledButtonColors
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.TextButton
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.vnidrop.app.feature.receive.text
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.about_bug_report
import vnidrop.shared.generated.resources.app_identity_reset_action
import vnidrop.shared.generated.resources.app_identity_reset_confirmation
import vnidrop.shared.generated.resources.app_identity_reset_message
import vnidrop.shared.generated.resources.app_identity_reset_title
import vnidrop.shared.generated.resources.app_secure_storage_unavailable_message
import vnidrop.shared.generated.resources.app_secure_storage_unavailable_title
import vnidrop.shared.generated.resources.button_cancel
import vnidrop.shared.generated.resources.button_retry
import vnidrop.shared.generated.resources.startup_failed_title
import vnidrop.shared.generated.resources.startup_network_settings
import vnidrop.shared.generated.resources.startup_socket_hint
import vnidrop.shared.generated.resources.startup_strict_relay_body

internal const val StartupErrorTestTag = "startup-error"

/**
 * Why VniDrop stopped at launch, and the one way forward that can work: Retry for most
 * failures, a confirmed identity reset when the stored identity is gone, and no retry at all
 * when secure storage cannot be reached, since retrying only repeats the failure.
 */
@Composable
internal fun StartupErrorPage(
	error: UiText,
	onRetry: () -> Unit,
	onReportBug: () -> Unit,
	modifier: Modifier = Modifier,
	recovery: StartupRecovery? = null,
	isResettingIdentity: Boolean = false,
	onResetIdentity: () -> Unit = {},
	onNetworkSettings: () -> Unit = {},
) {
	val scheme = MaterialTheme.colorScheme
	var confirmsReset by remember { mutableStateOf(false) }
	val (icon, title, body) = when (recovery) {
		StartupRecovery.IdentityUnrecoverable -> Triple(
			AppIcon.Lock,
			stringResource(Res.string.app_identity_reset_title),
			stringResource(Res.string.app_identity_reset_message),
		)
		StartupRecovery.SecureStorageUnavailable -> Triple(
			AppIcon.Lock,
			stringResource(Res.string.app_secure_storage_unavailable_title),
			stringResource(Res.string.app_secure_storage_unavailable_message),
		)
		// Strict mode can explain the failure but does not prove it: keep the real error first.
		StartupRecovery.StrictRelayUnreachable -> Triple(
			AppIcon.CloudOff,
			stringResource(Res.string.startup_failed_title),
			error.text() + " " + stringResource(Res.string.startup_strict_relay_body),
		)
		null -> Triple(
			AppIcon.CloudOff,
			stringResource(Res.string.startup_failed_title),
			error.text() + " " + stringResource(Res.string.startup_socket_hint),
		)
	}
	Box(
		modifier.fillMaxSize().background(scheme.surface).testTag(StartupErrorTestTag),
		contentAlignment = Alignment.Center,
	) {
		Column(
			Modifier.padding(horizontal = 40.dp),
			horizontalAlignment = Alignment.CenterHorizontally,
			verticalArrangement = Arrangement.spacedBy(20.dp),
		) {
			PlatformIcon(icon, contentDescription = null, tint = scheme.error, modifier = Modifier.size(44.dp))
			Text(title, color = scheme.onSurface, style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
			Text(body, color = scheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.Center)
			Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
				if (recovery == StartupRecovery.StrictRelayUnreachable) {
					FilledTonalButton(onClick = onNetworkSettings) { Text(stringResource(Res.string.startup_network_settings)) }
				} else {
					FilledTonalButton(onClick = onReportBug) { Text(stringResource(Res.string.about_bug_report)) }
				}
				when (recovery) {
					StartupRecovery.IdentityUnrecoverable -> Button(
						colors = androidFilledButtonColors(),
						enabled = !isResettingIdentity,
						onClick = { confirmsReset = true },
					) { Text(stringResource(Res.string.app_identity_reset_action)) }
					// Secure storage is usually back after an unlock or a moment, so Retry comes first.
					StartupRecovery.SecureStorageUnavailable, StartupRecovery.StrictRelayUnreachable, null -> Button(colors = androidFilledButtonColors(), onClick = onRetry) { Text(stringResource(Res.string.button_retry)) }
				}
			}
			if (isResettingIdentity) CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 2.dp)
		}
	}
	if (confirmsReset) {
		AlertDialog(
			onDismissRequest = { confirmsReset = false },
			title = { Text(stringResource(Res.string.app_identity_reset_action)) },
			text = { Text(stringResource(Res.string.app_identity_reset_confirmation)) },
			confirmButton = {
				TextButton(onClick = { confirmsReset = false; onResetIdentity() }) {
					Text(stringResource(Res.string.app_identity_reset_action), color = scheme.error)
				}
			},
			dismissButton = { TextButton(onClick = { confirmsReset = false }) { Text(stringResource(Res.string.button_cancel)) } },
		)
	}
}
