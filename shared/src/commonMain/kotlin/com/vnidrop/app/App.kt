package com.vnidrop.app

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.vnidrop.app.core.TargetedTransferStateModel
import com.vnidrop.app.core.rememberReceiveFolderPicker
import androidx.lifecycle.viewmodel.compose.viewModel
import com.vnidrop.app.core.rememberPickedShareSourceAdapter
import com.vnidrop.app.feature.app.AppGraphViewModel
import com.vnidrop.app.feature.app.AppViewModel
import com.vnidrop.app.feature.app.StartupErrorPage
import com.vnidrop.app.feature.app.StartupRecovery
import com.vnidrop.app.feature.approvals.ApprovalModalHost
import com.vnidrop.app.feature.receive.ReceiveMethod
import com.vnidrop.app.feature.receive.ReceiveViewModel
import com.vnidrop.app.feature.saveddevices.PairingPromptHost
import com.vnidrop.app.feature.saveddevices.SavedDevicesState
import com.vnidrop.app.feature.saveddevices.savedDeviceItems
import com.vnidrop.app.feature.saveddevices.SavedDevicesRoute
import com.vnidrop.app.feature.saveddevices.SavedDevicesViewModel
import com.vnidrop.app.feature.saveddevices.TargetedOfferModalHost
import com.vnidrop.app.feature.send.SendViewModel
import com.vnidrop.app.feature.send.TransferDraftHost
import com.vnidrop.app.feature.send.TransferDraftViewModel
import com.vnidrop.app.feature.settings.SettingsDevicesRow
import com.vnidrop.app.feature.settings.SettingsRoute
import com.vnidrop.app.feature.settings.SettingsSection
import com.vnidrop.app.feature.settings.SettingsViewModel
import com.vnidrop.app.feature.settings.title
import com.vnidrop.app.feature.transfers.TransfersRoute
import com.vnidrop.app.platform.PlatformSystemAppearance
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.feedback.VniDropSnackbarHost
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.navigation.AndroidMainNavigation
import com.vnidrop.app.ui.navigation.AppDestination
import com.vnidrop.app.ui.navigation.primaryNavigationItems
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.platform.contentWindowClassFor
import com.vnidrop.app.ui.shell.AppShell
import com.vnidrop.app.ui.shell.ScreenScrollContainer
import com.vnidrop.app.ui.theme.LocalVniDropColors
import com.vnidrop.app.ui.theme.VniDropTheme
import com.vnidrop.app.ui.theme.rememberResolvedDarkTheme
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withTimeoutOrNull
import org.jetbrains.compose.resources.pluralStringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.app_starting
import vnidrop.shared.generated.resources.android_no_saved_devices_body
import vnidrop.shared.generated.resources.android_blocked_count
import vnidrop.shared.generated.resources.android_saved_count
import vnidrop.shared.generated.resources.format_separated_pair
import vnidrop.shared.generated.resources.app_brand_name
import vnidrop.shared.generated.resources.nav_settings
import vnidrop.shared.generated.resources.receive_history_title

