package com.vnidrop.app.ui.state

import androidx.compose.runtime.Composable
import com.vnidrop.app.core.CoreEventModel
import com.vnidrop.app.core.ReceiverDeliveryStatus
import com.vnidrop.app.core.ReceiverRequestModel
import com.vnidrop.app.core.SenderProgressModel
import com.vnidrop.app.core.TransferIdentityModel
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferStatus
import kotlin.math.roundToInt
import org.jetbrains.compose.resources.PluralStringResource
import org.jetbrains.compose.resources.StringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.format_percent
import vnidrop.shared.generated.resources.progress_cancelled
import vnidrop.shared.generated.resources.progress_completed
import vnidrop.shared.generated.resources.progress_connected
import vnidrop.shared.generated.resources.progress_connecting
import vnidrop.shared.generated.resources.progress_downloading
import vnidrop.shared.generated.resources.progress_failed
import vnidrop.shared.generated.resources.progress_getting_ready
import vnidrop.shared.generated.resources.progress_interrupted
import vnidrop.shared.generated.resources.progress_preparing
import vnidrop.shared.generated.resources.progress_ready
import vnidrop.shared.generated.resources.progress_requesting_access
import vnidrop.shared.generated.resources.progress_saving
import vnidrop.shared.generated.resources.progress_sending
import vnidrop.shared.generated.resources.progress_share_ready
import vnidrop.shared.generated.resources.progress_working
import vnidrop.shared.generated.resources.status_available
import vnidrop.shared.generated.resources.status_cancelled
import vnidrop.shared.generated.resources.status_completed
import vnidrop.shared.generated.resources.status_failed
import vnidrop.shared.generated.resources.status_preparing
import vnidrop.shared.generated.resources.status_receiving
import vnidrop.shared.generated.resources.status_stopped
import vnidrop.shared.generated.resources.transfer_file_count

enum class WindowClass {
	Phone,
	Tablet,
	Desktop,
}

fun windowClassFor(widthDp: Float): WindowClass =
	when {
		widthDp >= 920f -> WindowClass.Desktop
		widthDp >= 600f -> WindowClass.Tablet
		else -> WindowClass.Phone
	}

fun useBottomNavigation(windowClass: WindowClass): Boolean =
	windowClass == WindowClass.Phone

data class TransferProgress(
	val transferId: ULong?,
	val phase: String,
	val kind: String,
	val label: StringResource,
	val progress: Float?,
	val detail: String? = null,
)

fun statusLabelResource(status: TransferStatus): StringResource =
	when (status) {
		TransferStatus.Importing -> Res.string.status_preparing
		TransferStatus.Sharing -> Res.string.status_available
		TransferStatus.Receiving -> Res.string.status_receiving
		TransferStatus.Done -> Res.string.status_completed
		TransferStatus.Cancelled -> Res.string.status_cancelled
		TransferStatus.Stopped -> Res.string.status_stopped
		TransferStatus.Failed -> Res.string.status_failed
	}

/**
 * Whole-percent label for a 0..1 fraction. The catalog escapes the sign as `%%` for Android
 * resources, which Compose resources do not unescape.
 */
@Composable
fun percentLabel(fraction: Float): String =
	stringResource(Res.string.format_percent, (fraction * 100).toInt()).replace("%%", "%")

@Composable
fun displayNameForStatus(status: TransferStatus): String =
	stringResource(statusLabelResource(status))

fun Transfer.isActiveTransfer(): Boolean =
	status in activeTransferStatuses

fun Transfer.canCancelTransfer(): Boolean =
	status in setOf(TransferStatus.Importing, TransferStatus.Sharing, TransferStatus.Receiving)

/**
 * Latest progress snapshot for a transfer, derived from core events.
 *
 * Events are assumed newest-first (as stored by [com.vnidrop.app.core.CoreRepository]).
 */
fun progressForTransfer(events: List<CoreEventModel>, transferId: ULong): TransferProgress? {
	val relevant = events.filter { event ->
		event.transferId == transferId && event.phase in progressPhases && event.kind in progressKinds
	}
	val latest = relevant.firstOrNull() ?: return null
	if (latest.endsVisibleProgress()) return null
	val sizeHint = findKnownSize(events, transferId)
	return TransferProgress(
		transferId = transferId,
		phase = latest.phase,
		kind = latest.kind,
		label = humanProgressLabel(latest),
		progress = parseProgress(latest.dataJson, sizeHint),
		detail = progressDetail(latest),
	)
}

