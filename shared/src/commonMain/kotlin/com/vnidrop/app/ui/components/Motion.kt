package com.vnidrop.app.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback

/**
 * A finished or success mark that pops into place once when it first shows.
 * With animations off in the system settings the spring finishes at once.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun Modifier.finishPop(): Modifier {
	val scale = remember { Animatable(0.6f) }
	val spec = MaterialTheme.motionScheme.fastSpatialSpec<Float>()
	LaunchedEffect(Unit) { scale.animateTo(1f, spec) }
	return graphicsLayer {
		scaleX = scale.value
		scaleY = scale.value
	}
}

/** One haptic as this shows: a confirmation for a success, a rejection for a failure. */
@Composable
internal fun FinishHaptic(success: Boolean) {
	val haptics = LocalHapticFeedback.current
	LaunchedEffect(Unit) {
		haptics.performHapticFeedback(if (success) HapticFeedbackType.Confirm else HapticFeedbackType.Reject)
	}
}

/** A confirmation haptic each time [count] goes up, such as another receiver finishing. */
@Composable
internal fun HapticOnIncrease(count: Int) {
	val haptics = LocalHapticFeedback.current
	var last by remember { mutableIntStateOf(count) }
	LaunchedEffect(count) {
		if (count > last) haptics.performHapticFeedback(HapticFeedbackType.Confirm)
		last = count
	}
}
