#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI
import UniformTypeIdentifiers

/// The Mac transfers list, drawn as Finder's list view: Name, Status, Size and
/// Date, running transfers first. Size and Date give way to the inspector.
struct MacTransfersTable<RowMenu: View>: View {
	let transfers: [Transfer]
	let presentation: (Transfer) -> TransferPresentation
	@Binding var selection: String?
	let showsAllColumns: Bool
	let onOpen: (Transfer) -> Void
	let onStop: (Transfer) -> Void
	@ViewBuilder let rowMenu: (Transfer) -> RowMenu

	var body: some View {
		Table(of: Transfer.self, selection: $selection) {
			TableColumn(String(localized: L10n.Field.name)) { transfer in
				HStack(spacing: 6) {
					Image(nsImage: MacFileIcon.icon(for: transfer))
						.resizable()
						.frame(width: 16, height: 16)
					Text(presentation(transfer).title)
						.lineLimit(1)
						.truncationMode(.middle)
				}
			}
			.width(min: 160, ideal: 220)
			TableColumn(String(localized: L10n.Metadata.status)) { transfer in
				StatusCell(
					presentation: presentation(transfer),
					stopHelp: selection == transfer.id && transfer.status.isActive
						? String(localized: transfer.direction == .send ? L10n.Send.stopSharing : L10n.Button.cancel)
						: nil,
					onStop: { onStop(transfer) }
				)
			}
			.width(min: 160, ideal: 300)
			if showsAllColumns {
				TableColumn(String(localized: L10n.Metadata.size)) { transfer in
					Text(Int64(clamping: transfer.totalSize).formatted(.byteCount(style: .file)))
						.monospacedDigit()
						.foregroundStyle(.secondary)
						.frame(maxWidth: .infinity, alignment: .trailing)
				}
				.width(min: 64, ideal: 80, max: 110)
				TableColumn(String(localized: L10n.Macos.columnDate)) { transfer in
					Text(MacTransferDate.label(transfer.updatedDate))
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
				.width(min: 110, ideal: 150, max: 200)
			}
		} rows: {
			ForEach(transfers) { TableRow($0) }
		}
		.contextMenu(forSelectionType: String.self) { ids in
			if let id = ids.first, let transfer = transfers.first(where: { $0.id == id }) {
				rowMenu(transfer)
			}
		} primaryAction: { ids in
			if let id = ids.first, let transfer = transfers.first(where: { $0.id == id }) {
				onOpen(transfer)
			}
		}
		.animation(.snappy(duration: 0.25), value: transfers)
	}

}

/// Finder's Date Modified wording: "Today at 17:09", "Yesterday at 18:20", then
/// the full date.
enum MacTransferDate {
	static func label(_ date: Date) -> String { formatter.string(from: date) }

	private static let formatter: DateFormatter = {
		let formatter = DateFormatter()
		formatter.dateStyle = .medium
		formatter.timeStyle = .short
		formatter.doesRelativeDateFormatting = true
		return formatter
	}()
}

/// Status words, then the percent and a slim bar while bytes move. The selected
/// running transfer also offers a stop button, as Finder's copy rows do.
private struct StatusCell: View {
	let presentation: TransferPresentation
	/// Set on the selected running transfer: the stop button's tooltip.
	let stopHelp: String?
	let onStop: () -> Void

	var body: some View {
		HStack(spacing: 6) {
			if presentation.isFailure {
				Image(systemSymbol: .exclamationmarkTriangleFill)
					.imageScale(.small)
					.foregroundStyle(.orange)
			}
			Text(presentation.status)
				.lineLimit(1)
				.truncationMode(.tail)
				.layoutPriority(1)
			if let percent = presentation.percentText {
				Text(percent)
					.font(.callout.monospacedDigit())
					.foregroundStyle(.secondary)
					.contentTransition(.numericText())
			}
			if presentation.isLive {
				Group {
					if let value = presentation.fraction {
						ProgressView(value: value)
					} else {
						ProgressView().progressViewStyle(.linear)
					}
				}
				.controlSize(.mini)
				.frame(width: 56)
			}
			Spacer(minLength: 0)
			if let stopHelp {
				Button(action: onStop) {
					Image(systemSymbol: .xmarkCircleFill)
				}
				.buttonStyle(.borderless)
				.help(stopHelp)
				.accessibilityLabel(stopHelp)
			}
		}
		.animation(.smooth, value: presentation.fraction)
	}
}

/// Finder's own icons: a folder for a multi-file transfer, the file type's
/// document icon otherwise.
enum MacFileIcon {
	@MainActor
	static func icon(for transfer: Transfer) -> NSImage {
		NSWorkspace.shared.icon(for: contentType(name: transfer.transferName, fileCount: transfer.fileCount))
	}

	static func contentType(name: String?, fileCount: UInt64) -> UTType {
		if fileCount != 1 { return .folder }
		let ext = (name ?? "").split(separator: ".", omittingEmptySubsequences: false).count > 1
			? String((name ?? "").split(separator: ".").last ?? "")
			: ""
		return UTType(filenameExtension: ext) ?? .data
	}
}
#endif
