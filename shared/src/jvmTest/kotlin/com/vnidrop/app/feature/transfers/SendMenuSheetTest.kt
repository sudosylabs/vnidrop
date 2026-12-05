package com.vnidrop.app.feature.transfers

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.v2.runComposeUiTest
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.core.SavedDeviceModel
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.getString
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_choose_files
import vnidrop.shared.generated.resources.button_choose_folder
import vnidrop.shared.generated.resources.saved_devices_unnamed
import vnidrop.shared.generated.resources.send_menu_saved_device

@OptIn(ExperimentalTestApi::class)
class SendMenuSheetTest {
	@Test
	fun sendMenuOffersFilesFolderAndSavedDevicesOnlyWhenThereAreSome() = runComposeUiTest {
		val devices = mutableStateOf(emptyList<SavedDeviceModel>())
		val chosen = mutableListOf<String>()
		setContent {
			CompositionLocalProvider(LocalUiPlatform provides UiPlatform.Android) {
				VniDropTheme(isDarkTheme = false) {
					SendMenuSheet(
						windowClass = WindowClass.Phone,
						savedDevices = devices.value,
						onChooseFiles = { chosen += "files" },
						onChooseFolder = { chosen += "folder" },
						onSendToDevice = { chosen += it.endpointId },
						onDismiss = {},
					)
				}
			}
		}
		onAllNodesWithText(Res.string.send_menu_saved_device.value).assertCountEquals(0)
		onNodeWithText(Res.string.button_choose_files.value).performClick()
		onNodeWithText(Res.string.button_choose_folder.value).performClick()

		runOnIdle {
			devices.value = listOf(
				SavedDeviceModel("laptop", localLabel = "Office laptop", remoteDisplayName = "ThinkPad", createdAt = 1, lastAuthenticatedAt = null),
				SavedDeviceModel("tablet", localLabel = " ", remoteDisplayName = null, createdAt = 1, lastAuthenticatedAt = null),
			)
		}
		onNodeWithText(Res.string.send_menu_saved_device.value).assertExists()
		onNodeWithText("Office laptop").performClick()
		onNodeWithText(Res.string.saved_devices_unnamed.value).performClick()
		runOnIdle { assertEquals(listOf("files", "folder", "laptop", "tablet"), chosen) }
	}
}

private val StringResource.value: String get() = runBlocking { getString(this@value) }