/**
 * Bytes the provider is moving to one receiver of a share right now, or null when it serves no
 * request for that receiver. Samples cover single requests and restart on the next, so callers
 * show activity, never a percentage, and take delivery only from the receiver's durable status.
 */
fun senderActivityBytes(samples: List<SenderProgressModel>, transferId: ULong, receiverKey: String): ULong? {
	val transfer = TransferIdentityModel.Invitation(transferId)
	return samples
		.filter { it.transfer == transfer && it.receiverKey == receiverKey }
		.takeIf { it.isNotEmpty() }
		?.fold(0UL) { sum, sample -> sum + sample.requestPayloadBytes }
}

/**
 * The receivers the provider is sending to now. Approval alone is not sending: an accepted
 * receiver with no current sample (connecting, between requests, or dropped) reads Approved.
 */
fun sendingReceivers(receivers: List<ReceiverRequestModel>, samples: List<SenderProgressModel>): List<ReceiverRequestModel> =
	receivers.filter {
		it.status == ReceiverDeliveryStatus.Accepted && senderActivityBytes(samples, it.transferId, it.progressKey) != null
	}

/** Bytes the provider is sending for one direct transfer now, or null. Activity only, like [senderActivityBytes]. */
fun targetedSenderActivityBytes(samples: List<SenderProgressModel>, transferId: String): ULong? {
	val transfer = TransferIdentityModel.Targeted(transferId)
	return samples
		.filter { it.transfer == transfer }
		.takeIf { it.isNotEmpty() }
		?.fold(0UL) { sum, sample -> sum + sample.requestPayloadBytes }
}

/** A peer's endpoint ID shortened for places where the full ID does not fit or would overwhelm. */
fun shortPeerId(endpointId: String): String =
	if (endpointId.length <= 12) endpointId else endpointId.take(8) + "…"

fun summarizeProgress(events: List<CoreEventModel>): List<TransferProgress> =
	events
		.mapNotNull { it.transferId }
		.distinct()
		.take(6)
		.mapNotNull { progressForTransfer(events, it) }

/** File-count plural resource for transfer subtitles (resolve with [pluralStringResource]). */
fun transferFileCountResource(): PluralStringResource = Res.plurals.transfer_file_count

/**
 * Sizes in decimal units with the locale's decimal mark, as Android's own Files and Settings
 * show them (1 kB = 1000 B): "27 B", "8 kB", "1,5 MB". A binary "990.0 KB" disagreed with the
 * size the system reports for the same file.
 */
fun formatBytes(size: ULong, decimalSeparator: Char = platformDecimalSeparator()): String {
	if (size < 1000UL) return "$size B"
	val units = listOf("kB", "MB", "GB", "TB", "PB")
	var scaled = size.toDouble() / 1000.0
	var unitIndex = 0
	while (unitIndex < units.lastIndex && (if (scaled < 10.0) (scaled * 10).roundToInt() / 10.0 else scaled.roundToInt().toDouble()) >= 1000.0) {
		scaled /= 1000.0
		unitIndex += 1
	}
	val text = if (scaled < 10.0) {
		val tenths = (scaled * 10).roundToInt()
		if (tenths % 10 == 0) "${tenths / 10}" else "${tenths / 10}$decimalSeparator${tenths % 10}"
	} else {
		"${scaled.roundToInt()}"
	}
	return "$text ${units[unitIndex]}"
}

internal expect fun platformDecimalSeparator(): Char

private val progressPhases = setOf(
	"import", "ticket", "access", "transfer", "download", "export",
	"lifecycle", "network", "handshake", "error",
)

private val progressKinds = setOf(
	"started", "copy-progress", "copy-done", "outboard-progress", "done",
	"created", "progress", "completed", "aborted", "failed",
	"connecting", "connected", "found-collection",
	"cancelled", "share-stopped",
)

private fun CoreEventModel.endsVisibleProgress(): Boolean =
	kind in terminalProgressKinds ||
		(phase == "ticket" && kind == "created")

private val terminalProgressKinds = setOf(
	"done", "completed", "aborted", "failed", "cancelled", "share-stopped",
)

