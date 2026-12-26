package com.vnidrop.app.ui.components

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.material3.DropdownMenuGroup
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenuPopup
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.SelectableDropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon

/** [selected] is null for a command, and set for one option of a choice. */
internal data class AndroidMenuItem(
	val label: String,
	val icon: AppIcon,
	val selected: Boolean? = null,
	val destructive: Boolean = false,
	val testTag: String? = null,
	val onClick: () -> Unit,
)

/** Expressive Material menu. Each group is its own surface; choosing an item closes the menu first. */
@Composable
internal fun AndroidMenu(expanded: Boolean, onDismiss: () -> Unit, groups: List<List<AndroidMenuItem>>) {
	val shown = groups.filter { it.isNotEmpty() }
	DropdownMenuPopup(expanded, onDismissRequest = onDismiss) {
		shown.forEachIndexed { groupIndex, items ->
			if (groupIndex > 0) Spacer(Modifier.height(MenuDefaults.GroupSpacing))
			DropdownMenuGroup(
				shapes = MenuDefaults.groupShape(groupIndex, shown.size),
				// The default is darker than the rows it opens over in dark theme, where its shadow cannot show the edge.
				containerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
			) {
				items.forEachIndexed { index, item -> MenuRow(item, index, items.size, onDismiss) }
			}
		}
	}
}

@Composable
private fun MenuRow(item: AndroidMenuItem, index: Int, count: Int, onDismiss: () -> Unit) {
	val shapes = MenuDefaults.itemShape(index, count)
	val modifier = if (item.testTag != null) Modifier.testTag(item.testTag) else Modifier
	val onClick = {
		onDismiss()
		item.onClick()
	}
	if (item.selected != null) {
		SelectableDropdownMenuItem(
			selected = item.selected,
			onClick = onClick,
			text = { Text(item.label) },
			shapes = shapes,
			modifier = modifier,
			leadingIcon = { MenuIcon(item.icon) },
			selectedLeadingIcon = { MenuIcon(AppIcon.Check) },
			// The default marks a choice with tertiary, which is amber here and reads as a warning.
			colors = MenuDefaults.selectableItemColors(
				containerColor = Color.Transparent,
				selectedContainerColor = MaterialTheme.colorScheme.secondaryContainer,
				selectedTextColor = MaterialTheme.colorScheme.onSecondaryContainer,
				selectedLeadingIconColor = MaterialTheme.colorScheme.onSecondaryContainer,
			),
		)
		return
	}
	val error = MaterialTheme.colorScheme.error
	DropdownMenuItem(
		onClick = onClick,
		text = { Text(item.label) },
		shape = shapes.shape,
		modifier = modifier,
		leadingIcon = { MenuIcon(item.icon) },
		colors = if (item.destructive) MenuDefaults.itemColors(textColor = error, leadingIconColor = error) else MenuDefaults.itemColors(),
	)
}

@Composable
private fun MenuIcon(icon: AppIcon) = PlatformIcon(icon, contentDescription = null, modifier = Modifier.size(MenuDefaults.LeadingIconSize))
