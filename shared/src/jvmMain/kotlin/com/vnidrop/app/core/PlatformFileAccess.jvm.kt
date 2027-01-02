package com.vnidrop.app.core

import uniffi.vnidrop.DeviceFormFactor
import uniffi.vnidrop.DevicePlatform
import uniffi.vnidrop.SourceKind

internal actual suspend fun <T> withPlatformPathAccess(
	kind: SourceKind,
	value: String,
	block: suspend () -> T,
): T = block()

/** The JVM build runs only in tests and desktop previews: report the host OS. */
internal actual fun localDevicePlatform(): DevicePlatform {
	val os = System.getProperty("os.name").orEmpty().lowercase()
	return when {
		os.startsWith("mac") -> DevicePlatform.MACOS
		os.startsWith("windows") -> DevicePlatform.WINDOWS
		os.startsWith("linux") -> DevicePlatform.LINUX
		else -> DevicePlatform.UNKNOWN
	}
}

internal actual fun localDeviceFormFactor(): DeviceFormFactor = DeviceFormFactor.UNKNOWN

internal actual fun localAndroidDocuments(): uniffi.vnidrop.AndroidDocuments? = null
