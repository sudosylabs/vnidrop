package com.vnidrop.app.feature.settings

import vnidrop.shared.generated.resources.pairing_allow_confirm
import vnidrop.shared.generated.resources.ios_deny
import vnidrop.shared.generated.resources.ios_allow_body
import vnidrop.shared.generated.resources.android_let_receive
import vnidrop.shared.generated.resources.storage_clear_transfer_cache
import vnidrop.shared.generated.resources.storage_free_up_space
import vnidrop.shared.generated.resources.android_topic_requests
import com.vnidrop.app.preferences.NotificationTopics
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.Modifier
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.v2.runComposeUiTest
import com.vnidrop.app.StartupLayer
import com.vnidrop.app.UiPlatform
import com.vnidrop.app.core.RelayMode
import com.vnidrop.app.feature.app.StartupErrorTestTag
import com.vnidrop.app.feature.approvals.ApprovalModalHost
import com.vnidrop.app.feature.approvals.ApprovalState
import com.vnidrop.app.feature.approvals.PendingApproval
import com.vnidrop.app.notifications.NotificationPermission
import com.vnidrop.app.ui.feedback.UiText
import com.vnidrop.app.ui.platform.LocalUiPlatform
import com.vnidrop.app.ui.state.WindowClass
import com.vnidrop.app.ui.state.formatBytes
import com.vnidrop.app.ui.theme.VniDropTheme
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.getString
import vnidrop.shared.generated.resources.settings_group_connection
import vnidrop.shared.generated.resources.settings_group_this_device
import vnidrop.shared.generated.resources.device_id_label
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.about_bug_report
import vnidrop.shared.generated.resources.approval_pending_count
import vnidrop.shared.generated.resources.approval_sheet_warning
import vnidrop.shared.generated.resources.bug_report_missing_expected
import vnidrop.shared.generated.resources.bug_report_missing_what
import vnidrop.shared.generated.resources.button_approve
import vnidrop.shared.generated.resources.button_clear
import vnidrop.shared.generated.resources.button_open_settings
import vnidrop.shared.generated.resources.button_refuse
import vnidrop.shared.generated.resources.button_retry
import vnidrop.shared.generated.resources.linux_about
import vnidrop.shared.generated.resources.notifications_title
import vnidrop.shared.generated.resources.notifications_topic_requests
import vnidrop.shared.generated.resources.relay_apply
import vnidrop.shared.generated.resources.relay_validation_https_required
import vnidrop.shared.generated.resources.settings_network_title
import vnidrop.shared.generated.resources.storage_free_up_action
import vnidrop.shared.generated.resources.storage_title
import vnidrop.shared.generated.resources.storage_transfer_data
import vnidrop.shared.generated.resources.storage_usage_accessibility
import vnidrop.shared.generated.resources.windows_off

@OptIn(ExperimentalTestApi::class)
class AndroidSettingsTest {
	private val calls = mutableListOf<String>()
	private val storage = StorageBreakdown(
		transferCacheBytes = 400u,
		appDataBytes = 112u,
		temporaryBytes = 64u,
		receivedBytes = 1_200u,
		receivedFileCount = 3,
		missingReceivedFileCount = 0,
		inaccessibleReceivedFileCount = 0,
	)

	@Test
	fun overviewSummarisesEachGroupAndOpensItsPage() = runComposeUiTest {
		setContent {
			Android {
				// The app hosts the overview in a scrolling page; the rows are taller than a test window.
				Column(Modifier.verticalScroll(rememberScrollState())) {
				AndroidSettingsOverview(
					SettingsState(
						username = "Pixel 8a",
						appVersion = "0.9.0",
						notificationPermission = NotificationPermission.Denied,
						storage = storage,
					),
					onSectionSelected = { calls += it.name },
					onDynamicColorsChanged = {},
				)
				}
			}
		}
		onNodeWithText("Pixel 8a").assertExists()
		onNodeWithText(Res.string.windows_off.value).assertExists()
		onNodeWithText("${formatBytes(storage.deviceImpactBytes)} on this device").assertExists()
		onNodeWithText("Version 0.9.0 · Apache 2.0").assertExists()
		onNodeWithText(Res.string.settings_group_this_device.value).assertExists()
		onNodeWithText(Res.string.settings_group_connection.value).assertExists()

		onNodeWithText(Res.string.notifications_title.value).performScrollTo().performClick()
		onNodeWithText(Res.string.settings_network_title.value).performScrollTo().performClick()
		onNodeWithText(Res.string.storage_title.value).performScrollTo().performClick()
		onNodeWithText(Res.string.linux_about.value).performScrollTo().performClick()
		onNodeWithText(Res.string.about_bug_report.value).performScrollTo().performClick()
		runOnIdle { assertEquals(listOf("Notifications", "Network", "Storage", "About", "BugReport"), calls) }
	}

