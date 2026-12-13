package com.vnidrop.app.feature.transfers

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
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
	Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, bottom = 16.dp)) {
		Text(
			stringResource(Res.string.android_home_body),
			modifier = Modifier.padding(horizontal = 4.dp),
			style = MaterialTheme.typography.bodyLarge,
			color = MaterialTheme.colorScheme.onSurfaceVariant,
		)
		Row(Modifier.fillMaxWidth().padding(top = 20.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
			Button(onClick = onSend, modifier = Modifier.weight(1f).height(HeroButtonHeight).testTag("home-send")) {
				PlatformIcon(AppIcon.Upload, contentDescription = null, modifier = Modifier.size(24.dp))
				Text(stringResource(Res.string.nav_send), Modifier.padding(start = 10.dp), style = MaterialTheme.typography.titleMedium)
			}
			FilledTonalButton(onClick = onReceive, modifier = Modifier.weight(1f).height(HeroButtonHeight).testTag("home-receive")) {
				PlatformIcon(AppIcon.Download, contentDescription = null, modifier = Modifier.size(24.dp))
				Text(stringResource(Res.string.nav_receive), Modifier.padding(start = 10.dp), style = MaterialTheme.typography.titleMedium)
			}
		}
	}
}

private val HeroButtonHeight = 72.dp
