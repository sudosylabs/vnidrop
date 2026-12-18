#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI

/// A saved device: Send Files… is the one action; Rename, Forget and Block
/// sit in the toolbar’s More menu.
struct MacDeviceView: View {
	@ObservedObject var model: SavedDevicesModel
	let peerId: String

	@State private var request: MacDeviceRequest?

	private var device: SavedDeviceModel? { model.state.device(peerId) }
	private var transfers: [SavedDeviceTransferItem] { model.state.transfers(for: peerId) }
	private var busy: Bool { model.state.busyPeerIds.contains(peerId) }

	var body: some View {
		if let device {
			ScrollView {
				VStack(alignment: .leading, spacing: MacMetrics.groupSpacing) {
					VStack(spacing: 6) {
						Image(systemSymbol: device.remoteKind.symbol)
							.font(.system(size: 40, weight: .light))
							.foregroundStyle(.secondary)
							.padding(.bottom, 4)
						Text(device.displayName).font(.system(size: 17, weight: .semibold))
						if let meta = metaLine(device) {
							Text(meta).font(.caption).foregroundStyle(.secondary)
						}
						Button(String(localized: L10n.Button.sendFilesEllipsis)) {
							model.beginSend(to: peerId)
							model.selectSendFiles()
						}
						.prominentButtonStyle()
						.controlSize(.large)
						.keyboardShortcut(.defaultAction)
						.disabled(busy)
						.padding(.top, 12)
					}
					.frame(maxWidth: .infinity)
					.padding(.top, 12)
					VStack(alignment: .leading, spacing: 8) {
						MacGroup {
							HStack(spacing: 10) {
								VStack(alignment: .leading, spacing: 1) {
									Text(String(localized: L10n.Device.idLabel))
									Text(device.endpointId)
										.font(.system(size: 12, design: .monospaced))
										.foregroundStyle(.secondary)
										// Wraps rather than truncates: the ID is compared by eye.
										.fixedSize(horizontal: false, vertical: true)
										.textSelection(.enabled)
								}
								.frame(maxWidth: .infinity, alignment: .leading)
								MacCopyButton(value: device.endpointId)
							}
							.macRow()
						}
						Text(String(localized: L10n.Mac.savedDeviceNote))
							.font(.caption)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
							.padding(.horizontal, 2)
					}
					if !transfers.isEmpty {
						MacGroup(header: String(localized: L10n.Saved.devicesTransfersTitle)) {
							ForEach(transfers) { transfer in
								MacDirectTransferRow(model: model, transfer: transfer)
							}
						}
						.motionTransition()
					}
				}
				.motionChange(value: transfers)
				.padding(.horizontal, MacMetrics.margin)
				.padding(.top, 14)
				.padding(.bottom, MacMetrics.margin)
			}
			.scrollBounceBehavior(.basedOnSize)
			.toolbar {
				ToolbarItem(placement: .primaryAction) {
					Menu {
						Button(String(localized: L10n.Mac.renameEllipsis)) { model.openLabelEditor(peerId) }
						Button(String(localized: L10n.Mac.forgetEllipsis)) { request = MacDeviceRequest(peerId: peerId, kind: .forget) }
						Button(String(localized: L10n.Mac.blockEllipsis), role: .destructive) { request = MacDeviceRequest(peerId: peerId, kind: .block) }
					} label: {
						Label(String(localized: L10n.Button.moreActions), systemSymbol: .ellipsis)
					}
					.menuIndicator(.hidden)
					.disabled(busy)
				}
			}
			.macDeviceConfirmations(model: model, request: $request)
		}
	}

	private func metaLine(_ device: SavedDeviceModel) -> String? {
		let parts = [device.remotePlatform.displayName, device.lastSeenText()].compactMap { $0 }
		switch parts.count {
		case 2: return L10n.Format.separatedPair(first: parts[0], second: parts[1])
		case 1: return parts[0]
		default: return nil
		}
	}
}

/// A direct transfer with this device and the one action it allows now.
private struct MacDirectTransferRow: View {
	@ObservedObject var model: SavedDevicesModel
	let transfer: SavedDeviceTransferItem

	/// Shows that something is running for this transfer; which buttons work is `canUse`.
	private var inProgress: Bool {
		model.state.busyTransferIds.contains(transfer.id) || model.state.pullingTransferIds.contains(transfer.id)
	}

	private var isReceived: Bool { transfer.direction == .incoming && transfer.state == .completed }