	@Test
	fun notificationsExplainTopicsAndOfferSystemSettingsWhenDenied() = runComposeUiTest {
		setContent {
			Android {
				Settings(SettingsState(selectedSection = SettingsSection.Notifications, notificationPermission = NotificationPermission.Denied))
			}
		}
		onNodeWithText(Res.string.android_topic_requests.value).assertIsNotEnabled()
		onNodeWithText(Res.string.button_open_settings.value).performClick()
		runOnIdle { assertEquals(listOf("open-settings"), calls) }
	}

	@Test
	fun notificationTopicsSwitchOneKindOffWhileNotificationsAreOn() = runComposeUiTest {
		setContent {
			Android {
				Settings(
					SettingsState(
						selectedSection = SettingsSection.Notifications,
						notificationsEnabled = true,
						notificationPermission = NotificationPermission.Granted,
						notificationTopics = NotificationTopics(finished = false),
					),
				)
			}
		}
		onNodeWithTag("notification-topic-Requests").assertIsOn().performClick()
		onNodeWithTag("notification-topic-Finished").assertIsOff().performClick()
		runOnIdle { assertEquals(listOf("topic:Requests:false", "topic:Finished:true"), calls) }
	}

	@Test
	fun networkMarksOnlyTheFailingLineAndBlocksApplyDuringTransfers() = runComposeUiTest {
		setContent {
			Android {
				Settings(
					SettingsState(
						selectedSection = SettingsSection.Network,
						relayMode = RelayMode.StrictCustom,
						relayUrls = listOf("https://relay-a.example.net", "relay-b.example.net"),
						relayInputError = RelaySettingsInputError.HttpsRequired(2),
						hasActiveNetworkWork = true,
					),
				)
			}
		}
		onAllNodesWithText(Res.string.relay_validation_https_required.value(2)).assertCountEquals(1)
		onAllNodesWithText(Res.string.relay_validation_https_required.value(1)).assertCountEquals(0)
		onNodeWithText(Res.string.relay_apply.value).assertIsNotEnabled()
	}

	@Test
	fun storageDrawsUsageAndKeepsClearBlockedDuringTransfers() = runComposeUiTest {
		setContent {
			Android {
				Settings(SettingsState(selectedSection = SettingsSection.Storage, storage = storage, hasActiveNetworkWork = false))
			}
		}
		// The history database is reported as transfer data.
		val transferData = formatBytes(storage.transferCacheBytes + storage.appDataBytes)
		onNodeWithText(formatBytes(storage.deviceImpactBytes)).assertExists()
		onNodeWithText(Res.string.storage_transfer_data.value).assertExists()
		onNodeWithText(transferData).assertExists()
		onNodeWithContentDescription(
			Res.string.storage_usage_accessibility.value(formatBytes(storage.receivedBytes), transferData, formatBytes(storage.temporaryBytes)),
		).assertExists()
		onNodeWithText(Res.string.storage_free_up_space.value).performClick()
		runOnIdle { assertEquals(listOf("free-up"), calls) }
	}

	@Test
	fun clearTransferCacheIsDisabledWhileTransfersRun() = runComposeUiTest {
		setContent { Android { Settings(SettingsState(selectedSection = SettingsSection.Storage, storage = storage, hasActiveNetworkWork = true)) } }
		onNodeWithText(Res.string.storage_clear_transfer_cache.value).assertIsNotEnabled()
		onNodeWithText(Res.string.storage_free_up_space.value).assertIsNotEnabled()
	}

