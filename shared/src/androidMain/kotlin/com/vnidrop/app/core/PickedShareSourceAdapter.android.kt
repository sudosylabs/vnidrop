package com.vnidrop.app.core

import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.provider.DocumentsContract
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import java.io.Closeable
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable
internal actual fun rememberPickedShareSourceAdapter(): PickedShareSourceAdapter {
	val context = LocalContext.current.applicationContext
	return remember(context) { AndroidPickedShareSourceAdapter(context) }
}

private class AndroidPickedShareSourceAdapter(
	private val context: Context,
) : PickedShareSourceAdapter {
	override suspend fun <T> withShareSources(
		files: List<PickedShareFile>,
		operation: suspend (List<uniffi.vnidrop.ShareSource>) -> T,
	): Result<T> = withContext(Dispatchers.IO) {
		try {
			require(files.isNotEmpty()) { "Select at least one file to share" }
			val limits = uniffi.vnidrop.defaultCoreLimits()
			require(files.size.toULong() <= limits.maxSources) { "Too many selected sources" }
			if (files.any { it.isDirectory }) {
				val sources = mutableListOf<uniffi.vnidrop.ShareSource>()
				for (file in files) {
					val remaining = limits.maxCollectionFiles - sources.size.toULong()
					require(remaining > 0uL) { "Too many files in the selected folders" }
					val entries = if (file.isDirectory) {
						expandShareDirectory(file, remaining) { uri, projection ->
							context.contentResolver.query(uri, projection, null, null, null)
						}
					} else listOf(file)
					for (entry in entries) sources += entry.documentSource()
				}
				require(sources.isNotEmpty()) { "No files found in the selected folder" }
				return@withContext Result.success(operation(sources))
			}
			val result = withOpenedShareDescriptors(files, open = { file ->
				context.contentResolver.openFileDescriptor(Uri.parse(file.value), "r")
					?: error("Could not open selected file descriptor for ${file.displayName}")
			}) { descriptors ->
				val sources = files.zip(descriptors) { file, descriptor ->
					uniffi.vnidrop.ShareSource(
						kind = uniffi.vnidrop.SourceKind.FILE_DESCRIPTOR,
						value = descriptor.fd.toString(),
						displayName = file.displayName,
						isDirectory = false,
					)
				}
				operation(sources)
			}
			Result.success(result)
		} catch (error: CancellationException) {
			throw error
		} catch (error: Exception) {
			Result.failure(error)
		}
	}

	// Android's picker returns content owned by the user, so there is no app copy to delete.
	override suspend fun discardPickedFiles(files: List<PickedShareFile>) = Unit
}

internal fun PickedShareFile.documentSource(): uniffi.vnidrop.ShareSource {
	require(!isDirectory) { "Expand the folder before opening it" }
	return uniffi.vnidrop.ShareSource(
		kind = uniffi.vnidrop.SourceKind.ANDROID_CONTENT_URI,
		value = value,
		displayName = displayName,
		isDirectory = false,
	)
}

internal suspend fun <Source, Descriptor : Closeable, Result> withOpenedShareDescriptors(
	sources: List<Source>,
	open: (Source) -> Descriptor,
	operation: suspend (List<Descriptor>) -> Result,
): Result {
	val descriptors = mutableListOf<Descriptor>()
	var failure: Throwable? = null
	try {
		for (source in sources) descriptors.add(open(source))
		return operation(descriptors)
	} catch (error: Throwable) {
		failure = error
		throw error
	} finally {
		val operationFailure = failure
		for (descriptor in descriptors.asReversed()) {
			try {
				descriptor.close()
			} catch (error: Exception) {
				val previous = failure
				if (previous == null) failure = error
				else if (previous !== error) previous.addSuppressed(error)
			}
		}
		if (operationFailure == null) failure?.let { throw it }
	}
}

/**
 * Expand a SAF document tree into individual file documents.
 *
 * Rust cannot accept a directory FD. Collection paths preserve the folder
 * root name so receivers see `Folder/nested/file.txt`.
 */
internal fun expandShareDirectory(folder: PickedShareFile, limit: ULong = ULong.MAX_VALUE, children: (Uri, Array<String>) -> Cursor?): List<PickedShareFile> {
	val treeUri = Uri.parse(folder.value)
	val rootId = DocumentsContract.getTreeDocumentId(treeUri)
	val out = mutableListOf<PickedShareFile>()
	val visited = mutableSetOf<String>()
	val pending = ArrayDeque<Pair<String, String>>()
	pending.addLast(rootId to folder.displayName)
	while (pending.isNotEmpty()) {
		val (documentId, relativePath) = pending.removeFirst()
		check(visited.add(documentId)) { "Folder tree contains a cycle" }
		val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, documentId)
		val result = children(
			childrenUri,
			arrayOf(
				DocumentsContract.Document.COLUMN_DOCUMENT_ID,
				DocumentsContract.Document.COLUMN_DISPLAY_NAME,
				DocumentsContract.Document.COLUMN_MIME_TYPE,
				DocumentsContract.Document.COLUMN_SIZE,
			),
		)
		checkNotNull(result) { "Could not read folder contents" }.use { cursor ->
			val extras = cursor.extras
			check(!extras.getBoolean(DocumentsContract.EXTRA_LOADING) && extras.getString(DocumentsContract.EXTRA_ERROR) == null) {
				"Folder contents are incomplete"
			}
			val idIndex = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
			val nameIndex = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
			val mimeIndex = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
			val sizeIndex = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
			while (cursor.moveToNext()) {
				val id = checkNotNull(cursor.getString(idIndex))
				val name = checkNotNull(cursor.getString(nameIndex))
				val mime = checkNotNull(cursor.getString(mimeIndex))
				val childRelative = if (relativePath.isEmpty()) name else "$relativePath/$name"
				if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
					pending.addLast(id to childRelative)
				} else {
					check(out.size.toULong() < limit) { "Too many files in the selected folders" }
					val documentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, id)
					val size = if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
						cursor.getLong(sizeIndex).takeIf { it >= 0L }?.toULong()
					} else {
						null
					}
					out += PickedShareFile(
						value = documentUri.toString(),
						displayName = childRelative,
						sizeBytes = size,
						isDirectory = false,
					)
				}
			}
		}
	}
	return out
}
