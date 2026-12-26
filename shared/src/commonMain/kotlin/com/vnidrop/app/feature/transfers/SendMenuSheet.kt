package com.vnidrop.app.feature.transfers

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.vnidrop.app.ui.components.AdaptiveDrawer
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.WindowClass
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.android_files
import vnidrop.shared.generated.resources.android_photos_videos
import vnidrop.shared.generated.resources.nav_send
import vnidrop.shared.generated.resources.send_folder_label

/** What to send: photos and videos, files, or a folder. */
@Composable
internal fun SendMenuSheet(
	windowClass: WindowClass,
	onChooseMedia: () -> Unit,
	onChooseFiles: () -> Unit,
	onChooseFolder: () -> Unit,
	onDismiss: () -> Unit,
) {
	AdaptiveDrawer(windowClass = windowClass, onDismissRequest = onDismiss, dialogMaxWidth = 440.dp) {
		Column(Modifier.fillMaxWidth().padding(bottom = 8.dp).testTag("send-menu")) {
			Text(
				stringResource(Res.string.nav_send),
				modifier = Modifier.padding(start = 24.dp, end = 24.dp, top = 8.dp, bottom = 8.dp).semantics { heading() },
				style = MaterialTheme.typography.titleSmall,
				color = MaterialTheme.colorScheme.onSurfaceVariant,
			)
			SendMenuRow(AppIcon.Image, stringResource(Res.string.android_photos_videos), onChooseMedia)
			SendMenuRow(AppIcon.File, stringResource(Res.string.android_files), onChooseFiles)
			SendMenuRow(AppIcon.Folder, stringResource(Res.string.send_folder_label), onChooseFolder)
		}
	}
}

@Composable
private fun SendMenuRow(icon: AppIcon, title: String, onClick: () -> Unit) {
	Row(
		Modifier.fillMaxWidth().clickable(onClick = onClick).heightIn(min = 56.dp).padding(horizontal = 24.dp, vertical = 12.dp),
		verticalAlignment = Alignment.CenterVertically,
		horizontalArrangement = Arrangement.spacedBy(20.dp),
	) {
		PlatformIcon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(24.dp))
		Text(title, style = MaterialTheme.typography.bodyLarge)
	}
}
