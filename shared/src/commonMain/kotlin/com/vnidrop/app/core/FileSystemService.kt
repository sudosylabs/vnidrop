package com.vnidrop.app.core

import androidx.compose.runtime.Composable
import uniffi.vnidrop.ReceiveOutputSinkV2

enum class ReceiveFolderKind {
	FileSystemPath,
	/** Shared system Downloads via MediaStore (Android 10+). */
	AndroidPublicDownloads,
	AndroidTreeUri,
}

/** Stable token stored in preferences for [ReceiveFolderKind.AndroidPublicDownloads]. */
const val AndroidPublicDownloadsToken = "media-store:downloads"

data class ReceiveFolder(
	val kind: ReceiveFolderKind,
	val value: String,
	val displayName: String,
)

data class ReceivedStorageInspection(
	val existingBytes: ULong,
	val existingCount: Int,
	val missingCount: Int,
	val inaccessibleCount: Int,
)

enum class FolderAccessStatus {
	Writable,
	PermissionRequired,
	Unavailable,
}

interface FileSystemService {
	val supportsCustomReceiveFolders: Boolean get() = true

	fun defaultReceiveFolder(): ReceiveFolder
	fun effectiveReceiveFolder(configuredFolder: ReceiveFolder): ReceiveFolder =
		if (supportsCustomReceiveFolders) configuredFolder else defaultReceiveFolder()
	suspend fun validateReceiveFolder(folder: ReceiveFolder): FolderAccessStatus
	fun needsReceiveFolderPermission(folder: ReceiveFolder): Boolean = false
	suspend fun requestReceiveFolderPermission(folder: ReceiveFolder): Boolean = true
	suspend fun reconcileReceiveFolderAccess(folder: ReceiveFolder) = Unit
	suspend fun commitReceiveFolderAccess(folder: ReceiveFolder, save: suspend () -> Unit) = save()
	suspend fun inspectReceivedArtifacts(artifacts: List<ReceivedArtifactModel>): ReceivedStorageInspection
	suspend fun temporaryUsage(appDataDir: String): ULong
	/** Reclaims only app-owned temporary files and returns the number of bytes removed. */
	suspend fun reclaimTemporaryStorage(appDataDir: String, receiveFolder: ReceiveFolder): ULong
	fun createReceiveOutputSink(folder: ReceiveFolder): ReceiveOutputSinkV2?
	suspend fun <T> withReceiveOutputSink(folder: ReceiveFolder, receive: suspend (ReceiveOutputSinkV2?) -> T): T =
		receive(createReceiveOutputSink(folder))
	fun canRevealReceiveFolder(folder: ReceiveFolder): Boolean = false
	val canOpenReceivedFiles: Boolean get() = false
	/** Opens one received file in its viewer, or the place several were saved. */
	suspend fun openReceivedFiles(artifacts: List<ReceivedArtifactModel>): Result<Unit> =
		Result.failure(UnsupportedOperationException("Opening received files is not supported"))
	suspend fun revealReceiveFolder(folder: ReceiveFolder): Result<Unit> =
		Result.failure(UnsupportedOperationException("Revealing the receive folder is not supported"))
}

@Composable
expect fun rememberFileSystemService(): FileSystemService

fun ReceiveFolder.isFileSystemPath(): Boolean =
	kind == ReceiveFolderKind.FileSystemPath
