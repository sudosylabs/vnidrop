package com.vnidrop.app

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Application
import android.app.ForegroundServiceStartNotAllowedException
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.content.ContextCompat
import com.vnidrop.app.notifications.AndroidTransferNotifications
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.jetbrains.compose.resources.getString
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.android_background_paused_body
import vnidrop.shared.generated.resources.android_background_paused_title

internal class AndroidBackgroundRuntimeKeeper(
	private val context: Context,
) : BackgroundRuntimeKeeper {
	private val application = context.applicationContext as Application
	private val service = Intent(context, VniDropBackgroundRuntimeService::class.java)
	private var required = false
	private var closed = false

	// Demand can outlive a rejected start or a data-sync timeout. Only a
	// genuine return to the foreground should retry an unchanged demand.
	private val callbacks = object : Application.ActivityLifecycleCallbacks {
		override fun onActivityResumed(activity: Activity) = retryOnResume()
		override fun onActivityCreated(activity: Activity, state: Bundle?) = Unit
		override fun onActivityStarted(activity: Activity) = Unit
		override fun onActivityPaused(activity: Activity) = Unit
		override fun onActivityStopped(activity: Activity) = Unit
		override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit
		override fun onActivityDestroyed(activity: Activity) = Unit
	}

	@Synchronized
	override fun setRequired(required: Boolean) {
		if (closed || this.required == required) return
		this.required = required
		if (required) {
			application.registerActivityLifecycleCallbacks(callbacks)
			startService()
		} else {
			application.unregisterActivityLifecycleCallbacks(callbacks)
			context.stopService(service)
			// Removes a "paused" notice left by a timeout: nothing is waiting to continue.
			AndroidTransferNotifications.refreshRuntimeNotification(context, AndroidTransferNotifications.ongoing.value)
		}
	}

	@Synchronized
	private fun retryOnResume() {
		if (required && !closed && !AndroidTransferNotifications.runtimeServiceRunning) startService()
	}

	private fun startService() {
		try {
			ContextCompat.startForegroundService(context, service)
		} catch (error: IllegalStateException) {
			if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || error !is ForegroundServiceStartNotAllowedException) throw error
			Log.w("VniDropRuntime", "Foreground start deferred until the next activity resume")
		}
	}

	@Synchronized
	override fun close() {
		setRequired(false)
		closed = true
	}
}

class VniDropBackgroundRuntimeService : Service() {
	private var wakeLock: PowerManager.WakeLock? = null
	private var wifiLock: WifiManager.WifiLock? = null

	override fun onCreate() {
		super.onCreate()
		AndroidTransferNotifications.ensureRuntimeChannel(this)
		acquireLocks()
	}

	override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
		val notification = AndroidTransferNotifications.runtimeNotification(this, AndroidTransferNotifications.ongoing.value)
		try {
			startForeground(NotificationId, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
		} catch (_: RuntimeException) {
			stopSelf()
			return START_NOT_STICKY
		}
		AndroidTransferNotifications.runtimeServiceRunning = true
		return START_NOT_STICKY
	}

	override fun onTimeout(startId: Int, fgsType: Int) {
		AndroidTransferNotifications.runtimeServiceRunning = false
		releaseLocks()
		stopSelf()
		// Android ended the background time; say so instead of letting the notice vanish.
		// Resuming the app starts the service again, which replaces this notice.
		val context = applicationContext
		CoroutineScope(Dispatchers.Default).launch {
			runCatching {
				AndroidTransferNotifications.showPaused(
					context,
					getString(Res.string.android_background_paused_title),
					getString(Res.string.android_background_paused_body),
				)
			}
		}
	}

	override fun onDestroy() {
		AndroidTransferNotifications.runtimeServiceRunning = false
		releaseLocks()
		super.onDestroy()
	}

	override fun onBind(intent: Intent?): IBinder? = null

	@SuppressLint("WakelockTimeout")
	private fun acquireLocks() {
		// A partial wake lock keeps the CPU awake. Low-latency Wi-Fi is
		// opportunistic and cannot guarantee screen-off reachability.
		if (wakeLock?.isHeld != true) {
			val lock = getSystemService(PowerManager::class.java)
				?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WakeLockTag)
				?.apply { setReferenceCounted(false) }
			runCatching { lock?.acquire() }
			if (lock?.isHeld == true) wakeLock = lock
		}
		if (wifiLock?.isHeld != true) {
			val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
			val lock = wifi?.createWifiLock(WifiManager.WIFI_MODE_FULL_LOW_LATENCY, WifiLockTag)?.apply { setReferenceCounted(false) }
			runCatching { lock?.acquire() }
			if (lock?.isHeld == true) wifiLock = lock
		}
	}

	private fun releaseLocks() {
		runCatching { if (wakeLock?.isHeld == true) wakeLock?.release() }
		wakeLock = null
		runCatching { if (wifiLock?.isHeld == true) wifiLock?.release() }
		wifiLock = null
	}

	internal companion object {
		private const val ChannelId = AndroidTransferNotifications.RuntimeChannelId
		private const val NotificationId = AndroidTransferNotifications.RuntimeNotificationId
		private const val WakeLockTag = "vnidrop:runtime"
		private const val WifiLockTag = "vnidrop:runtime-wifi"
	}
}
