package com.vnidrop.app.ui.state

import androidx.compose.runtime.Composable
import org.jetbrains.compose.resources.pluralStringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.transfer_file_count

/** "2 files · 172 B", or only the size for one file, whose name the row already shows. */
@Composable
internal fun transferSizeSummary(fileCount: ULong, totalSize: ULong): String {
	val count = fileCount.coerceAtMost(Int.MAX_VALUE.toULong()).toInt()
	return if (count == 1) formatBytes(totalSize) else "${pluralStringResource(Res.plurals.transfer_file_count, count, count)} · ${formatBytes(totalSize)}"
}