	@Test
	fun bugReportMarksOnlyTheEmptyRequiredFieldAfterSubmit() = runComposeUiTest {
		setContent {
			Android {
				Settings(SettingsState(selectedSection = SettingsSection.BugReport, bugWhatHappened = "QR code missing", bugValidationShown = true))
			}
		}
		onNodeWithText(Res.string.bug_report_missing_expected.value).assertExists()
		onAllNodesWithText(Res.string.bug_report_missing_what.value).assertCountEquals(0)
	}

	@Test
	fun approvalDialogShowsTheWholeDeviceIdAndScope() = runComposeUiTest {
		val endpoint = "7f3a91c2aa55bb66cc77dd885d0e04b1"
		val approvals = ApprovalState(
			pending = listOf(
				PendingApproval("r1", 1u, "Studio renders", "Lena", null, endpoint, 1),
				PendingApproval("r2", 2u, "Studio renders", "Sam", null, "other", 2),
			),
		)
		setContent { Android { ApprovalModalHost(approvals, onAccept = { calls += "approve:$it" }, onRefuse = { calls += "refuse:$it" }) } }
		onNodeWithText(Res.string.device_id_label.value).assertExists()
		onNodeWithText(endpoint).assertExists()
		onNodeWithText(Res.string.android_let_receive.value("Lena", "Studio renders")).assertExists()
		onNodeWithText("${Res.string.ios_allow_body.value} ${Res.string.approval_pending_count.value(2)}").assertExists()
		onNodeWithText(Res.string.ios_deny.value).performClick()
		onNodeWithText(Res.string.pairing_allow_confirm.value).performClick()
		runOnIdle { assertEquals(listOf("refuse:r1", "approve:r1"), calls) }
	}

	@Test
	fun startupErrorOffersRetryAndReportOnAndroidOnly() = runComposeUiTest {
		val platform = mutableStateOf(UiPlatform.Android)
		setContent {
			CompositionLocalProvider(LocalUiPlatform provides platform.value) {
				VniDropTheme(isDarkTheme = false) {
					StartupLayer(
						label = "",
						showOverlay = false,
						windowChrome = null,
						error = UiText.Dynamic("Could not bind."),
						onRetry = { calls += "retry" },
						onReportBug = { calls += "report" },
					)
				}
			}
		}
		onNodeWithText(Res.string.button_retry.value).performClick()
		onNodeWithText(Res.string.about_bug_report.value).performClick()
		runOnIdle {
			assertEquals(listOf("retry", "report"), calls)
			platform.value = UiPlatform.Desktop
		}
		onAllNodesWithText(Res.string.button_retry.value).assertCountEquals(0)
		onNodeWithTag(StartupErrorTestTag).assertDoesNotExist()
	}

	@Composable
	private fun Android(content: @Composable () -> Unit) {
		CompositionLocalProvider(LocalUiPlatform provides UiPlatform.Android) { VniDropTheme(isDarkTheme = false, content = content) }
	}

	@Composable
	private fun Settings(state: SettingsState) = SettingsScreen(
		state = state,
		windowClass = WindowClass.Phone,
		onSectionSelected = {},
		onUsernameChanged = {},
		onThemeModeChanged = {},
		onChooseFolder = {},
		onResetFolder = {},
		onNotificationsChanged = {},
		onOpenNotificationSettings = { calls += "open-settings" },
		onNotificationTopicChanged = { topic, on -> calls += "topic:${topic.name}:$on" },
		onBugWhatChanged = {},
		onBugExpectedChanged = {},
		onBugStepsChanged = {},
		onBugContactChanged = {},
		onBugIncludeLogsChanged = {},
		onSubmitBugReport = {},
		onFreeUpSpace = { calls += "free-up" },
	)
}

private val StringResource.value: String get() = runBlocking { getString(this@value) }

private fun StringResource.value(vararg args: Any): String = runBlocking { getString(this@value, *args) }
