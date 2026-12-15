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
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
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
import vnidrop.shared.generated.resources.button_retry
import vnidrop.shared.generated.resources.startup_failed_title
import vnidrop.shared.generated.resources.startup_socket_hint

internal const val StartupErrorTestTag = "startup-error"

@Composable
internal fun StartupErrorPage(
	error: UiText,
	onRetry: () -> Unit,
	onReportBug: () -> Unit,
	modifier: Modifier = Modifier,
) {
	val scheme = MaterialTheme.colorScheme
	Box(
		modifier.fillMaxSize().background(scheme.surface).testTag(StartupErrorTestTag),
		contentAlignment = Alignment.Center,
	) {
		Column(
			Modifier.padding(horizontal = 40.dp),
			horizontalAlignment = Alignment.CenterHorizontally,
			verticalArrangement = Arrangement.spacedBy(20.dp),
		) {
			PlatformIcon(AppIcon.CloudOff, contentDescription = null, tint = scheme.error, modifier = Modifier.size(44.dp))
			Text(stringResource(Res.string.startup_failed_title), color = scheme.onSurface, style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
			Text(
				error.text() + " " + stringResource(Res.string.startup_socket_hint),
				color = scheme.onSurfaceVariant,
				style = MaterialTheme.typography.bodyMedium,
				textAlign = TextAlign.Center,
			)
			Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
				FilledTonalButton(onClick = onReportBug) { Text(stringResource(Res.string.about_bug_report)) }
				Button(colors = androidFilledButtonColors(), onClick = onRetry) { Text(stringResource(Res.string.button_retry)) }
			}
		}
	}
}
