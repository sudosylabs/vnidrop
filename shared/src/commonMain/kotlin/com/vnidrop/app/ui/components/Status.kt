package com.vnidrop.app.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.theme.LocalVniDropColors

enum class PillTone { Neutral, Secondary, Success, Warning, Destructive, Brand }

@Composable
fun StatusPill(label: String, modifier: Modifier = Modifier, tone: PillTone = PillTone.Neutral) {
	val colors = LocalVniDropColors.current
	val color = when (tone) {
		PillTone.Neutral, PillTone.Secondary -> colors.foregroundLighter
		PillTone.Success, PillTone.Brand -> colors.brandLink
		PillTone.Warning -> colors.warningDefault
		PillTone.Destructive -> colors.destructiveDefault
	}
	val shape = RoundedCornerShape(7.dp)
	Row(
		modifier = modifier.clip(shape).background(color.copy(alpha = 0.12f))
			.border(1.dp, color.copy(alpha = 0.32f), shape).padding(horizontal = 8.dp, vertical = 4.dp),
		verticalAlignment = Alignment.CenterVertically,
	) {
		Box(Modifier.size(7.dp).clip(CircleShape).background(color))
		Text(label, modifier = Modifier.padding(start = 6.dp), color = color, style = MaterialTheme.typography.labelMedium, maxLines = 1)
	}
}

/** Container and content colours for a status tone on Android's tonal surfaces. */
@Composable
internal fun PillTone.tonalColors(): Pair<Color, Color> {
	val scheme = MaterialTheme.colorScheme
	val colors = LocalVniDropColors.current
	return when (this) {
		PillTone.Neutral -> scheme.surfaceContainerHighest to scheme.onSurfaceVariant
		PillTone.Secondary -> scheme.secondaryContainer to scheme.onSecondaryContainer
		PillTone.Brand -> scheme.primaryContainer to scheme.onPrimaryContainer
		PillTone.Success -> colors.success200 to colors.successDefault
		PillTone.Warning -> colors.warning200 to colors.warning600
		PillTone.Destructive -> scheme.errorContainer to scheme.onErrorContainer
	}
}

/** Android tonal status chip: 24dp tall, 8dp corners, optional leading icon. */
@Composable
internal fun StatusChip(label: String, modifier: Modifier = Modifier, tone: PillTone = PillTone.Neutral, icon: AppIcon? = null) {
	val (container, content) = tone.tonalColors()
	Row(
		modifier = modifier.background(container, RoundedCornerShape(8.dp)).heightIn(min = 24.dp).padding(horizontal = 8.dp),
		verticalAlignment = Alignment.CenterVertically,
	) {
		if (icon != null) PlatformIcon(icon, contentDescription = null, tint = content, modifier = Modifier.padding(end = 4.dp).size(14.dp))
		Text(label, color = content, style = MaterialTheme.typography.labelMedium)
	}
}
