package com.vnidrop.app.ui.theme

import androidx.compose.material3.ColorScheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color

// Approved Android redesign palette. Dark uses tonal surfaces rather than black so
// elevation stays readable; violet text lightens to keep 4.5:1 contrast.
internal fun androidColorScheme(dark: Boolean): ColorScheme = if (dark) {
	darkColorScheme(
		primary = Color(0xFFDCB8FF), onPrimary = Color(0xFF45007A),
		primaryContainer = Color(0xFF5A1D9A), onPrimaryContainer = Color(0xFFF0DBFF),
		secondary = Color(0xFFD0C1DA), onSecondary = Color(0xFF362C3E),
		secondaryContainer = Color(0xFF3A2F44), onSecondaryContainer = Color(0xFFEEDCF8),
		tertiary = Color(0xFFF2B7C5), onTertiary = Color(0xFF4A2530),
		tertiaryContainer = Color(0xFF643B46), onTertiaryContainer = Color(0xFFFFD9E2),
		background = Color(0xFF141118), onBackground = Color(0xFFE8E0EA),
		surface = Color(0xFF141118), onSurface = Color(0xFFE8E0EA),
		surfaceVariant = Color(0xFF4B4550), onSurfaceVariant = Color(0xFFCDC4D2),
		surfaceDim = Color(0xFF141118), surfaceBright = Color(0xFF3B373F),
		surfaceContainerLowest = Color(0xFF0F0C13), surfaceContainerLow = Color(0xFF1D1A21),
		surfaceContainer = Color(0xFF231F27), surfaceContainerHigh = Color(0xFF2D2932),
		surfaceContainerHighest = Color(0xFF38333D),
		outline = Color(0xFF968E9B), outlineVariant = Color(0xFF4B4550),
		error = Color(0xFFFFB4AB), onError = Color(0xFF690005),
		errorContainer = Color(0xFF8C1D18), onErrorContainer = Color(0xFFFFDAD6),
		surfaceTint = Color(0xFFDCB8FF), inverseSurface = Color(0xFFE8E0EA),
		inverseOnSurface = Color(0xFF322F37), inversePrimary = Color(0xFF7434C4),
	)
} else {
	lightColorScheme(
		primary = Color(0xFF7434C4), onPrimary = Color.White,
		primaryContainer = Color(0xFFEFDBFF), onPrimaryContainer = Color(0xFF2C0051),
		secondary = Color(0xFF65586F), onSecondary = Color.White,
		secondaryContainer = Color(0xFFE9DEF1), onSecondaryContainer = Color(0xFF24182E),
		tertiary = Color(0xFF7F525E), onTertiary = Color.White,
		tertiaryContainer = Color(0xFFFFD9E2), onTertiaryContainer = Color(0xFF32101B),
		background = Color(0xFFFEF7FF), onBackground = Color(0xFF1D1A22),
		surface = Color(0xFFFEF7FF), onSurface = Color(0xFF1D1A22),
		surfaceVariant = Color(0xFFE8E0EB), onSurfaceVariant = Color(0xFF4A4551),
		surfaceDim = Color(0xFFDED8E1), surfaceBright = Color(0xFFFEF7FF),
		surfaceContainerLowest = Color.White, surfaceContainerLow = Color(0xFFF8F1FB),
		surfaceContainer = Color(0xFFF2EBF6), surfaceContainerHigh = Color(0xFFEBE4EF),
		surfaceContainerHighest = Color(0xFFE6DFEA),
		outline = Color(0xFF7B7582), outlineVariant = Color(0xFFCBC4D0),
		error = Color(0xFFB3261E), onError = Color.White,
		errorContainer = Color(0xFFFFDAD6), onErrorContainer = Color(0xFF8C1D18),
		surfaceTint = Color(0xFF7434C4), inverseSurface = Color(0xFF322F37),
		inverseOnSurface = Color(0xFFF5EFF7), inversePrimary = Color(0xFFDCB8FF),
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
