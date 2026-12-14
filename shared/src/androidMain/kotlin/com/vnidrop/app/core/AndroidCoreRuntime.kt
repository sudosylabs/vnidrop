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

fun initializeAndroidCoreRuntime(context: Context) {
	check(AndroidCoreRuntime.initialize(context.applicationContext)) {
		"The protected VniDrop runtime could not initialize"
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
