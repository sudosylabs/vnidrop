package com.vnidrop.app.feature.transfers

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.SavedDeviceModel
import com.vnidrop.app.ui.components.AdaptiveDrawer
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.WindowClass
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_choose_files
import vnidrop.shared.generated.resources.button_choose_folder
import vnidrop.shared.generated.resources.nav_send
import vnidrop.shared.generated.resources.saved_devices_unnamed
import vnidrop.shared.generated.resources.send_menu_files_description
import vnidrop.shared.generated.resources.send_menu_folder_description
import vnidrop.shared.generated.resources.send_menu_saved_device

/** What to send: files, a folder, or a targeted transfer to a saved device. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SendMenuSheet(
	windowClass: WindowClass,
	savedDevices: List<SavedDeviceModel>,
	onChooseFiles: () -> Unit,
	onChooseFolder: () -> Unit,
	onSendToDevice: (SavedDeviceModel) -> Unit,
	onDismiss: () -> Unit,
) {
	AdaptiveDrawer(windowClass = windowClass, onDismissRequest = onDismiss, dialogMaxWidth = 440.dp) {
		Column(Modifier.fillMaxWidth().testTag("send-menu")) {
			Text(
				stringResource(Res.string.nav_send),
				modifier = Modifier.padding(start = 24.dp, end = 24.dp, bottom = 8.dp).semantics { heading() },
				style = MaterialTheme.typography.titleLarge,
			)
			SendMenuRow(AppIcon.File, stringResource(Res.string.button_choose_files), stringResource(Res.string.send_menu_files_description), onChooseFiles)
			SendMenuRow(AppIcon.Folder, stringResource(Res.string.button_choose_folder), stringResource(Res.string.send_menu_folder_description), onChooseFolder)
			if (savedDevices.isNotEmpty()) {
				Text(
					stringResource(Res.string.send_menu_saved_device),
					modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 4.dp).semantics { heading() },
					style = MaterialTheme.typography.titleSmall,
					color = MaterialTheme.colorScheme.primary,
				)
				FlowRow(
					Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
					horizontalArrangement = Arrangement.spacedBy(8.dp),
					verticalArrangement = Arrangement.spacedBy(8.dp),
				) {
					val unnamed = stringResource(Res.string.saved_devices_unnamed)
					savedDevices.forEach { device ->
						val name = device.localLabel?.takeIf(String::isNotBlank)
							?: device.remoteDisplayName?.takeIf(String::isNotBlank)
							?: unnamed
						FilledTonalButton(onClick = { onSendToDevice(device) }) {
							PlatformIcon(AppIcon.Device, contentDescription = null, modifier = Modifier.size(ButtonDefaults.IconSize))
							Text(name, Modifier.padding(start = ButtonDefaults.IconSpacing), maxLines = 1, overflow = TextOverflow.Ellipsis)
						}
					}
				}
			}
		}
	}
}

@Composable
private fun SendMenuRow(icon: AppIcon, title: String, description: String, onClick: () -> Unit) {
	Row(
		Modifier.fillMaxWidth().clickable(onClick = onClick).heightIn(min = 72.dp).padding(horizontal = 16.dp, vertical = 12.dp),
		verticalAlignment = Alignment.CenterVertically,
		horizontalArrangement = Arrangement.spacedBy(16.dp),
	) {
		Box(Modifier.size(40.dp).background(MaterialTheme.colorScheme.primaryContainer, CircleShape), contentAlignment = Alignment.Center) {
			PlatformIcon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.onPrimaryContainer, modifier = Modifier.size(20.dp))
		}
		Column(Modifier.weight(1f)) {
			Text(title, style = MaterialTheme.typography.titleMedium)
			Text(description, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
		}
	}
}
