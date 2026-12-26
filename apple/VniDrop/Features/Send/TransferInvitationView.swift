import SwiftUI
import SFSafeSymbols

extension Transfer {
	/// When the transfer last changed; the core stores Unix milliseconds.
	var updatedDate: Date {
		Date(timeIntervalSince1970: TimeInterval(updatedAt) / 1000)
	}

	var displayName: String {
		transferName ?? String(localized: L10n.Send.newTransferTitle)
	}

	/// File count, size and who can receive it, as shown under a transfer's name.
	var detailsSummary: String {
		L10n.Format.separatedTriple(
			first: L10n.Transfer.fileCount(count: Int(fileCount)),
			second: formatBytes(totalSize),
			third: accessPolicyLabel(accessPolicy)
		)
	}
}
