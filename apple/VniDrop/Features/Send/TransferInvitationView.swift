import SwiftUI
import SFSafeSymbols

/// The invitation for an outgoing transfer: its QR code, then Share and Save.
/// A pass-style sheet on iOS; on macOS a popover from Invite, or a sheet from the
/// list's context menu.
struct TransferInvitationView: View {
	@ObservedObject var model: SendModel
	let transfer: Transfer
	/// Shows a Done button that calls this; nil inside a popover.
	let onDone: (() -> Void)?

	@State private var actions: TransferShareActions = makePlatformShareActions()

	var body: some View {
		#if os(iOS)
		NavigationStack {
			ScrollView { card.padding(20) }
				.navigationTitle(Text(String(localized: L10n.Invite.title)))
				.navigationBarTitleDisplayMode(.inline)
				.toolbar {
					if let onDone {
						ToolbarItem(placement: .confirmationAction) {
							Button(String(localized: L10n.Common.done), action: onDone)
						}
					}
				}
		}
		#else
		MacSheet(title: String(localized: L10n.Invite.title), width: 340) {
			EmptyView()
		} content: {
			card.padding(.horizontal, 20)
		} actions: {
			if let onDone {
				Button(String(localized: L10n.Common.done), action: onDone)
					.keyboardShortcut(.defaultAction)
			}
		}
		#endif
	}

	@ViewBuilder
	private var card: some View {
		VStack(spacing: 14) {
			switch transfer.invitationPresentation {
			case .ready(let ticket):
				let qrImage = QRCode.generate(from: ticket)
				qrCard(image: qrImage)
				if qrImage != nil {
					Text(String(localized: L10n.Transfer.scanQr))
						.font(VniType.rowDetail)
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
				}
				DashedDivider()
				summary
				buttons(ticket: ticket)
				Text(String(localized: L10n.Apple.inviteShareHint))
					.font(VniType.rowDetail)
					.foregroundStyle(.secondary)
					.multilineTextAlignment(.center)
			case .preparing:
				ProgressView()
				Text(String(localized: L10n.Transfer.eventPreparing)).foregroundStyle(.secondary)
			case .unavailable:
				Text(String(localized: transfer.status == .failed ? L10n.Transfer.eventFailed : L10n.Transfer.eventStopped))
					.foregroundStyle(.secondary)
			}
		}
		.frame(maxWidth: .infinity)
	}

	private var summary: some View {
		VStack(spacing: 2) {
			Text(transfer.displayName)
				.font(VniType.rowTitle)
				.lineLimit(1)
			Text(transfer.detailsSummary)
				.font(VniType.rowDetail)
				.foregroundStyle(.secondary)
		}
	}

	private func buttons(ticket: String) -> some View {
		let name = transfer.transferName ?? ""
		#if os(iOS)
		let saveTitle = L10n.Apple.saveToFiles
		#else
		let saveTitle = L10n.Button.downloadInvitation
		#endif
		return VStack(spacing: 8) {
			Button {
				actions.shareInvitation(ticket: ticket, transferName: name) { model.onInvitationResult(.share, $0) }
			} label: {
				Label(String(localized: L10n.Button.nativeShare), systemSymbol: .squareAndArrowUp)
					.frame(maxWidth: .infinity)
			}
			.prominentButtonStyle()
			.disabled(!actions.canUseNativeShare)
			Button {
				actions.exportInvitation(ticket: ticket, transferName: name) { model.onInvitationResult(.export, $0) }
			} label: {
				Label(String(localized: saveTitle), systemSymbol: .arrowDownDoc)
					.frame(maxWidth: .infinity)
			}
			.buttonStyle(.bordered)
		}
		.controlSize(.large)
	}

	private func qrCard(image: Image?) -> some View {
		ZStack {
			if let image {
				image.interpolation(.none).resizable().scaledToFit().padding(12)
					.accessibilityLabel(Text(String(localized: L10n.Transfer.qrAccessibility)))
			} else {
				VStack(spacing: 10) {
					Image(systemSymbol: .qrcode)
						.font(.system(size: 36, weight: .medium))
					Text(String(localized: L10n.Transfer.qrUnavailable))
						.font(VniType.bodySmall)
						.multilineTextAlignment(.center)
				}
				.foregroundStyle(.black.opacity(0.72))
				.padding(22)
			}
		}
		.frame(width: 220, height: 220)
		// The QR stays dark-on-white in dark mode so every scanner can read it.
		.background(Color.white, in: RoundedRectangle(cornerRadius: 16))
	}
}

private struct DashedDivider: View {
	var body: some View {
		Line()
			.stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
			.foregroundStyle(.separator)
			.frame(height: 1)
	}

	private struct Line: Shape {
		func path(in rect: CGRect) -> Path {
			Path { path in
				path.move(to: CGPoint(x: rect.minX, y: rect.midY))
				path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
			}
		}
	}
}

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
