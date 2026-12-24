package com.vnidrop.app.ui

import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.runComposeUiTest
import androidx.compose.ui.unit.dp
import com.vnidrop.app.ui.components.AndroidMenu
import com.vnidrop.app.ui.components.AndroidMenuItem
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test
import kotlin.test.assertEquals

@OptIn(ExperimentalTestApi::class)
class AndroidMenuTest {
	@Test
	fun announcesTheCurrentChoiceAndClosesBeforeRunningACommand() = runComposeUiTest {
		val open = mutableStateOf(true)
		val openWhenRun = mutableListOf<Boolean>()
		setContent {
			VniDropTheme(isDarkTheme = false) {
				AndroidMenu(
					open.value,
					onDismiss = { open.value = false },
					groups = listOf(
						listOf(
							AndroidMenuItem("Ask me first", AppIcon.ShieldCheck, selected = true) {},
							AndroidMenuItem("Anyone", AppIcon.People, selected = false) {},
						),
						emptyList(),
						listOf(AndroidMenuItem("Delete", AppIcon.Delete, destructive = true) { openWhenRun += open.value }),
					),
				)
			}
		}

		val radio = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.RadioButton)
		onNodeWithText("Ask me first").assertIsSelected().assert(radio)
		onNodeWithText("Anyone").assertIsNotSelected().assert(radio)
		onNodeWithText("Delete").assertHeightIsAtLeast(44.dp).performClick()
		runOnIdle { assertEquals(listOf(false), openWhenRun) }
		onAllNodesWithText("Delete").assertCountEquals(0)
	}
}
