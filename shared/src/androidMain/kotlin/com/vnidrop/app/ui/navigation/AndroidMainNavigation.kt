package com.vnidrop.app.ui.navigation

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandHorizontally
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkHorizontally
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.IconButton
import androidx.compose.material3.LargeFlexibleTopAppBar
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_back

@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal actual fun AndroidMainNavigation(
	selected: AppDestination,
	title: String,
	showTopBar: Boolean,
	showNavigation: Boolean,
	swipeEnabled: Boolean,
	onBack: (() -> Unit)?,
	onSelected: (AppDestination) -> Unit,
	topBarActions: @Composable RowScope.() -> Unit,
	railHeader: @Composable ColumnScope.() -> Unit,
	snackbarHost: @Composable () -> Unit,
	content: @Composable (AppDestination) -> Unit,
) {
	BackHandler(enabled = onBack != null) { onBack?.invoke() }
	val page = MaterialTheme.colorScheme.background
	val scrollBehavior = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
	// Each destination opens with its large title showing, as system apps do.
	LaunchedEffect(selected, onBack == null) {
		scrollBehavior.state.heightOffset = 0f
		scrollBehavior.state.contentOffset = 0f
	}
	val spatial = MaterialTheme.motionScheme.defaultSpatialSpec<IntSize>()
	val effects = MaterialTheme.motionScheme.defaultEffectsSpec<Float>()
	BoxWithConstraints(Modifier.fillMaxSize().background(page)) {
		val rail = maxWidth >= 600.dp
		Row(Modifier.fillMaxSize()) {
			AnimatedVisibility(rail && showNavigation, enter = expandHorizontally(spatial) + fadeIn(effects), exit = shrinkHorizontally(spatial) + fadeOut(effects)) {
				AppSidebarNavigation(selected, NavigationStyle.AndroidRail, onSelected, railHeader = railHeader)
			}
			Scaffold(
				modifier = Modifier.weight(1f).then(if (onBack == null) Modifier.nestedScroll(scrollBehavior.nestedScrollConnection) else Modifier),
				containerColor = page,
				topBar = {
					AnimatedVisibility(showTopBar, enter = expandVertically(spatial) + fadeIn(effects), exit = shrinkVertically(spatial) + fadeOut(effects)) {
						val colors = TopAppBarDefaults.topAppBarColors(containerColor = page, scrolledContainerColor = page)
						val navigationIcon: @Composable () -> Unit = {
							if (onBack != null) IconButton(onClick = onBack) {
								PlatformIcon(AppIcon.ArrowBack, stringResource(Res.string.button_back))
							}
						}
						if (onBack == null) {
							LargeFlexibleTopAppBar(
								title = { Text(title, modifier = Modifier.semantics { heading() }, maxLines = 1, overflow = TextOverflow.Ellipsis) },
								actions = topBarActions,
								colors = colors,
								scrollBehavior = scrollBehavior,
							)
						} else {
							TopAppBar(
								title = { Text(title, modifier = Modifier.semantics { heading() }, maxLines = 1, overflow = TextOverflow.Ellipsis) },
								navigationIcon = navigationIcon,
								actions = topBarActions,
								colors = colors,
							)
						}
					}
				},
				bottomBar = {
					AnimatedVisibility(!rail && showNavigation, enter = expandVertically(spatial) + fadeIn(effects), exit = shrinkVertically(spatial) + fadeOut(effects)) {
						AppBottomNavigation(selected, onSelected)
					}
				},
				snackbarHost = snackbarHost,
			) { insets ->
				Box(Modifier.fillMaxSize().padding(insets).consumeWindowInsets(insets)) {
					CompositionLocalProvider(LocalRootScaffold provides true) {
						RootPages(selected, swipeEnabled, onSelected, content)
					}
				}
			}
		}
	}
}
