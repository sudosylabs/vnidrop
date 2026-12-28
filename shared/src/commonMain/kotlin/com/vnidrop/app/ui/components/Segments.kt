package com.vnidrop.app.ui.components

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

internal val SegmentEndRadius = 16.dp
private val SegmentJoinRadius = 4.dp

/** Space between two segments of one list. */
internal val SegmentGap = 2.dp

/** Space that separates a section from whatever is above it. */
internal val SegmentHeaderTopSpacing = 20.dp

/** Android 16 segmented list: rounded ends, tight joins between neighbours. */
internal fun segmentShape(index: Int, count: Int): RoundedCornerShape {
	val top = if (index == 0) SegmentEndRadius else SegmentJoinRadius
	val bottom = if (index == count - 1) SegmentEndRadius else SegmentJoinRadius
	return RoundedCornerShape(topStart = top, topEnd = top, bottomStart = bottom, bottomEnd = bottom)
}

private val ColorSchemeIsDark: Boolean
	@Composable @ReadOnlyComposable get() = MaterialTheme.colorScheme.surface.luminance() < 0.5f

/** Segments are tinted surfaceContainer on the page's surface, light or dark. */
internal val segmentContainerColor: Color
	@Composable @ReadOnlyComposable get() = MaterialTheme.colorScheme.surfaceContainer

internal val navigationContainerColor: Color
	@Composable @ReadOnlyComposable get() = if (ColorSchemeIsDark) {
		MaterialTheme.colorScheme.surfaceContainerLow
	} else {
		MaterialTheme.colorScheme.background
	}

internal val progressTrackColor: Color
	@Composable @ReadOnlyComposable get() = if (ColorSchemeIsDark) Color(0xFF4A4458) else Color(0xFFE8DEF8)

@Composable
internal fun SegmentHeader(text: String, modifier: Modifier = Modifier) {
	Text(
		text,
		modifier = modifier.fillMaxWidth().padding(start = 32.dp, end = 32.dp, top = SegmentHeaderTopSpacing, bottom = 8.dp).semantics { heading() },
		style = MaterialTheme.typography.labelLarge,
		color = MaterialTheme.colorScheme.primary,
	)
}

/** Supporting line placed under a segmented list. */
@Composable
internal fun SegmentFootnote(text: String, modifier: Modifier = Modifier) {
	Text(
		text,
		modifier = modifier.fillMaxWidth().padding(start = 32.dp, end = 32.dp, top = 8.dp),
		style = MaterialTheme.typography.bodyMedium,
		color = MaterialTheme.colorScheme.onSurfaceVariant,
	)
}
