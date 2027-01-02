package com.vnidrop.app.feature.transfers

import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.v2.runComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test
import kotlin.test.assertTrue

@OptIn(ExperimentalTestApi::class)
class AndroidHomeHeroTest {
	@Test
	fun sendAndReceiveStackAtLargeFontScales() = runComposeUiTest {
		val fontScale = androidx.compose.runtime.mutableFloatStateOf(1f)
		setContent {
			CompositionLocalProvider(LocalDensity provides Density(1f, fontScale.floatValue)) {
				VniDropTheme(isDarkTheme = false) {
					LazyColumn(Modifier.width(360.dp)) { androidHomeHero(onSend = {}, onReceive = {}) }
				}
			}
		}
		fun sideBySide(): Boolean {
			val send = onNodeWithTag("home-send").getUnclippedBoundsInRoot()
			val receive = onNodeWithTag("home-receive").getUnclippedBoundsInRoot()
			return receive.left >= send.right && receive.top == send.top
		}
		assertTrue(sideBySide(), "side by side at the default size")

		fontScale.floatValue = 2f
		waitForIdle()
		val send = onNodeWithTag("home-send").getUnclippedBoundsInRoot()
		val receive = onNodeWithTag("home-receive").getUnclippedBoundsInRoot()
		assertTrue(receive.top >= send.bottom, "Receive goes below Send at 2x: $send $receive")
		assertTrue(receive.width == send.width && send.width.value >= 320f, "both use the full width")
	}
}
