package com.vnidrop.app.ui.navigation

import com.vnidrop.app.ui.icons.AppIcon
import org.jetbrains.compose.resources.StringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.linux_transfers
import vnidrop.shared.generated.resources.nav_saved_devices
import vnidrop.shared.generated.resources.nav_settings

enum class AppDestination {
	Transfers,
	SavedDevices,
	Settings,
}

internal data class NavigationItem(
	val destination: AppDestination,
	val label: StringResource,
	val icon: AppIcon,
	val selectedIcon: AppIcon = icon,
)

internal val primaryNavigationItems = listOf(
	NavigationItem(AppDestination.Transfers, Res.string.linux_transfers, AppIcon.Transfers),
	NavigationItem(AppDestination.SavedDevices, Res.string.nav_saved_devices, AppIcon.Device, AppIcon.DeviceFilled),
	NavigationItem(AppDestination.Settings, Res.string.nav_settings, AppIcon.Settings, AppIcon.SettingsFilled),
)
