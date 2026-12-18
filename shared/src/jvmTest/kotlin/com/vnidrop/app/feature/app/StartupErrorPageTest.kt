package com.vnidrop.app.feature.app

import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.v2.runComposeUiTest
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking
import org.jetbrains.compose.resources.getString
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_retry
import vnidrop.shared.generated.resources.startup_strict_relay_body

@OptIn(ExperimentalTestApi::class)
class StartupErrorPageTest {
	@Test
	fun unreachableSecureStorageOffersRetry() = runComposeUiTest {
		var retries = 0
		setContent {
			VniDropTheme(isDarkTheme = false) {
				StartupErrorPage(
					error = UiText.Dynamic("credential store is unavailable"),
					onRetry = { retries += 1 },
					onReportBug = {},
					recovery = StartupRecovery.SecureStorageUnavailable,
				)
			}
		}

		onNodeWithText(runBlocking { getString(Res.string.button_retry) }).performClick()
		assertEquals(1, retries)
	}

	@Test
	fun strictRelayModeKeepsTheRealErrorAndOffersNetworkSettings() = runComposeUiTest {
		val note = runBlocking { getString(Res.string.startup_strict_relay_body) }
		setContent {
			VniDropTheme(isDarkTheme = false) {
				StartupErrorPage(
					error = UiText.Dynamic("Address already in use."),
					onRetry = {},
					onReportBug = {},
					recovery = StartupRecovery.StrictRelayUnreachable,
				)
			}
		}

		onNodeWithText("Address already in use. $note").assertIsDisplayed()
	}
}