	var body: some View {
		HStack(spacing: 10) {
			// A fixed size: the row's small control size would shrink a plain image.
			MacDeviceSymbol(symbol: transfer.direction == .outgoing ? .arrowUpCircle : .arrowDownCircle)
			MacTitleSubtitle(title: transfer.transferName, subtitle: model.statusLine(for: transfer))
			// Shown while connecting or transferring, and kept on an interrupted transfer.
			if let fraction = transfer.progressFraction {
				MacProgressBar(fraction: fraction).frame(width: 80)
			}
			ForEach(transfer.availableActions.filter { $0 != .delete }, id: \.self) { action in
				switch action {
				case .receive:
					Button(String(localized: L10n.Button.receive)) { model.receiveTargetedTransfer(transfer.id) }
						.disabled(!model.state.canUse(.receive, on: transfer))
				case .resume:
					Button(String(localized: L10n.Saved.devicesTransferResume)) { model.resumeTargetedTransfer(transfer.id) }
						.disabled(!model.state.canUse(.resume, on: transfer))
				case .cancel:
					Button(String(localized: L10n.Button.cancel)) { model.cancelTargetedTransfer(transfer.id) }
						.disabled(!model.state.canUse(.cancel, on: transfer))
				case .delete:
					EmptyView()
				}
			}
			if isReceived {
				Button(String(localized: L10n.Apple.showInFinder)) { model.showReceivedTransfer(transfer.id) }
			}
			if transfer.availableActions.contains(.delete) {
				Button { model.deleteTargetedTransfer(transfer.id) } label: {
					Image(systemSymbol: .trash)
				}
				.buttonStyle(.borderless)
				.foregroundStyle(.secondary)
				.help(String(localized: L10n.Macos.actionDelete))
				.accessibilityLabel(String(localized: L10n.Macos.actionDelete))
				.disabled(!model.state.canUse(.delete, on: transfer))
			}
			if inProgress, transfer.progressFraction == nil {
				ProgressView().controlSize(.small)
			}
		}
		.controlSize(.small)
		.macRow()
		.contextMenu {
			if isReceived {
				Button(String(localized: L10n.Apple.showInFinder)) { model.showReceivedTransfer(transfer.id) }
			}
			if model.state.canUse(.delete, on: transfer) {
				Button(String(localized: L10n.Macos.actionDelete), role: .destructive) {
					model.deleteTargetedTransfer(transfer.id)
				}
			}
		}
	}
}

/// Send to a saved device: the files, then Send. The device still asks its
/// owner before anything arrives.
struct MacDeviceSendView: View {
	@ObservedObject var model: SavedDevicesModel
	let peerId: String

	private var files: [PickedShareFile] { model.state.sendFiles }
	private var totalSize: UInt64 { files.compactMap(\.sizeBytes).reduce(0, +) }

	var body: some View {
		VStack(spacing: 0) {
			ScrollView {
				VStack(alignment: .leading, spacing: MacMetrics.groupSpacing) {
					if files.isEmpty {
						MacEmptyBlock(
							symbol: .docOnDoc,
							title: String(localized: L10n.Button.sendFilesEllipsis),
							message: String(localized: L10n.Mac.savedDeviceNote)
						)
					} else {
						MacFileSummary(
							thumbnail: files.compactMap(\.thumbnailData).first,
							fileName: files.first?.displayName,
							isMultiple: files.count > 1,
							isFolder: files.count == 1 && files[0].isDirectory,
							title: model.state.sendTransferName,
							subtitle: totalSize > 0
								? "\(L10n.Mac.itemCount(count: files.count)), \(formatBytes(totalSize))"
								: L10n.Mac.itemCount(count: files.count)
						)
						MacGroup {
							ForEach(files) { file in
								HStack(spacing: 10) {
									MacTransferIcon(thumbnail: file.thumbnailData, fileName: file.displayName, isFolder: file.isDirectory)
									Text(file.displayName).lineLimit(1).truncationMode(.middle)
										.frame(maxWidth: .infinity, alignment: .leading)
									if let size = file.sizeBytes {
										Text(formatBytes(size)).font(.caption).foregroundStyle(.secondary)
									}
								}
								.macRow()
								.contextMenu {
									Button(String(localized: L10n.Macos.actionRemove)) { model.removeSendFile(file.value) }
								}
							}
						}
					}
				}
				.padding(.horizontal, MacMetrics.margin)
				.padding(.top, 14)
			}
			.scrollBounceBehavior(.basedOnSize)
			MacFooter {
				Button(String(localized: L10n.Mac.addFiles), action: model.selectSendFiles)
					.disabled(model.state.isCreatingSend || files.first?.isDirectory == true)
			} trailing: {
				Button(String(localized: L10n.Button.cancel)) {
					model.closeSend()
				}
				.keyboardShortcut(.cancelAction)
				Button(String(localized: L10n.Send.title), action: model.createTargetedTransfer)
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
					.disabled(!model.state.canCreateTargetedTransfer)
			}
		}
	}
}
#endif