@Composable
fun App(
	dependencies: AppDependencies,
	windowChromeTopInset: Dp = 0.dp,
	windowContentTopStartRadius: Dp = 0.dp,
	useNativeWindowBackdrop: Boolean = false,
	onResolvedDarkThemeChanged: (Boolean) -> Unit = {},
	windowChrome: (@Composable () -> Unit)? = null,
	windowFocused: Boolean = true,
) {
	val graphHolder = viewModel { AppGraphViewModel(dependencies) }
	val graph = graphHolder.graph
	val sourceAdapter = rememberPickedShareSourceAdapter()

	val appViewModel = viewModel {
		AppViewModel(
			dependencies.environment,
			graph.coreRepository,
			graph.preferencesRepository,
			graph.messages,
		)
	}
	val sendViewModel = viewModel {
		SendViewModel(
			graph.coreRepository,
			graph.filePreviewRepository,
			graph.messages,
		)
	}
	val invitationDraftViewModel = viewModel(key = "invitation-transfer-draft") {
		TransferDraftViewModel(
			graph.coreRepository,
			sourceAdapter,
			graph.filePreviewRepository,
			graph.messages,
		)
	}
	val targetedDraftViewModel = viewModel(key = "targeted-transfer-draft") {
		TransferDraftViewModel(
			graph.coreRepository,
			sourceAdapter,
			graph.filePreviewRepository,
			graph.messages,
		)
	}
	val receiveViewModel = viewModel {
		ReceiveViewModel(
			graph.coreRepository,
			graph.dependencies.fileSystemService,
			graph.preferencesRepository,
			graph.messages,
		)
	}
	val settingsViewModel = viewModel {
		SettingsViewModel(
			dependencies.environment,
			dependencies.deviceInfoProvider,
			graph.dependencies.fileSystemService,
			graph.coreRepository,
			graph.preferencesRepository,
			dependencies.localNotificationService,
			graph.messages,
			graph.diagnostics.bugReports,
		)
	}
	val savedDevicesViewModel = viewModel {
		SavedDevicesViewModel(
			graph.coreRepository,
			graph.dependencies.fileSystemService,
			graph.preferencesRepository,
			graph.messages,
		)
	}
	val appState by appViewModel.state.collectAsStateWithLifecycle()
	val sendState by sendViewModel.state.collectAsStateWithLifecycle()
	val invitationDraftState by invitationDraftViewModel.state.collectAsStateWithLifecycle()
	val targetedDraftState by targetedDraftViewModel.state.collectAsStateWithLifecycle()
	val sendCoreState by sendViewModel.coreState.collectAsStateWithLifecycle()
	val receiveState by receiveViewModel.state.collectAsStateWithLifecycle()
	val approvalState by graph.approvalCoordinator.state.collectAsStateWithLifecycle()
	val savedDevicesState by savedDevicesViewModel.state.collectAsStateWithLifecycle()
	val settingsState by settingsViewModel.state.collectAsStateWithLifecycle()
	val receiveFolderPicker = rememberReceiveFolderPicker(settingsViewModel::onReceiveFolderPicked, settingsViewModel::onReceiveFolderPickFailed)
	val username by graph.preferencesRepository.preferences
		.map { it.username }
		.collectAsStateWithLifecycle(initialValue = dependencies.environment.defaultUsername)
	val lifecycleOwner = LocalLifecycleOwner.current
	LaunchedEffect(graph, windowFocused) {
		graph.visibility.setWindowFocused(windowFocused)
	}
	LaunchedEffect(dependencies.externalInvitations, appViewModel, receiveViewModel) {
		dependencies.externalInvitations.invitations.collect { invitation ->
			appViewModel.selectDestination(AppDestination.Transfers)
			if (invitation.isSuccess) {
				// Cold-open can race app startup. Wait for core before inspecting so
				// the ticket is not dropped as "not initialized", but do not block
				// forever if initialization failed.
				val ready = withTimeoutOrNull(30_000) {
					receiveViewModel.coreState.filter { it.isInitialized }.first()
				}
				if (ready == null) {
					receiveViewModel.onInvitationResult(
						ReceiveMethod.InvitationFile,
						Result.failure(IllegalStateException("VniDrop is still starting up")),
					)
					return@collect
				}
				// Queue behind work in flight and a draft on screen; see acceptsExternalInvitation.
				receiveViewModel.state.filter { it.acceptsExternalInvitation }.first()
			}
			receiveViewModel.onInvitationResult(ReceiveMethod.InvitationFile, invitation)
		}
	}
	DisposableEffect(lifecycleOwner, graph, settingsViewModel) {
		val observer = LifecycleEventObserver { _, event ->
			when (event) {
				Lifecycle.Event.ON_START -> {
					graph.visibility.setForeground(true)
					settingsViewModel.refreshNotificationPermission()
				}
				Lifecycle.Event.ON_STOP -> {
					graph.visibility.setForeground(false)
				}
				else -> Unit
			}
		}
		lifecycleOwner.lifecycle.addObserver(observer)
		onDispose {
			lifecycleOwner.lifecycle.removeObserver(observer)
		}
	}

	val darkTheme = rememberResolvedDarkTheme(appState.themeMode)
	LaunchedEffect(darkTheme, onResolvedDarkThemeChanged) {
		onResolvedDarkThemeChanged(darkTheme)
	}
	PlatformSystemAppearance(darkTheme)
	CompositionLocalProvider(LocalUiPlatform provides dependencies.environment.uiPlatform) {
		VniDropTheme(isDarkTheme = darkTheme, useDynamicColors = appState.useDynamicColors) {
			Box(
				modifier = Modifier
					.fillMaxSize()
					.background(
						if (useNativeWindowBackdrop) Color.Transparent
						else LocalVniDropColors.current.backgroundSurface200,
					),
			) {
				BoxWithConstraints(
					modifier = Modifier
						.fillMaxSize()
						.padding(top = windowChromeTopInset),
				) {
					val windowClass = contentWindowClassFor(dependencies.environment.uiPlatform, maxWidth.value)
					val android = dependencies.environment.uiPlatform == UiPlatform.Android
					// Where back from the saved devices goes: Home or Settings > Devices.
					var devicesReturn by remember { mutableStateOf(AppDestination.Transfers) }
					// Android History is a page above Home, behind its clock; back returns to Home.
					var historyOpen by rememberSaveable { mutableStateOf(false) }
					val openDevices: (AppDestination, String?) -> Unit = { from, peer ->
						devicesReturn = from
						peer?.let(savedDevicesViewModel::showDevice)
						appViewModel.selectDestination(AppDestination.SavedDevices)
					}
					val page: @Composable (AppDestination) -> Unit = { destination ->
						when (destination) {
							AppDestination.Transfers -> TransfersRoute(
								sendViewModel,
								invitationDraftViewModel,
								receiveViewModel,
								username,
								windowClass,
								messages = graph.messages,
								onChangeReceiveFolder = if (settingsState.supportsCustomReceiveFolders) receiveFolderPicker::pickFolder else null,
								interruptedTransfers = savedDevicesState.targetedTransfers.filter { it.state == TargetedTransferStateModel.Interrupted },
								onInterruptedDetails = { peer ->
									savedDevicesViewModel.showDevice(peer)
									appViewModel.selectDestination(AppDestination.SavedDevices)
								},
								onTransferCreated = { creation ->
									if (creation.awaitsRemoteApproval) settingsViewModel.promptForBackgroundNotifications()
								},
								homeTrailing = if (android) {
									{
										savedDeviceItems(
											state = savedDevicesState,
											onRetry = savedDevicesViewModel::retry,
											onRememberEligible = savedDevicesViewModel::rememberEligible,
											onDeclineEligible = savedDevicesViewModel::declineEligible,
											onAcceptIncoming = savedDevicesViewModel::acceptIncoming,
											onDeclineIncoming = savedDevicesViewModel::declineIncoming,
											onAcceptOffer = savedDevicesViewModel::acceptTargetedOffer,
											onDeclineOffer = savedDevicesViewModel::declineTargetedOffer,
											onOpenDevice = { peer -> openDevices(AppDestination.Transfers, peer) },
											emptyBody = Res.string.android_no_saved_devices_body,
										)
									}
								} else null,
								showHistory = android && historyOpen,
							)
							AppDestination.SavedDevices -> SavedDevicesRoute(
								savedDevicesViewModel,
								targetedDraftViewModel,
								windowClass,
								// A device opened from Home closes back to Home.
								onDetailsClosed = { if (devicesReturn == AppDestination.Transfers) appViewModel.selectDestination(AppDestination.Transfers) },
							)
							AppDestination.Settings -> androidx.compose.foundation.layout.BoxWithConstraints {
								val pageHeight = maxHeight - 24.dp
								ScreenScrollContainer(contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = if (dependencies.environment.uiPlatform == UiPlatform.Android && settingsState.selectedSection == SettingsSection.Overview) 0.dp else 16.dp, vertical = 12.dp)) {
									androidx.compose.runtime.CompositionLocalProvider(com.vnidrop.app.feature.settings.LocalAndroidSettingsPageHeight provides pageHeight) {
										SettingsRoute(
											settingsViewModel,
											windowClass,
											devicesRow = if (android) SettingsDevicesRow(devicesSummary(savedDevicesState)) { openDevices(AppDestination.Settings, null) } else null,
										)
									}
								}
							}
						}
					}
					if (dependencies.environment.uiPlatform == UiPlatform.Android) {
						val details = appState.destination == AppDestination.Transfers && sendCoreState.transfers.any { it.transferId == sendState.selectedTransferId }
						val settingsDetail = appState.destination == AppDestination.Settings && settingsState.selectedSection != SettingsSection.Overview
						val draftOpen = invitationDraftState.isOpen || targetedDraftState.isOpen
						val history = historyOpen && appState.destination == AppDestination.Transfers
						val onBack: (() -> Unit)? = when {
							// The transfer page handles back itself and returns to History.
							history && !details -> ({ historyOpen = false })
							settingsDetail -> ({ settingsViewModel.selectSection(if (settingsState.selectedSection == SettingsSection.BugReport) SettingsSection.About else SettingsSection.Overview) })
							appState.destination == AppDestination.Settings -> ({ appViewModel.selectDestination(AppDestination.Transfers) })
							appState.destination == AppDestination.SavedDevices -> ({ appViewModel.selectDestination(devicesReturn) })
							else -> null
						}
						// One home with Settings behind the gear: no navigation bar or rail.
						AndroidMainNavigation(
							selected = appState.destination,
							title = when {
								settingsDetail -> settingsState.selectedSection.title()
								history -> stringResource(Res.string.receive_history_title)
								appState.destination == AppDestination.Transfers -> stringResource(Res.string.app_brand_name)
								else -> stringResource(primaryNavigationItems.first { it.destination == appState.destination }.label)
							},
							showTopBar = !details,
							showNavigation = false,
							swipeEnabled = false,
							onBack = onBack,
							onSelected = { destination ->
								if (details && destination == AppDestination.Transfers) sendViewModel.closeTransferDetails()
								appViewModel.selectDestination(destination)
							},
							topBarActions = {
								if (appState.destination == AppDestination.Transfers && !history) {
									IconButton(onClick = { historyOpen = true }, modifier = Modifier.testTag("home-history")) {
										PlatformIcon(AppIcon.History, stringResource(Res.string.receive_history_title))
									}
									IconButton(onClick = { appViewModel.selectDestination(AppDestination.Settings) }, modifier = Modifier.testTag("home-settings")) {
										PlatformIcon(AppIcon.Settings, stringResource(Res.string.nav_settings))
									}
								}
							},
							railHeader = {},
							snackbarHost = {
								if (!draftOpen && !receiveState.isAcquisitionOpen) VniDropSnackbarHost(graph.messages)
							},
							content = page,
						)
					} else {
					AppShell(
						modifier = Modifier.fillMaxSize(),
						selectedDestination = appState.destination,
						windowClass = windowClass,
						uiPlatform = dependencies.environment.uiPlatform,
						mainContentTopStartRadius = windowContentTopStartRadius,
						showNavigation = !(appState.destination == AppDestination.Transfers && sendCoreState.transfers.any { it.transferId == sendState.selectedTransferId }),
						useNativeWindowBackdrop = useNativeWindowBackdrop,
						onDestinationSelected = appViewModel::selectDestination,
						overlay = {
							if (dependencies.environment.uiPlatform != UiPlatform.Android || (!invitationDraftState.isOpen && !targetedDraftState.isOpen)) {
								VniDropSnackbarHost(graph.messages, Modifier.align(Alignment.BottomCenter))
							}
						},
					) {
						page(appState.destination)
					}
					}
					ApprovalModalHost(
						state = approvalState,
						onAccept = graph.approvalCoordinator::accept,
						onRefuse = graph.approvalCoordinator::refuse,
						showNotificationPrompt = settingsState.shouldOfferNotificationEnable,
						onEnableNotifications = settingsViewModel::enableNotificationsFromContext,
					)
					if (appState.destination != AppDestination.SavedDevices) {
						PairingPromptHost(
							state = savedDevicesState.pairingPrompt,
							onAccept = savedDevicesViewModel::acceptPairingPrompt,
							onDecline = savedDevicesViewModel::declinePairingPrompt,
							onDismiss = savedDevicesViewModel::dismissPairingPrompt,
						)
						TargetedOfferModalHost(
							state = savedDevicesState.targetedOffers,
							onAccept = savedDevicesViewModel::acceptTargetedOffer,
							onDecline = savedDevicesViewModel::declineTargetedOffer,
							showNotificationPrompt = settingsState.shouldOfferNotificationEnable,
							onEnableNotifications = settingsViewModel::enableNotificationsFromContext,
						)
					}
					TransferDraftHost(targetedDraftViewModel, windowClass, graph.messages) { creation ->
						if (creation.awaitsRemoteApproval) settingsViewModel.promptForBackgroundNotifications()
					}
				}
				StartupLayer(
					label = stringResource(Res.string.app_starting),
					showOverlay = !sendCoreState.isInitialized && !appState.startupSettled,
					windowChrome = windowChrome,
					error = appState.startupError,
					recovery = appState.startupRecovery,
					isResettingIdentity = appState.isResettingIdentity,
					onResetIdentity = appViewModel::resetUnrecoverableIdentity,
					onRetry = appViewModel::retryStartup,
					onReportBug = {
						appViewModel.dismissStartupError()
						settingsViewModel.selectSection(SettingsSection.BugReport)
						appViewModel.selectDestination(AppDestination.Settings)
					},
					// Applying another mode there starts the core with it, as from Settings.
					onNetworkSettings = {
						appViewModel.dismissStartupError()
						settingsViewModel.selectSection(SettingsSection.Network)
						appViewModel.selectDestination(AppDestination.Settings)
					},
				)
			}
		}
	}
}

