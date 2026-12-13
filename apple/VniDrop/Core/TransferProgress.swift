import Foundation

/// Window size classes, ported from `AppUiModels.kt`. Thresholds are in points,
/// matching the Compose dp thresholds.
enum WindowClass {
	case phone
	case tablet
	case desktop
}

func windowClassFor(width: Double) -> WindowClass {
	if width >= 920 { return .desktop }
	if width >= 600 { return .tablet }
	return .phone
}

/// A progress snapshot derived from core events. `label` is a localization key
/// resolved at the view layer.
struct TransferProgress: Equatable {
	let transferId: UInt64?
	let phase: EventPhase
	let kind: EventKind
	let labelKey: String.LocalizationValue
	let progress: Double?
	var detail: String? = nil
	/// Pre-resolved label that overrides `labelKey` when set (e.g. "Sending to 2",
	/// which needs a runtime count).
	var label: String? = nil
}

func statusLabelKey(_ status: TransferStatus) -> String.LocalizationValue {
	switch status {
	case .importing: return L10n.Status.preparing
	case .sharing: return L10n.Status.available
	case .receiving: return L10n.Status.receiving
	case .done: return L10n.Status.completed
	case .cancelled: return L10n.Status.cancelled
	case .stopped: return L10n.Status.stopped
	case .failed: return L10n.Status.failed
	}
}

/// Latest progress snapshot for a transfer. Events are newest-first. Only events
/// whose `phase` and `kind` map to known cases participate.
func progressForTransfer(events: [CoreEventModel], transferId: UInt64) -> TransferProgress? {
	let relevant = events.filter { event in
		event.transferId == transferId && event.eventPhase != nil && event.eventKind != nil
	}
	guard let latest = relevant.first, let phase = latest.eventPhase, let kind = latest.eventKind else { return nil }
	let sizeHint = findKnownSize(events: events, transferId: transferId)
	return TransferProgress(
		transferId: transferId,
		phase: phase,
		kind: kind,
		labelKey: humanProgressLabel(phase: phase, kind: kind),
		progress: parseProgress(latest.dataJson, sizeHint: sizeHint),
		detail: progressDetail(latest)
	)
}

/// Whether a receive is still waiting for the sender to allow it: the newest
/// event is the request, with no grant or download after it.
func isAwaitingSenderApproval(events: [CoreEventModel], transferId: UInt64) -> Bool {
	progressForTransfer(events: events, transferId: transferId)?.kind == .approvalRequesting
}

/// Live byte progress for one receiver on an outgoing share.
func progressForReceiver(
	events: [CoreEventModel],
	transferId: UInt64,
	remoteEndpointId: String,
	totalSizeHint: UInt64? = nil
) -> TransferProgress? {
	if remoteEndpointId.isEmpty { return nil }
	let connectionIds = connectionIdsForEndpoint(events: events, remoteEndpointId: remoteEndpointId)
	let receiverKinds: Set<EventKind> = [.started, .progress, .completed, .aborted]
	let transferEvents = events.filter { event in
		event.transferId == transferId
			&& event.eventDirection == .send
			&& event.eventPhase == .transfer
			&& (event.eventKind.map(receiverKinds.contains) ?? false)
			&& eventBelongsToReceiver(event, remoteEndpointId: remoteEndpointId, connectionIds: connectionIds)
	}
	guard let latest = transferEvents.first, let latestKind = latest.eventKind else { return nil }
	if latestKind == .aborted {
		return TransferProgress(
			transferId: transferId, phase: .transfer, kind: .aborted,
			labelKey: L10n.Progress.interrupted, progress: nil, detail: nil
		)
	}
	let sent = aggregateReceiverProgress(events: transferEvents, totalSizeHint: totalSizeHint)
	if latestKind == .completed, sent.finished {
		return TransferProgress(
			transferId: transferId, phase: .transfer, kind: .completed,
			labelKey: L10n.Progress.completed, progress: 1, detail: nil
		)
	}
	return TransferProgress(
		transferId: transferId, phase: .transfer, kind: latestKind == .completed ? .progress : latestKind,
		labelKey: L10n.Progress.sending, progress: sent.fraction, detail: progressDetail(latest)
	)
}

/// The one size format, as Finder shows it: decimal units in the reader's
/// locale, so a list, an inspector and Settings never disagree on a file.
func formatBytes(_ size: UInt64, locale: Locale = .autoupdatingCurrent) -> String {
	Int64(clamping: size).formatted(.byteCount(style: .file, spellsOutZero: false).locale(locale))
}

