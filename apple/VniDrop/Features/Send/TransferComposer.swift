import SwiftUI
import SFSafeSymbols
#if os(iOS)
/// One picked file in a composer form, shared with the send-to-device sheet.
struct SelectedFileRow: View {
	let file: PickedShareFile
	let canRemove: Bool
	let onRemove: () -> Void

	var body: some View {
		HStack(spacing: 12) {
			TransferArtwork(
				thumbnail: file.thumbnailData,
				glyph: file.isDirectory ? .folder : TransferGlyph(name: file.displayName, fileCount: 1),
				size: 40,
				cornerRadius: 7
			)
			VStack(alignment: .leading, spacing: 2) {
				Text(file.displayName)
					.lineLimit(1)
					.truncationMode(.middle)
				Text(subtitle)
					.font(.subheadline)
					.foregroundStyle(.secondary)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			// The list starts the divider at a row's first text, which for a PDF
			// tile is its badge; pin it to the file name instead.
			.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
			if canRemove {
				// Not destructive: it only drops the file from this draft, and the
				// destructive role would tint the grey symbol red.
				Button(action: onRemove) {
					Image(systemSymbol: .xmarkCircleFill)
						.font(.title3)
						// A plain `.tertiary` would derive from the app tint and turn lilac.
						.foregroundStyle(Color(.tertiaryLabel))
				}
				.buttonStyle(.borderless)
				.accessibilityLabel(Text(String(localized: L10n.Button.removeFile)))
			}
		}
		.transition(.opacity.combined(with: .scale(scale: 0.96)))
	}

	private var subtitle: String {
		if file.isDirectory { return String(localized: L10n.Send.folderLabel) }
		if let size = file.sizeBytes { return formatBytes(size) }
		return String(localized: L10n.Send.fileSizeUnknown)
	}
}
#endif
