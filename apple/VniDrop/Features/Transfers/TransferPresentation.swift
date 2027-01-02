import SFSafeSymbols
import SwiftUI

/// What a transfer row, the bottom accessory and the Mac list show for one
/// transfer: its status line, live fraction and whether it failed.
struct TransferPresentation: Equatable {
	let title: String
	/// Status words without the percent, e.g. "Sending to 2" or "Received from Pixel 9".
	let status: String
	/// Set while bytes move; drives the bar, the ring and the trailing percent.
	let fraction: Double?
	let isFailure: Bool
	/// Work is underway (preparing, a receiver downloading, receiving), so the row shows
	/// a bar; a share waiting for receivers is active but idle.
	let isLive: Bool

	var percentText: String? {
		fraction.map { L10n.Format.percent(percent: Int(($0 * 100).rounded(.down))) }
	}

	/// The status with the percent appended, as rows on iOS show it.
	var statusWithPercent: String {
		guard let percentText else { return status }
		return L10n.Format.separatedPair(first: status, second: percentText)
	}
}

@MainActor
enum TransferPresenter {
	static func present(
		_ transfer: Transfer,
		sendModel: SendModel,
		receiveModel: ReceiveModel,
		savedDevices: [SavedDeviceModel]
	) -> TransferPresentation {
		switch transfer.direction {
		case .send: return send(transfer, model: sendModel)
		case .receive: return receive(transfer, model: receiveModel, savedDevices: savedDevices)
		}
	}

	private static func send(_ transfer: Transfer, model: SendModel) -> TransferPresentation {
		let receivers = model.receiversByTransfer[transfer.transferId] ?? []
		let progress = model.listProgress(for: transfer)
		let status: String
		switch transfer.status {
		case .importing:
			status = progress.map { $0.label ?? String(localized: $0.labelKey) } ?? statusLabel(.importing)
		case .sharing:
			let downloading = model.downloadingReceivers(of: transfer).count
			status = downloading > 0
				? L10n.Progress.sendingToCount(count: downloading)
				: String(localized: L10n.Progress.shareReady)
		case .done, .stopped, .cancelled:
			status = sentTo(receivers) ?? statusLabel(transfer.status)
		case .failed:
			status = String(localized: L10n.Status.interrupted)
		case .receiving:
			status = statusLabel(transfer.status)
		}
		return TransferPresentation(
			title: transfer.displayName,
			status: status,
			fraction: progress?.progress,
			isFailure: transfer.status == .failed,
			isLive: transfer.status == .importing || progress != nil
		)
	}

	private static func receive(_ transfer: Transfer, model: ReceiveModel, savedDevices: [SavedDeviceModel]) -> TransferPresentation {
		let progress = transfer.status == .receiving
			? progressForTransfer(events: model.coreState.events, transferId: transfer.transferId)
			: nil
		let status: String
		switch transfer.status {
		case .receiving:
			status = String(localized: progress?.labelKey ?? L10n.Progress.receiving)
		case .done:
			status = senderName(transfer, model: model, savedDevices: savedDevices)
				.map { L10n.Transfer.receivedFrom(device: $0) } ?? String(localized: L10n.Status.received)
		case .failed:
			status = String(localized: L10n.Status.interrupted)
		case .importing, .sharing, .cancelled, .stopped:
			status = statusLabel(transfer.status)
		}
		return TransferPresentation(
			title: transfer.transferName ?? String(localized: L10n.Receive.unknownTransfer),
			status: status,
			fraction: progress?.progress,
			isFailure: transfer.status == .failed,
			isLive: transfer.status == .receiving
		)
	}

	private static func sentTo(_ receivers: [ReceiverRequestModel]) -> String? {
		let completed = receivers.filter { $0.status == .completed }
		switch completed.count {
		case 0: return nil
		case 1: return L10n.Transfer.sentTo(device: completed[0].displayName)
		default: return L10n.Transfer.sentToCount(count: completed.count)
		}
	}

	/// The running receive still holds its invitation's sender; finished ones are
	/// named only when the sender is a saved device.
	static func senderName(_ transfer: Transfer, model: ReceiveModel, savedDevices: [SavedDeviceModel]) -> String? {
		if model.state.activeReceiveTransferId == transfer.transferId,
		   let name = model.state.inspection?.metadata.senderName, !name.isEmpty {
			return name
		}
		guard let peerId = transfer.peerId else { return nil }
		return savedDevices.first { $0.endpointId == peerId }?.displayNameOrNil
	}

