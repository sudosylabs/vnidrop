package com.vnidrop.app.feature.transfers

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.v2.runComposeUiTest
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.getString
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.android_files
import vnidrop.shared.generated.resources.android_photos_videos
import vnidrop.shared.generated.resources.send_folder_label

@OptIn(ExperimentalTestApi::class)
class SendMenuSheetTest {
	@Test
	fun sendMenuOffersPhotosFilesAndFolder() = runComposeUiTest {
		val chosen = mutableListOf<String>()
		setContent {
			CompositionLocalProvider(LocalUiPlatform provides UiPlatform.Android) {
				VniDropTheme(isDarkTheme = false) {
					SendMenuSheet(
						windowClass = WindowClass.Phone,
						onChooseMedia = { chosen += "media" },
						onChooseFiles = { chosen += "files" },
						onChooseFolder = { chosen += "folder" },
						onDismiss = {},
					)
				}
			}
		}
		onNodeWithText(Res.string.android_photos_videos.value).performClick()
		onNodeWithText(Res.string.android_files.value).performClick()
		onNodeWithText(Res.string.send_folder_label.value).performClick()
		runOnIdle { assertEquals(listOf("media", "files", "folder"), chosen) }
	}
}

private val StringResource.value: String get() = runBlocking { getString(this@value) }
