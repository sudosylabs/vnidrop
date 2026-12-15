package com.vnidrop.app

import android.annotation.SuppressLint
import android.app.ForegroundServiceStartNotAllowedException
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.content.ContextCompat
import com.vnidrop.app.notifications.AndroidTransferNotifications

internal class AndroidBackgroundRuntimeKeeper(
	private val context: Context,
) : BackgroundRuntimeKeeper {
	private val lock = Any()
	private var required = false
	private var closed = false

	override fun setRequired(required: Boolean) = synchronized(lock) {
		if (closed || this.required == required) return@synchronized
		val serviceIntent = Intent(context, VniDropBackgroundRuntimeService::class.java)
		if (required) {
			try {
				ContextCompat.startForegroundService(context, serviceIntent)
			} catch (error: IllegalStateException) {
				if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || error !is ForegroundServiceStartNotAllowedException) {
					throw error
				}
				Log.w("VniDropRuntime", "Android deferred the foreground service start")
				return@synchronized
			}
		} else {
			context.stopService(serviceIntent)
		}
		this.required = required
	}

	override fun close() = synchronized(lock) {
		if (closed) return@synchronized
		closed = true
		if (required) {
			context.stopService(Intent(context, VniDropBackgroundRuntimeService::class.java))
			required = false
		}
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
		stopSelf()
	}

	override fun onDestroy() {
		AndroidTransferNotifications.runtimeServiceRunning = false
		releaseLocks()
		super.onDestroy()
	}

	override fun onBind(intent: Intent?): IBinder? = null

	@SuppressLint("WakelockTimeout")
	private fun acquireLocks() {
		// Cached Android processes freeze Iroh's relay; these locks keep the endpoint reachable.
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