// MARK: - Internals (ported literally from AppUiModels.kt)

private func humanProgressLabel(phase: EventPhase, kind: EventKind) -> String.LocalizationValue {
	switch (phase, kind) {
	case (.importing, .copyProgress), (.importing, .outboardProgress), (.importing, .started):
		return L10n.Progress.preparing
	case (.importing, .done): return L10n.Progress.ready
	case (.ticket, .created): return L10n.Progress.shareReady
	case (.network, .connecting): return L10n.Progress.connecting
	case (.network, .connected): return L10n.Progress.connected
	case (.download, .foundCollection): return L10n.Progress.gettingReady
	case (.download, .progress): return L10n.Progress.downloading
	case (.export, .progress): return L10n.Progress.saving
	case (.transfer, .progress): return L10n.Progress.sending
	case (.transfer, .started): return L10n.Progress.connected
	case (.transfer, .completed): return L10n.Progress.completed
	case (.lifecycle, .done): return L10n.Progress.completed
	case (.lifecycle, .cancelled): return L10n.Progress.cancelled
	default:
		if phase == .handshake { return L10n.Progress.requestingAccess }
		if kind == .failed { return L10n.Progress.failed }
		return L10n.Progress.working
	}
}

private func progressDetail(_ event: CoreEventModel) -> String? {
	let fileName = findString(event.dataJson, key: "file_name")
	let current = findNumber(event.dataJson, key: "current_file_index").map { Int64($0) }
	let totalFiles = findNumber(event.dataJson, key: "total_files").map { Int64($0) }
	if let fileName, let current, let totalFiles, totalFiles > 0 {
		return "\(fileName) (\(current + 1)/\(totalFiles))"
	}
	return fileName
}

func parseProgress(_ json: String, sizeHint: Double? = nil) -> Double? {
	let transferred = findNumber(json, key: "exported")
		?? findNumber(json, key: "downloaded")
		?? findNumber(json, key: "offset")
		?? findNumber(json, key: "end_offset")
		?? findNumber(json, key: "transferred")
		?? findNumber(json, key: "written")
	let total = findNumber(json, key: "file_size")
		?? findNumber(json, key: "total_size")
		?? findNumber(json, key: "size")
		?? findNumber(json, key: "total")
		?? sizeHint
	guard let transferred, let total, total > 0 else { return nil }
	return min(1, max(0, transferred / total))
}

private func findKnownSize(events: [CoreEventModel], transferId: UInt64) -> Double? {
	for event in events where event.transferId == transferId {
		if let s = findNumber(event.dataJson, key: "size"), s > 0 { return s }
		if let s = findNumber(event.dataJson, key: "total_size"), s > 0 { return s }
		if let s = findNumber(event.dataJson, key: "file_size"), s > 0 { return s }
	}
	return nil
}

private final class BlobState {
	var size: Double?
	var offset: Double = 0
	var completed = false
}

private final class RequestState {
	let isProbe: Bool
	/// Progress events carry no blob index: they belong to the blob started last.
	var current: String?
	var completed = false
	init(isProbe: Bool) { self.isProbe = isProbe }
}

