package com.vnidrop.app.ui.theme

import androidx.compose.material3.ColorScheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance

// The redesign canvas's Material 3 roles (seed #8B2FE0): lavender-tinted pages
// with tinted segments on them, and lavender tonal buttons. In dark, primary is the
// canvas's light accent for text; filled buttons use inversePrimary (see brandButton).
internal fun androidColorScheme(dark: Boolean): ColorScheme = if (dark) {
	darkColorScheme(
		primary = Color(0xFFC396EE), onPrimary = Color(0xFF3F1466),
		primaryContainer = Color(0xFF4A3570), onPrimaryContainer = Color(0xFFB88BF9),
		inversePrimary = Color(0xFF8B2FE0),
		secondary = Color(0xFFCCC0E6), onSecondary = Color(0xFF342B4B),
		secondaryContainer = Color(0xFF4A3570), onSecondaryContainer = Color(0xFFB88BF9),
		tertiary = Color(0xFFFABC4E), onTertiary = Color(0xFF432C00),
		tertiaryContainer = Color(0xFFBD871A), onTertiaryContainer = Color(0xFF221400),
		surfaceTint = Color(0xFFC396EE),
		background = Color(0xFF141218), onBackground = Color(0xFFE6E0E9),
		surface = Color(0xFF141218), onSurface = Color(0xFFE6E0E9),
		surfaceVariant = Color(0xFF49454F), onSurfaceVariant = Color(0xFFCAC4D0),
		inverseSurface = Color(0xFFE6E0E9), inverseOnSurface = Color(0xFF322F35),
		error = Color(0xFFF2B8B5), onError = Color(0xFF601410),
		errorContainer = Color(0xFF601410), onErrorContainer = Color(0xFFF9DEDC),
		outline = Color(0xFF938F99), outlineVariant = Color(0xFF49454F),
		scrim = Color(0xFF000000),
		surfaceBright = Color(0xFF3B383E), surfaceDim = Color(0xFF141218),
		surfaceContainerLowest = Color(0xFF0F0D13), surfaceContainerLow = Color(0xFF1D1B20),
		surfaceContainer = Color(0xFF211F26), surfaceContainerHigh = Color(0xFF2B2930),
		surfaceContainerHighest = Color(0xFF36343B),
	)
} else {
	lightColorScheme(
		primary = Color(0xFF8B2FE0), onPrimary = Color(0xFFFFFFFF),
		primaryContainer = Color(0xFFEADDFF), onPrimaryContainer = Color(0xFF25005A),
		inversePrimary = Color(0xFFD7B6FB),
		secondary = Color(0xFF65558F), onSecondary = Color(0xFFFFFFFF),
		secondaryContainer = Color(0xFFEADDFF), onSecondaryContainer = Color(0xFF25005A),
		tertiary = Color(0xFF7B5500), onTertiary = Color(0xFFFFFFFF),
		tertiaryContainer = Color(0xFF9B6B00), onTertiaryContainer = Color(0xFFFFFBFF),
		surfaceTint = Color(0xFF8B2FE0),
		background = Color(0xFFFEF7FF), onBackground = Color(0xFF1D1B20),
		surface = Color(0xFFFEF7FF), onSurface = Color(0xFF1D1B20),
		surfaceVariant = Color(0xFFE7E0EC), onSurfaceVariant = Color(0xFF49454F),
		inverseSurface = Color(0xFF322F35), inverseOnSurface = Color(0xFFF5EFF7),
		error = Color(0xFFB3261E), onError = Color(0xFFFFFFFF),
		errorContainer = Color(0xFFF9DEDC), onErrorContainer = Color(0xFF410E0B),
		outline = Color(0xFF79747E), outlineVariant = Color(0xFFCAC4D0),
		scrim = Color(0xFF000000),
		surfaceBright = Color(0xFFFEF7FF), surfaceDim = Color(0xFFDED8E1),
		surfaceContainerLowest = Color(0xFFFFFFFF), surfaceContainerLow = Color(0xFFF7F2FA),
		surfaceContainer = Color(0xFFF3EDF7), surfaceContainerHigh = Color(0xFFECE6F0),
		surfaceContainerHighest = Color(0xFFE6E0E9),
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
	// Dark schemes, wallpaper ones included, put white text on inversePrimary.
	brandButton = if (scheme.surface.luminance() < 0.5f) scheme.inversePrimary else scheme.primary,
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
