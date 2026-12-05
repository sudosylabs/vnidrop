package com.vnidrop.app.ui.theme

import androidx.compose.material3.ColorScheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color

// Accent roles come from material-color-utilities SchemeFidelity and surfaces from
// SchemeNeutral (seed #A855F7), so pages stay neutral while the primary keeps its
// saturation. The light page sits on surfaceContainer with white segments, as in
// Android 16 system apps; dark pages sit on surface with surfaceContainer segments.
internal fun androidColorScheme(dark: Boolean): ColorScheme = if (dark) {
	darkColorScheme(
		primary = Color(0xFFDDB7FF), onPrimary = Color(0xFF490080),
		primaryContainer = Color(0xFFB76DFF), onPrimaryContainer = Color(0xFF260046),
		inversePrimary = Color(0xFF842BD2),
		secondary = Color(0xFFDDB7FF), onSecondary = Color(0xFF421D65),
		secondaryContainer = Color(0xFF5A357E), onSecondaryContainer = Color(0xFFEBD6FF),
		tertiary = Color(0xFFFABC4E), onTertiary = Color(0xFF432C00),
		tertiaryContainer = Color(0xFFBD871A), onTertiaryContainer = Color(0xFF221400),
		surfaceTint = Color(0xFFDDB7FF),
		background = Color(0xFF141314), onBackground = Color(0xFFE6E1E3),
		surface = Color(0xFF141314), onSurface = Color(0xFFE6E1E3),
		surfaceVariant = Color(0xFF484648), onSurfaceVariant = Color(0xFFCAC5C7),
		inverseSurface = Color(0xFFE6E1E3), inverseOnSurface = Color(0xFF323031),
		error = Color(0xFFFFB4AB), onError = Color(0xFF690005),
		errorContainer = Color(0xFF93000A), onErrorContainer = Color(0xFFFFDAD6),
		outline = Color(0xFF939091), outlineVariant = Color(0xFF484648),
		scrim = Color(0xFF000000),
		surfaceBright = Color(0xFF3B393A), surfaceDim = Color(0xFF141314),
		surfaceContainerLowest = Color(0xFF0F0E0F), surfaceContainerLow = Color(0xFF1D1B1D),
		surfaceContainer = Color(0xFF211F21), surfaceContainerHigh = Color(0xFF2B292B),
		surfaceContainerHighest = Color(0xFF363436),
	)
} else {
	lightColorScheme(
		primary = Color(0xFF8127CF), onPrimary = Color(0xFFFFFFFF),
		primaryContainer = Color(0xFF9C48EA), onPrimaryContainer = Color(0xFFFFFBFF),
		inversePrimary = Color(0xFFDDB7FF),
		secondary = Color(0xFF734D97), onSecondary = Color(0xFFFFFFFF),
		secondaryContainer = Color(0xFFEEDCFB), onSecondaryContainer = Color(0xFF4F2A72),
		tertiary = Color(0xFF7B5500), onTertiary = Color(0xFFFFFFFF),
		tertiaryContainer = Color(0xFF9B6B00), onTertiaryContainer = Color(0xFFFFFBFF),
		surfaceTint = Color(0xFF842BD2),
		background = Color(0xFFF2ECEE), onBackground = Color(0xFF1D1B1D),
		surface = Color(0xFFFDF8FA), onSurface = Color(0xFF1D1B1D),
		surfaceVariant = Color(0xFFE6E1E3), onSurfaceVariant = Color(0xFF484648),
		inverseSurface = Color(0xFF323031), inverseOnSurface = Color(0xFFF5EFF1),
		error = Color(0xFFBA1A1A), onError = Color(0xFFFFFFFF),
		errorContainer = Color(0xFFFFDAD6), onErrorContainer = Color(0xFF93000A),
		outline = Color(0xFF797678), outlineVariant = Color(0xFFCAC5C7),
		scrim = Color(0xFF000000),
		surfaceBright = Color(0xFFFDF8FA), surfaceDim = Color(0xFFDED9DA),
		surfaceContainerLowest = Color(0xFFFFFFFF), surfaceContainerLow = Color(0xFFF8F2F4),
		surfaceContainer = Color(0xFFF2ECEE), surfaceContainerHigh = Color(0xFFECE7E9),
		surfaceContainerHighest = Color(0xFFE6E1E3),
	)
}

internal fun VniDropColors.withMaterialColors(scheme: ColorScheme): VniDropColors = copy(
	backgroundDefault = scheme.background,
	backgroundDashCanvas = scheme.surface,
	backgroundDashSidebar = scheme.surfaceContainer,
	backgroundSurface75 = scheme.surface,
	backgroundSurface100 = scheme.surfaceContainerLowest,
	backgroundSurface200 = scheme.surfaceContainerLow,
	backgroundSurface300 = scheme.surfaceContainer,
	backgroundSurface400 = scheme.surfaceContainerHigh,
	backgroundMuted = scheme.surfaceContainerLow,
	backgroundControl = scheme.surfaceContainerHighest,
	backgroundSelection = scheme.secondaryContainer,
	backgroundButton = scheme.secondaryContainer,
	backgroundOverlayHover = scheme.surfaceContainerHigh,
	backgroundDialog = scheme.surfaceContainerHigh,
	borderDefault = scheme.outlineVariant,
	borderStrong = scheme.outline,
	borderStronger = scheme.outline,
	borderMuted = scheme.outlineVariant,
	borderControl = scheme.outline,
	foregroundDefault = scheme.onSurface,
	foregroundLight = scheme.onSurfaceVariant,
	foregroundLighter = scheme.onSurfaceVariant,
	foregroundMuted = scheme.onSurface.copy(alpha = 0.38f),
	foregroundContrast = scheme.onPrimary,
	brandDefault = scheme.primary,
	brand200 = scheme.primaryContainer,
	brand600 = scheme.onPrimaryContainer,
	brandLink = scheme.primary,
	brandButton = scheme.primary,
	destructiveDefault = scheme.error,
	destructive200 = scheme.errorContainer,
	destructive600 = scheme.onErrorContainer,
)

// Status colours keep their meaning under wallpaper colours, so they are fixed per theme.
internal fun VniDropColors.withAndroidStatusColors(dark: Boolean): VniDropColors = if (dark) {
	copy(
		successDefault = Color(0xFF8BD89A), success200 = Color(0xFF0E4F21),
		warning600 = Color(0xFFF2C14A), warning200 = Color(0xFF5B4300),
	)
} else {
	copy(
		successDefault = Color(0xFF146C2E), success200 = Color(0xFFC6EFCB),
		warning600 = Color(0xFF6F5100), warning200 = Color(0xFFFFE08B),
	)
}