internal const val StartupDetailsDelayMillis = 300L
internal const val StartupLabelFadeDurationMillis = 180
private const val StartupOverlayFadeDurationMillis = 180
private const val StartupIconBreathDurationMillis = 1_200
internal const val StartupIconTestTag = "startup-icon"
internal const val StartupLabelTestTag = "startup-label"
private val StartupIconSize = 44.dp

@Composable
internal fun StartupLayer(
	label: String,
	showOverlay: Boolean,
	windowChrome: (@Composable () -> Unit)?,
	error: UiText? = null,
	recovery: StartupRecovery? = null,
	isResettingIdentity: Boolean = false,
	onResetIdentity: () -> Unit = {},
	onRetry: () -> Unit = {},
	onReportBug: () -> Unit = {},
	onNetworkSettings: () -> Unit = {},
) {
	AnimatedVisibility(
		visible = showOverlay,
		enter = EnterTransition.None,
		exit = fadeOut(tween(StartupOverlayFadeDurationMillis)),
	) {
		StartupOverlay(label)
	}
	if (error != null && LocalUiPlatform.current == UiPlatform.Android) {
		StartupErrorPage(
			error, onRetry, onReportBug,
			recovery = recovery, isResettingIdentity = isResettingIdentity, onResetIdentity = onResetIdentity,
			onNetworkSettings = onNetworkSettings,
		)
	}
	windowChrome?.invoke()
}

