package com.vnidrop.app.core

import android.content.Context
import android.content.res.Resources
import uniffi.vnidrop.DeviceFormFactor
import uniffi.vnidrop.DevicePlatform

internal object AndroidCoreRuntime {
	init {
		System.loadLibrary("vnidrop")
	}

	external fun initialize(context: Context): Boolean
}

@Volatile
private var documents: uniffi.vnidrop.AndroidDocuments? = null

internal actual fun localAndroidDocuments(): uniffi.vnidrop.AndroidDocuments? = documents

fun initializeAndroidCoreRuntime(context: Context) {
	check(AndroidCoreRuntime.initialize(context.applicationContext)) {
		"The protected VniDrop runtime could not initialize"
	}
	val resolver = context.applicationContext.contentResolver
	documents = object : uniffi.vnidrop.AndroidDocuments {
		override fun openFile(uri: String): Int = try {
			resolver.openFileDescriptor(android.net.Uri.parse(uri), "r")?.use { it.detachFd() }
				?: throw uniffi.vnidrop.VnidropException.Filesystem("Cannot open the selected document")
		} catch (_: SecurityException) {
			throw uniffi.vnidrop.VnidropException.FilesystemPermission("Cannot read the selected document")
		} catch (_: Exception) {
			throw uniffi.vnidrop.VnidropException.Filesystem("Cannot open the selected document")
		}
	}
}

internal actual fun localDevicePlatform(): DevicePlatform = DevicePlatform.ANDROID

/** 600dp is Android's own tablet breakpoint (the `sw600dp` qualifier). */
internal actual fun localDeviceFormFactor(): DeviceFormFactor =
	if (Resources.getSystem().configuration.smallestScreenWidthDp >= 600) {
		DeviceFormFactor.TABLET
	} else {
		DeviceFormFactor.PHONE
	}