/// Bytes sent to one receiver. Every receive connection opens with a size probe
/// (`get_hash_seq_and_sizes` in `runtime/receive.rs`) that reads each blob's last chunk,
/// so its offsets reach the blob size without the bytes moving; only the requests after
/// it carry the download. A blob keeps its furthest offset across reconnects, because
/// the receiver keeps verified chunks and resumes.
private func aggregateReceiverProgress(
	events: [CoreEventModel],
	totalSizeHint: UInt64?
) -> (fraction: Double?, finished: Bool) {
	var requests = [String: RequestState]()
	var probedConnections = Set<String>()
	var blobs = [String: BlobState]()
	var connectionScopedOffset: Double?
	var connectionScopedSize: Double?

	for event in events.reversed() {
		let requestId = findNumber(event.dataJson, key: "request_id").map { String(Int64($0)) }
			?? findString(event.dataJson, key: "request_id")
		let size = findNumber(event.dataJson, key: "size")
		let endOffset = findNumber(event.dataJson, key: "end_offset")
			?? findNumber(event.dataJson, key: "offset")
			?? findNumber(event.dataJson, key: "transferred")

		guard let requestId else {
			if let size, size > 0 { connectionScopedSize = size }
			if let endOffset { connectionScopedOffset = endOffset }
			continue
		}
		let connection = findNumber(event.dataJson, key: "connection_id").map { String(Int64($0)) }
			?? findString(event.dataJson, key: "connection_id") ?? ""
		let key = "\(connection)/\(requestId)"
		let request: RequestState
		if let existing = requests[key] {
			request = existing
		} else {
			request = RequestState(isProbe: probedConnections.insert(connection).inserted)
			requests[key] = request
		}
		if request.isProbe { continue }
		switch event.eventKind {
		case .started:
			// Blobs stream one after another, so the next start ends the previous one.
			if let previous = request.current { blobs[previous]?.completed = true }
			let index = findNumber(event.dataJson, key: "index").map { String(Int64($0)) } ?? "0"
			let blob = blobs[index] ?? BlobState()
			blobs[index] = blob
			if let size, size > 0 { blob.size = size }
			request.current = index
		case .progress:
			if let endOffset, let current = request.current, let blob = blobs[current] {
				blob.offset = max(blob.offset, endOffset)
			}
		case .completed:
			request.completed = true
			if let current = request.current { blobs[current]?.completed = true }
		default:
			break
		}
	}

	let finished = requests.values.contains { !$0.isProbe && $0.completed }
	if !requests.isEmpty {
		if blobs.isEmpty { return (nil, finished) }
		let transferred = blobs.values.reduce(0.0) { sum, blob in
			sum + (blob.completed ? (blob.size ?? blob.offset) : min(blob.offset, blob.size ?? .infinity))
		}
		let observedSize = blobs.values.compactMap { $0.size }.reduce(0, +)
		let total = totalSizeHint.map { Double($0) }.flatMap { $0 > 0 ? $0 : nil }
			?? (observedSize > 0 ? observedSize : nil)
		guard let total, total > 0 else { return (nil, finished) }
		// Collection metadata rides along with the files, so only a finished request reads as whole.
		let fraction = min(1, max(0, transferred / total))
		return (finished ? fraction : min(fraction, 0.99), finished)
	}

	let total = totalSizeHint.map { Double($0) }.flatMap { $0 > 0 ? $0 : nil }
		?? connectionScopedSize.flatMap { $0 > 0 ? $0 : nil }
	guard let transferred = connectionScopedOffset, let total, total > 0 else { return (nil, false) }
	return (min(1, max(0, transferred / total)), false)
}

private func connectionIdsForEndpoint(events: [CoreEventModel], remoteEndpointId: String) -> Set<String> {
	var ids = Set<String>()
	for event in events {
		guard let endpoint = findString(event.dataJson, key: "endpoint_id"), endpoint == remoteEndpointId else { continue }
		if let n = findNumber(event.dataJson, key: "connection_id") { ids.insert(String(Int64(n))) }
		if let s = findString(event.dataJson, key: "connection_id") { ids.insert(s) }
	}
	return ids
}

private func eventBelongsToReceiver(_ event: CoreEventModel, remoteEndpointId: String, connectionIds: Set<String>) -> Bool {
	if let endpoint = findString(event.dataJson, key: "endpoint_id") {
		return endpoint == remoteEndpointId
	}
	let connectionId = findNumber(event.dataJson, key: "connection_id").map { String(Int64($0)) }
		?? findString(event.dataJson, key: "connection_id")
	guard let connectionId else { return false }
	return connectionIds.contains(connectionId)
}

// Lightweight JSON scraping, ported from AppUiModels.kt (matches core event shapes).
func findNumber(_ json: String, key: String) -> Double? {
	let marker = "\"\(key)\":"
	guard let range = json.range(of: marker) else { return nil }
	let after = json[range.upperBound...].drop { $0 == " " }
	if after.hasPrefix("null") { return nil }
	let terminators: Set<Character> = [",", "}", "]"]
	var value = ""
	for ch in json[range.upperBound...] {
		if terminators.contains(ch) { break }
		value.append(ch)
	}
	let trimmed = value.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
	return Double(trimmed)
}

func findString(_ json: String, key: String) -> String? {
	let marker = "\"\(key)\":"
	guard let range = json.range(of: marker) else { return nil }
	let after = json[range.upperBound...].drop { $0 == " " }
	if after.hasPrefix("null") { return nil }
	guard after.hasPrefix("\"") else { return nil }
	let content = after.dropFirst()
	guard let endIdx = content.firstIndex(of: "\"") else { return nil }
	if content.startIndex == endIdx { return nil }
	return String(content[content.startIndex..<endIdx])
}