@Composable
internal fun StartupOverlay(
	label: String,
	modifier: Modifier = Modifier,
) {
	var showDetails by remember { mutableStateOf(false) }
	LaunchedEffect(Unit) {
		delay(StartupDetailsDelayMillis)
		showDetails = true
	}
	val iconScale = if (showDetails) {
		val transition = rememberInfiniteTransition(label = "startup-icon-breath")
		val scale by transition.animateFloat(
			initialValue = 1f,
			targetValue = 1.05f,
			animationSpec = infiniteRepeatable(
				animation = tween(StartupIconBreathDurationMillis, easing = FastOutSlowInEasing),
				repeatMode = RepeatMode.Reverse,
			),
			label = "startup-icon-scale",
		)
		scale
	} else {
		1f
	}
	val colors = LocalVniDropColors.current

	Box(
		modifier = modifier
			.fillMaxSize()
			.background(colors.backgroundSurface100)
			.semantics { contentDescription = label },
		contentAlignment = Alignment.Center,
	) {
		Column(
			horizontalAlignment = Alignment.CenterHorizontally,
			verticalArrangement = Arrangement.spacedBy(12.dp),
		) {
			PlatformIcon(
				icon = AppIcon.Send,
				contentDescription = null,
				modifier = Modifier
					.size(StartupIconSize)
					.graphicsLayer {
						scaleX = iconScale
						scaleY = iconScale
					}
					.testTag(StartupIconTestTag),
				tint = colors.brandDefault,
			)
			AnimatedVisibility(
				visible = showDetails,
				enter = fadeIn(tween(StartupLabelFadeDurationMillis)),
				exit = fadeOut(tween(StartupLabelFadeDurationMillis)),
			) {
				Text(
					text = label,
					modifier = Modifier.testTag(StartupLabelTestTag),
					style = MaterialTheme.typography.bodyMedium,
					color = colors.foregroundLighter,
				)
			}
		}
	}
}

/** “3 saved · 1 blocked” for the Devices row in Android Settings. */
@Composable
private fun devicesSummary(state: SavedDevicesState): String? {
	val saved = state.savedDevices.size.takeIf { it > 0 }?.let { pluralStringResource(Res.plurals.android_saved_count, it, it) }
	val blocked = state.blockedPeerIds.size.takeIf { it > 0 }?.let { pluralStringResource(Res.plurals.android_blocked_count, it, it) }
	return if (saved != null && blocked != null) stringResource(Res.string.format_separated_pair, saved, blocked) else saved ?: blocked
}
