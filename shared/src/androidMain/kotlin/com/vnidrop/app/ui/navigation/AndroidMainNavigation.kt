package com.vnidrop.app.ui.navigation

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.button_back

@OptIn(ExperimentalMaterial3Api::class)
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
	BoxWithConstraints(Modifier.fillMaxSize()) {
		val rail = maxWidth >= 600.dp
		Row(Modifier.fillMaxSize()) {
			if (rail && showNavigation) AppSidebarNavigation(selected, NavigationStyle.AndroidRail, onSelected, railHeader = railHeader)
			Scaffold(
				modifier = Modifier.weight(1f),
				containerColor = MaterialTheme.colorScheme.surface,
				topBar = {
					if (showTopBar) TopAppBar(
						title = {
							Text(
								title,
								modifier = Modifier.semantics { heading() },
								// Root destinations carry a headline title; nested pages use the standard bar title.
								style = if (onBack == null) MaterialTheme.typography.headlineMedium else MaterialTheme.typography.titleLarge,
								maxLines = 1,
								overflow = TextOverflow.Ellipsis,
							)
						},
						navigationIcon = {
							if (onBack != null) IconButton(onClick = onBack) {
								PlatformIcon(AppIcon.ArrowBack, stringResource(Res.string.button_back))
							}
						},
						actions = topBarActions,
						colors = TopAppBarDefaults.topAppBarColors(
							containerColor = MaterialTheme.colorScheme.surface,
							scrolledContainerColor = MaterialTheme.colorScheme.surfaceContainer,
						),
					)
				},
				bottomBar = { if (!rail && showNavigation) AppBottomNavigation(selected, onSelected) },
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
