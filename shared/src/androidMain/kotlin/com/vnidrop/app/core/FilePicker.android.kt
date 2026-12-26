package com.vnidrop.app.core

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.error_selection_failed
import vnidrop.shared.generated.resources.receive_unknown_transfer
import vnidrop.shared.generated.resources.send_folder_label
import vnidrop.shared.generated.resources.storage_downloads_name

@Composable
actual fun rememberShareFilePicker(
	onFilesPicked: (List<PickedShareFile>) -> Unit,
	onError: (String) -> Unit,
): ShareFilePicker {
	val context = LocalContext.current
	val scope = rememberCoroutineScope()
	val selectionFailed = stringResource(Res.string.error_selection_failed)
	val fallbackFolder = stringResource(Res.string.send_folder_label)
	val fallbackFile = stringResource(Res.string.receive_unknown_transfer)
	var loadingFiles by remember { mutableStateOf<Job?>(null) }
	val onUrisPicked: (List<Uri>) -> Unit = { uris ->
		if (uris.isEmpty()) {
			onFilesPicked(emptyList())
		} else {
			loadingFiles = scope.launch {
				val result = withContext(Dispatchers.IO) {
					runCatching { uris.map { uri -> context.pickedShareFile(uri, fallbackFile) } }
				}
				result.fold(
					onSuccess = onFilesPicked,
					onFailure = { onError(it.message ?: selectionFailed) },
				)
			}
		}
	}
	val filesLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments(), onUrisPicked)
	// The system photo picker grants read access to what was picked; its URIs
	// open as file descriptors like the document picker's.
	val mediaLauncher = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(), onUrisPicked)
	val folderLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
		if (uri == null) {
			onFilesPicked(emptyList())
			return@rememberLauncherForActivityResult
		}
		runCatching {
			// Share drafts use the temporary picker grant, like individual files.
			val displayName = uri.lastPathSegment
				?.substringAfterLast(':')
				?.substringAfterLast('/')
				?.ifBlank { null }
				?: fallbackFolder
			listOf(
				PickedShareFile(
					value = uri.toString(),
					displayName = displayName,
					sizeBytes = null,
					thumbnailBytes = null,
					isDirectory = true,
				),
			)
		}.fold(
			onSuccess = onFilesPicked,
			onFailure = { onError(it.message ?: selectionFailed) },
		)
	}
	return remember(filesLauncher, folderLauncher, mediaLauncher) {
		object : ShareFilePicker {
			override fun pickFiles() {
				loadingFiles?.cancel()
				filesLauncher.launch(arrayOf("*/*"))
			}

			override fun pickMedia() {
				loadingFiles?.cancel()
				mediaLauncher.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo))
			}

			override fun pickFolder() {
				loadingFiles?.cancel()
				folderLauncher.launch(null)
			}
		}
	}
}

@Composable
actual fun rememberReceiveFolderPicker(
	onFolderPicked: (ReceiveFolder) -> Unit,
	onError: (String) -> Unit,
): ReceiveFolderPicker {
	val downloadsName = stringResource(Res.string.storage_downloads_name)
	val launcher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
		if (uri != null) {
			onFolderPicked(
				ReceiveFolder(
					kind = ReceiveFolderKind.AndroidTreeUri,
					value = uri.toString(),
					displayName = uri.lastPathSegment ?: downloadsName,
				),
			)
		}
	}
	return remember(launcher) {
		object : ReceiveFolderPicker {
			override fun pickFolder() {
				launcher.launch(null)
			}
		}
	}
}

private fun Context.pickedShareFile(uri: Uri, fallbackName: String): PickedShareFile {
	var displayName: String? = null
	var sizeBytes: ULong? = null
	contentResolver.query(uri, null, null, null, null)?.use { cursor ->
		val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
		val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
		if (cursor.moveToFirst()) {
			if (nameIndex >= 0 && !cursor.isNull(nameIndex)) displayName = cursor.getString(nameIndex)
			if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
				sizeBytes = cursor.getLong(sizeIndex).takeIf { it >= 0L }?.toULong()
			}
		}
	}
	return PickedShareFile(
		value = uri.toString(),
		displayName = displayName ?: uri.lastPathSegment ?: fallbackName,
		sizeBytes = sizeBytes,
		thumbnailBytes = runCatching {
			val bitmap = contentResolver.loadThumbnail(uri, android.util.Size(192, 192), null)
			java.io.ByteArrayOutputStream().use { output ->
				bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)
				output.toByteArray()
			}
		}.getOrNull(),
	)
}
