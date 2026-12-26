package com.vnidrop.app.feature.transfers

import com.vnidrop.app.ui.components.androidFilledButtonColors
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.vnidrop.app.ui.components.AndroidBottomButtonHeight
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.android_home_body
import vnidrop.shared.generated.resources.nav_receive
import vnidrop.shared.generated.resources.nav_send

/** The Android home's first item: one line, then Send and Receive side by side. */
internal fun LazyListScope.androidHomeHero(onSend: () -> Unit, onReceive: () -> Unit) {
	item(key = "hero") { AndroidHomeHero(onSend, onReceive) }
}

@Composable
private fun AndroidHomeHero(onSend: () -> Unit, onReceive: () -> Unit) {
	Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
		Text(
			stringResource(Res.string.android_home_body),
			style = MaterialTheme.typography.bodyLarge,
			color = MaterialTheme.colorScheme.onSurfaceVariant,
		)
		// Side by side the labels clip at large font scales, so the buttons stack there.
		val stacked = LocalDensity.current.fontScale >= StackedFontScale
		val buttons: @Composable (Modifier) -> Unit = { size ->
			Button(colors = androidFilledButtonColors(), onClick = onSend, modifier = size.heightIn(min = AndroidBottomButtonHeight).testTag("home-send")) {
				PlatformIcon(AppIcon.ArrowUp, contentDescription = null, modifier = Modifier.size(18.dp))
				Text(stringResource(Res.string.nav_send), Modifier.padding(start = 8.dp), style = MaterialTheme.typography.titleMedium)
			}
			FilledTonalButton(onClick = onReceive, modifier = size.heightIn(min = AndroidBottomButtonHeight).testTag("home-receive")) {
				PlatformIcon(AppIcon.ArrowDown, contentDescription = null, modifier = Modifier.size(18.dp))
				Text(stringResource(Res.string.nav_receive), Modifier.padding(start = 8.dp), style = MaterialTheme.typography.titleMedium)
			}
		}
		if (stacked) {
			Column(Modifier.fillMaxWidth().padding(top = 24.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
				buttons(Modifier.fillMaxWidth())
			}
		} else {
			Row(Modifier.fillMaxWidth().padding(top = 24.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
				buttons(Modifier.weight(1f))
			}
		}
	}
}

/** Android's Large and larger font sizes start at 1.5. */
internal const val StackedFontScale = 1.5f
