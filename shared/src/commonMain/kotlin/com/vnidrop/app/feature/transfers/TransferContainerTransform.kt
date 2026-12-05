package com.vnidrop.app.feature.transfers

import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier

@OptIn(ExperimentalSharedTransitionApi::class)
internal class TransferTransitionScopes(
	val shared: SharedTransitionScope,
	val visibility: AnimatedVisibilityScope,
)

/** Set by the transfers host while the list and a transfer page share one transition. */
internal val LocalTransferTransition = staticCompositionLocalOf<TransferTransitionScopes?> { null }

/**
 * Container transform between a transfer row and its page: both ends share bounds under one key,
 * moved by the Expressive defaultSpatial spring (damping 0.8, stiffness 380).
 */
@OptIn(ExperimentalSharedTransitionApi::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun Modifier.transferContainer(transferId: ULong): Modifier {
	val scopes = LocalTransferTransition.current ?: return this
	val effects = MaterialTheme.motionScheme.defaultEffectsSpec<Float>()
	return with(scopes.shared) {
		this@transferContainer.sharedBounds(
			sharedContentState = rememberSharedContentState("transfer-$transferId"),
			animatedVisibilityScope = scopes.visibility,
			enter = fadeIn(effects),
			exit = fadeOut(effects),
			boundsTransform = { _, _ -> spring(dampingRatio = 0.8f, stiffness = 380f) },
		)
	}
}
