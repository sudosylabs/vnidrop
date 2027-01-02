import Foundation

/// The invitation's status line: who is receiving and who waits for you.
func invitationStatusLine(receivers: [ReceiverRequestModel], transfer: Transfer) -> String {
	if transfer.status == .importing { return String(localized: L10n.Status.preparing) }
	let receiving = receivers.filter { $0.status == .accepted }.count
	let waiting = receivers.filter { $0.status == .requested }.count
	switch (receiving, waiting) {
	case (0, 0):
		return receivers.isEmpty ? String(localized: L10n.Mac.waitingForOpen) : String(localized: L10n.Status.available)
	case (_, 0): return L10n.Mac.receivingCount(count: receiving)
	case (0, _): return L10n.Mac.waitingCount(count: waiting)
	default:
		return ListFormatter.localizedString(byJoining: [
			L10n.Mac.receivingCount(count: receiving), L10n.Mac.waitingCount(count: waiting),
		])
	}
}

/// “58.8 of 96.4 MB” and, once the rate settles, “About 20 seconds left”,
/// estimated from the average rate since `startedAt`.
func receiveProgressParts(
	total: UInt64, progress: TransferProgress?, startedAt: Date?, now: Date = .now
) -> (bytes: String, timeLeft: String?) {
	guard let fraction = progress?.progress, total > 0 else {
		return (String(localized: progress?.labelKey ?? L10n.Progress.connecting), nil)
	}
	let done = UInt64(Double(total) * fraction)
	let bytes = L10n.Saved.devicesTransferProgress(verified: formatBytes(done), total: formatBytes(total))
	guard let startedAt, fraction > 0.02, fraction < 1 else { return (bytes, nil) }
	let elapsed = now.timeIntervalSince(startedAt)
	let remaining = elapsed / fraction * (1 - fraction)
	let formatter = DateComponentsFormatter()
	formatter.unitsStyle = .full
	formatter.allowedUnits = remaining >= 60 ? [.hour, .minute] : [.second]
	formatter.maximumUnitCount = 1
	guard let time = formatter.string(from: max(1, remaining.rounded())) else { return (bytes, nil) }
	return (bytes, L10n.Mac.timeLeft(time: time))
}
