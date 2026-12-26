package com.vnidrop.app.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ButtonColors
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.theme.LocalVniDropColors
import com.vnidrop.app.ui.theme.VniDropThemeTokens
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_back

/** The tinted circle that leads a list row: brand for most rows, error for Block and Forget. */
@Composable
internal fun AndroidAvatar(icon: AppIcon, modifier: Modifier = Modifier, size: Dp = 40.dp, iconSize: Dp = 20.dp, tone: PillTone = PillTone.Brand) {
	val (container, content) = tone.tonalColors()
	Box(modifier.size(size).background(container, CircleShape), contentAlignment = Alignment.Center) {
		PlatformIcon(icon, contentDescription = null, tint = content, modifier = Modifier.size(iconSize))
	}
}

/** A list row: optional leading avatar, a title with a grey line, and trailing content. */
@Composable
internal fun AndroidListRow(
	title: String,
	modifier: Modifier = Modifier,
	subtitle: String? = null,
	titleColor: androidx.compose.ui.graphics.Color = MaterialTheme.colorScheme.onSurface,
	onClick: (() -> Unit)? = null,
	enabled: Boolean = true,
	leading: (@Composable () -> Unit)? = null,
	trailing: (@Composable RowScope.() -> Unit)? = null,
	subtitleContent: (@Composable () -> Unit)? = null,
) {
	Row(
		modifier.fillMaxWidth()
			.then(if (onClick != null) Modifier.clickable(enabled = enabled, onClick = onClick) else Modifier)
			.heightIn(min = 72.dp)
			.padding(horizontal = 16.dp, vertical = 8.dp),
		verticalAlignment = Alignment.CenterVertically,
		horizontalArrangement = Arrangement.spacedBy(16.dp),
	) {
		leading?.invoke()
		Column(Modifier.weight(1f)) {
			Text(title, style = MaterialTheme.typography.bodyLarge, color = titleColor, maxLines = 2, overflow = TextOverflow.MiddleEllipsis)
			subtitle?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant) }
			subtitleContent?.invoke()
		}
		trailing?.invoke(this)
	}
}

/** Rows grouped as one segmented list, 16dp in from the page edges. */
@Composable
internal fun AndroidSegments(rows: List<@Composable () -> Unit>, modifier: Modifier = Modifier) {
	Column(modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(SegmentGap)) {
		rows.forEachIndexed { index, row ->
			Surface(Modifier.fillMaxWidth(), shape = segmentShape(index, rows.size), color = segmentContainerColor) { row() }
		}
	}
}

/** The large centred icon and heading of Receive, Received and a device page. */
@Composable
internal fun AndroidHero(
	icon: AppIcon,
	title: String,
	modifier: Modifier = Modifier,
	subtitle: String? = null,
	tone: PillTone = PillTone.Brand,
	size: Dp = 112.dp,
	iconSize: Dp = 56.dp,
	iconModifier: Modifier = Modifier,
) {
	Column(modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
		AndroidAvatar(icon, iconModifier.padding(bottom = 0.dp), size = size, iconSize = iconSize, tone = tone)
		Text(title, Modifier.padding(top = 24.dp), style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
		subtitle?.let {
			Text(it, Modifier.padding(top = 4.dp), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
		}
	}
}

/**
 * A task screen: a small app bar with back, the content scrolling under it, and
 * the screen's actions at the bottom, above the gesture bar.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AndroidTaskPage(
	title: String,
	onBack: () -> Unit,
	modifier: Modifier = Modifier,
	navigationIcon: AppIcon = AppIcon.ArrowBack,
	actions: @Composable RowScope.() -> Unit = {},
	bottom: (@Composable RowScope.() -> Unit)? = null,
	scrollable: Boolean = true,
	content: @Composable ColumnScope.() -> Unit,
) {
	Column(modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface)) {
		TopAppBar(
			title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
			navigationIcon = {
				IconButton(onClick = onBack) { PlatformIcon(navigationIcon, stringResource(Res.string.button_back)) }
			},
			actions = actions,
			colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surface),
			modifier = Modifier.statusBarsPadding(),
			windowInsets = androidx.compose.foundation.layout.WindowInsets(0),
		)
		Column(
			Modifier.weight(1f).fillMaxWidth().then(if (scrollable) Modifier.verticalScroll(rememberScrollState()) else Modifier),
			content = content,
		)
		if (bottom != null) {
			Row(
				Modifier.fillMaxWidth().navigationBarsPadding().padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 16.dp),
				horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
				verticalAlignment = Alignment.CenterVertically,
				content = bottom,
			)
		}
	}
}

/** A bottom action's height and shape, per the canvas: 56dp pills. */
internal val AndroidBottomButtonHeight = 56.dp

/** One row of a segmented list inside a lazy list: inset, tinted and shaped by its place. */
@Composable
internal fun Modifier.segmentItem(index: Int, count: Int): Modifier = this
	.padding(start = 16.dp, end = 16.dp, bottom = if (index < count - 1) SegmentGap else 0.dp)
	.clip(segmentShape(index, count))
	.background(segmentContainerColor)

/** The canvas's empty state: a tinted circle, a short title and one line of help. */
@Composable
internal fun AndroidEmptyState(icon: AppIcon, title: String, body: String, modifier: Modifier = Modifier, iconTestTag: String? = null) {
	Column(modifier.fillMaxWidth().padding(start = 32.dp, end = 32.dp, top = 28.dp, bottom = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
		Box(Modifier.size(64.dp).then(if (iconTestTag != null) Modifier.testTag(iconTestTag) else Modifier).background(MaterialTheme.colorScheme.surfaceContainer, CircleShape), contentAlignment = Alignment.Center) {
			PlatformIcon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.secondary, modifier = Modifier.size(28.dp))
		}
		Text(title, Modifier.padding(top = 14.dp), style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
		Text(body, Modifier.padding(top = 4.dp), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
	}
}

/**
 * Filled buttons keep the saturated brand purple in dark mode, as the canvas does,
 * while accent text uses the lighter primary so it stays readable on dark pages.
 */
@Composable
internal fun androidFilledButtonColors(): ButtonColors = ButtonDefaults.buttonColors(
	containerColor = LocalVniDropColors.current.brandButton,
	contentColor = VniDropThemeTokens.filledButtonContent,
)