	/// What the sender's device is, from the same sources as its name.
	static func senderKind(
		_ transfer: Transfer, model: ReceiveModel, savedDevices: [SavedDeviceModel]
	) -> DeviceKindModel {
		if model.state.activeReceiveTransferId == transfer.transferId,
		   let kind = model.state.inspection?.metadata.senderKind, kind.platform != .unknown {
			return kind
		}
		guard let peerId = transfer.peerId else { return DeviceKindModel() }
		return savedDevices.first { $0.endpointId == peerId }?.remoteKind ?? DeviceKindModel()
	}
}

extension ReceiverRequestModel {
	var displayName: String {
		receiverName ?? receiverDeviceName ?? String(localized: L10n.Transfer.nearbyDevice)
	}
}

/// The kind of artwork a transfer without a thumbnail gets, from its name.
enum TransferGlyph: Equatable {
	case folder, pdf, archive, image, movie, document

	init(name: String?, fileCount: UInt64) {
		if fileCount > 1 {
			self = .folder
			return
		}
		switch (name.map { ($0 as NSString).pathExtension.lowercased() }) ?? "" {
		case "pdf": self = .pdf
		case "zip", "rar", "7z", "gz", "tar", "tgz", "xz", "bz2": self = .archive
		case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tiff", "bmp", "raw", "dng": self = .image
		case "mov", "mp4", "m4v", "avi", "mkv", "webm": self = .movie
		default: self = .document
		}
	}
}

/// A transfer's leading artwork: its thumbnail when one exists, otherwise a
/// file-type glyph, in a continuous rounded square.
struct TransferArtwork: View {
	let thumbnail: Data?
	let glyph: TransferGlyph
	let size: CGFloat
	let cornerRadius: CGFloat

	/// Only a photo or video fills the tile. A group's cover may be a page, and
	/// a page rendered mostly white filled the tile as an empty white square, so
	/// it sits whole on the tile like a single document.
	static func fillsTile(_ glyph: TransferGlyph) -> Bool {
		switch glyph {
		case .image, .movie: true
		case .folder, .pdf, .archive, .document: false
		}
	}

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
		Group {
			if let thumbnail, let image = PlatformImage.from(data: thumbnail) {
				if Self.fillsTile(glyph) {
					image.resizable().aspectRatio(contentMode: .fill)
				} else {
					// A page preview is mostly white: cropped to the square it vanishes
					// on a white row, so the whole page sits on the same tile as a glyph.
					ZStack {
						tileBackground
						image.resizable().scaledToFit()
							.overlay { Rectangle().strokeBorder(.separator, lineWidth: 0.5) }
							.padding(size * 0.12)
					}
				}
			} else {
				switch glyph {
				case .folder:
					Image(systemSymbol: .folderFill)
						.resizable().scaledToFit()
						.foregroundStyle(Color(red: 0.36, green: 0.66, blue: 0.98))
						.padding(size * 0.06)
				case .pdf:
					documentTile(badge: "PDF", badgeColor: Color(red: 0.85, green: 0.23, blue: 0.19))
				case .archive:
					documentTile(symbol: .docZipper)
				case .image:
					documentTile(symbol: .photo)
				case .movie:
					documentTile(symbol: .film)
				case .document:
					documentTile(symbol: .docText)
				}
			}
		}
		.frame(width: size, height: size)
		.clipShape(shape)
		.accessibilityHidden(true)
	}

	private var tileBackground: some View {
		RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
			.fill(.background.secondary)
			.overlay {
				RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
					.strokeBorder(.separator, lineWidth: 0.5)
			}
	}

	private func documentTile(symbol: SFSymbol? = nil, badge: String? = nil, badgeColor: Color = .clear) -> some View {
		ZStack {
			tileBackground
			if let symbol {
				Image(systemSymbol: symbol)
					.font(.system(size: size * 0.42, weight: .regular))
					.foregroundStyle(.secondary)
			}
			if let badge {
				Text(verbatim: badge)
					.font(.system(size: size * 0.2, weight: .heavy))
					.foregroundStyle(.white)
					.padding(.horizontal, size * 0.06)
					.background(badgeColor, in: RoundedRectangle(cornerRadius: 2))
					.offset(y: size * 0.1)
			}
		}
	}
}