private val activeTransferStatuses = setOf(
	TransferStatus.Importing,
	TransferStatus.Sharing,
	TransferStatus.Receiving,
)

private fun humanProgressLabel(event: CoreEventModel): StringResource = when {
	event.phase == "import" && event.kind == "copy-progress" -> Res.string.progress_preparing
	event.phase == "import" && event.kind == "outboard-progress" -> Res.string.progress_preparing
	event.phase == "import" && event.kind == "started" -> Res.string.progress_preparing
	event.phase == "import" && event.kind == "done" -> Res.string.progress_ready
	event.phase == "ticket" && event.kind == "created" -> Res.string.progress_share_ready
	event.phase == "network" && event.kind == "connecting" -> Res.string.progress_connecting
	event.phase == "network" && event.kind == "connected" -> Res.string.progress_connected
	event.phase == "handshake" -> Res.string.progress_requesting_access
	event.phase == "download" && event.kind == "found-collection" -> Res.string.progress_getting_ready
	event.phase == "download" && event.kind == "progress" -> Res.string.progress_downloading
	event.phase == "export" && event.kind == "progress" -> Res.string.progress_saving
	event.phase == "transfer" && event.kind == "progress" -> Res.string.progress_sending
	event.phase == "transfer" && event.kind == "started" -> Res.string.progress_connected
	event.phase == "transfer" && event.kind == "completed" -> Res.string.progress_completed
	event.phase == "lifecycle" && event.kind == "done" -> Res.string.progress_completed
	event.phase == "lifecycle" && event.kind == "cancelled" -> Res.string.progress_cancelled
	event.kind == "failed" -> Res.string.progress_failed
	// Never dump raw phase/kind tokens into the UI.
	else -> Res.string.progress_working
}

private fun progressDetail(event: CoreEventModel): String? {
	val fileName = findString(event.dataJson, "file_name")
	val current = findNumber(event.dataJson, "current_file_index")?.toLong()
	val totalFiles = findNumber(event.dataJson, "total_files")?.toLong()
	return when {
		fileName != null && current != null && totalFiles != null && totalFiles > 0 ->
			"$fileName (${current + 1}/$totalFiles)"
		fileName != null -> fileName
		else -> null
	}
}

internal fun parseProgress(json: String, sizeHint: Double? = null): Float? {
	val transferred = findNumber(json, "exported")
		?: findNumber(json, "downloaded")
		?: findNumber(json, "offset")
		?: findNumber(json, "end_offset")
		?: findNumber(json, "transferred")
		?: findNumber(json, "written")
	val total = findNumber(json, "file_size")
		?: findNumber(json, "total_size")
		?: findNumber(json, "size")
		?: findNumber(json, "total")
		?: sizeHint
	if (transferred == null || total == null || total <= 0.0) return null
	return (transferred / total).toFloat().coerceIn(0f, 1f)
}

private fun findKnownSize(events: List<CoreEventModel>, transferId: ULong): Double? {
	for (event in events) {
		if (event.transferId != transferId) continue
		findNumber(event.dataJson, "size")?.takeIf { it > 0 }?.let { return it }
		findNumber(event.dataJson, "total_size")?.takeIf { it > 0 }?.let { return it }
		findNumber(event.dataJson, "file_size")?.takeIf { it > 0 }?.let { return it }
	}
	return null
}

private fun findNumber(json: String, key: String): Double? {
	val marker = "\"$key\":"
	val start = json.indexOf(marker)
	if (start < 0) return null
	val valueStart = start + marker.length
	val raw = json.substring(valueStart).trimStart()
	// Skip JSON null so endpoint_id:null does not parse as a number key neighbor.
	if (raw.startsWith("null")) return null
	val valueEnd = json.indexOfAny(charArrayOf(',', '}', ']'), valueStart).takeIf { it >= 0 } ?: json.length
	return json.substring(valueStart, valueEnd).trim().trim('"').toDoubleOrNull()
}

private fun findString(json: String, key: String): String? {
	val marker = "\"$key\":"
	val start = json.indexOf(marker)
	if (start < 0) return null
	val after = json.substring(start + marker.length).trimStart()
	if (after.startsWith("null")) return null
	if (!after.startsWith('"')) return null
	val end = after.indexOf('"', 1)
	if (end <= 1) return null
	return after.substring(1, end)
}
