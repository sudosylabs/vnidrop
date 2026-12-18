import SFSafeSymbols
import SwiftUI

enum ReceiveMethodAvailability { case available, unavailable, hidden }

/// Invitation acquisition actions, ported from `ReceiveInvitationActions` (iosMain).
@MainActor
protocol ReceiveInvitationActions: AnyObject {
	var fileAvailability: ReceiveMethodAvailability { get }
	var qrAvailability: ReceiveMethodAvailability { get }

	func pickInvitation(onResult: @escaping (Result<String, Error>) -> Void)
	/// `onOpenFile` runs when the person leaves the scanner for the file picker.
	func scanQrCode(onOpenFile: @escaping () -> Void, onResult: @escaping (Result<String, Error>) -> Void)
	func cancel()
}

/// The receive sheet: the method chooser, then the invitation review, or what
/// went wrong and what to try.
struct ReceiveSheet: View {
	@ObservedObject var model: ReceiveModel
	let actions: ReceiveInvitationActions
	/// Opens the file picker; on macOS it is the only method in the chooser.
	let pickInvitation: () -> Void

	private var state: ReceiveState { model.state }
	private var isReviewing: Bool { state.failure == nil && !state.ticket.isEmpty }
	#if os(iOS)
	/// The chooser's measured height, so the sheet ends under its two rows
	/// instead of at half the screen; it follows Dynamic Type.
	@State private var methodsHeight: CGFloat?

	private var detents: Set<PresentationDetent> {
		guard state.ticket.isEmpty && state.failure == nil else { return [.large] }
		return [methodsHeight.map { .height($0) } ?? .medium]
	}
	#endif

	var body: some View {
		#if os(iOS)
		NavigationStack {
			content
				.navigationTitle(Text(String(localized: title)))
				.navigationBarTitleDisplayMode(.inline)
				.toolbar {
					ToolbarItem(placement: .cancellationAction) {
						Button(role: .cancel, action: model.dismissAcquisition) {
							Label(String(localized: L10n.Button.cancel), systemSymbol: .xmark)
						}
					}
				}
				.safeAreaInset(edge: .bottom) {
					if isReviewing {
						Button(action: model.receive) {
							Text(String(localized: L10n.Button.receiveFiles)).frame(maxWidth: .infinity)
						}
						.prominentButtonStyle()
						.buttonBorderShape(.capsule)
						.controlSize(.extraLarge)
						.disabled(!state.canReceive(coreInitialized: model.coreState.isInitialized))
						.padding(.horizontal, 16)
						.padding(.bottom, 8)
					}
				}
		}
		.presentationDetents(detents)
		#else
		if let failure = state.failure {
			failureView(failure)
		} else if state.ticket.isEmpty {
			MacSheet(
				title: String(localized: L10n.Nav.receive),
				message: String(localized: L10n.Macos.receiveMethodBody)
			) {
				MacSheetSymbol(symbol: .trayAndArrowDown)
			} content: {
				EmptyView()
			} actions: {
				Button(String(localized: L10n.Button.cancel), action: model.dismissAcquisition)
					.keyboardShortcut(.cancelAction)
				Button(String(localized: L10n.Button.openInvitationEllipsis), action: pickInvitation)
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
			}
		} else {
			MacSheet(title: reviewTitle, message: reviewSubline) {
				MacSheetSymbol(symbol: .arrowDownCircle)
			} content: {
				InvitationReview(model: model)
			} actions: {
				Button(String(localized: L10n.Button.cancel), action: model.dismissAcquisition)
					.keyboardShortcut(.cancelAction)
				Button(String(localized: L10n.Button.receiveFiles), action: model.receive)
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
					.disabled(!state.canReceive(coreInitialized: model.coreState.isInitialized))
			}
		}
		#endif
	}

	#if os(macOS)
	/// “Receive “Thesis figures”?” once the invitation is read.
	private var reviewTitle: String {
		guard let metadata = state.inspection?.metadata else { return String(localized: L10n.Receive.reviewTitle) }
		return L10n.Receive.reviewQuestion(transferName: metadata.transferName)
	}

	/// Who sent it and how much it is.
	private var reviewSubline: String? {
		guard let metadata = state.inspection?.metadata else { return nil }
		let size = L10n.Format.separatedPair(
			first: L10n.Transfer.fileCount(count: Int(metadata.fileCount)),
			second: formatBytes(metadata.totalSize))
		guard let sender = metadata.senderName, !sender.isEmpty else { return size }
		return L10n.Format.separatedPair(first: L10n.Saved.devicesTransferDirectionIncoming(device: sender), second: size)
	}
	#endif

	private func failureView(_ failure: ReceiveFailure) -> some View {
		ReceiveFailureView(
			failure: failure,
			onRetry: model.retryFailedReceive,
			onScanAgain: {
				model.chooseAnotherInvitation()
				actions.scanQrCode(onOpenFile: pickInvitation) { model.onInvitationResult(.qrCode, $0) }
			},
			onOpenAnother: {
				model.chooseAnotherInvitation()
				#if os(macOS)
				pickInvitation()
				#endif
			},
			onClose: model.dismissAcquisition
		)
	}

	private var title: String.LocalizationValue {
		state.ticket.isEmpty ? L10n.Nav.receive : L10n.Receive.reviewTitle
	}

	@ViewBuilder
	private var content: some View {
		if let failure = state.failure {
			failureView(failure)
		} else if state.ticket.isEmpty {
			methods
		} else {
			InvitationReview(model: model)
		}
	}

	private var methods: some View {
		Form {
			Section {
				if actions.qrAvailability != .hidden {
					MethodRow(
						icon: .qrcodeViewfinder, titleKey: L10n.Receive.methodScan,
						descKey: L10n.Receive.methodScanDescription, availability: actions.qrAvailability
					) { actions.scanQrCode(onOpenFile: pickInvitation) { model.onInvitationResult(.qrCode, $0) } }
				}
				MethodRow(
					icon: .doc, titleKey: L10n.Receive.methodFile,
					descKey: L10n.Receive.methodFileDescription, availability: actions.fileAvailability,
					action: pickInvitation
				)
			} header: {
				// The Mac has no camera flow, so its line names only the file.
				#if os(macOS)
				Text(String(localized: L10n.Macos.receiveMethodBody))
					.textCase(nil)
				#else
				// The sheet's message, so it reads as text rather than a heading.
				Text(String(localized: L10n.Receive.chooseMethodBody))
					.textCase(nil)
					.font(.subheadline)
					.fontWeight(.regular)
					.foregroundStyle(.secondary)
				#endif
			}
		}
		.formStyle(.grouped)
		#if os(macOS)
		.scrollDisabled(true)
		.fixedSize(horizontal: false, vertical: true)
		#else
		.onScrollGeometryChange(for: CGFloat.self) { geometry in
			// The bottom inset is the home indicator's, which the detent height already includes.
			geometry.contentSize.height + geometry.contentInsets.top
		} action: { _, height in
			methodsHeight = height.rounded(.up)
		}
		#endif
	}
}

private struct MethodRow: View {
	let icon: SFSymbol
	let titleKey: String.LocalizationValue
	let descKey: String.LocalizationValue
	let availability: ReceiveMethodAvailability
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			HStack(spacing: 12) {
				StatusTile(symbol: icon, tone: availability == .available ? .brand : .neutral)
				VStack(alignment: .leading, spacing: 2) {
					Text(String(localized: titleKey)).font(VniType.rowTitle)
					Text(String(localized: descKey)).font(VniType.rowDetail).foregroundStyle(.secondary)
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				if availability == .unavailable {
					Text(String(localized: L10n.Value.unavailable))
						.font(VniType.labelSmall).foregroundStyle(.secondary)
				} else {
					Image(systemSymbol: .chevronForward)
						.font(.footnote.weight(.semibold))
						.foregroundStyle(.tertiary)
				}
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.disabled(availability != .available)
	}
}

/// What the invitation holds, where it will be saved, and the name the sender sees.
private struct InvitationReview: View {
	@ObservedObject var model: ReceiveModel

	private var state: ReceiveState { model.state }

	var body: some View {
		#if os(iOS)
		phoneBody
		#else
		macBody
		#endif
	}

	#if os(iOS)
	/// A large title and summary, where it is saved, then the name the sender sees.
	private var phoneBody: some View {
		Form {
			Section {
				if let metadata = state.inspection?.metadata {
					VStack(alignment: .leading, spacing: 4) {
						Text(metadata.transferName)
							.font(.title.bold())
							.lineLimit(2)
						Text(summary(metadata))
							.font(.subheadline)
							.foregroundStyle(.secondary)
					}
				} else {
					ProgressView().frame(maxWidth: .infinity)
				}
			}
			.listRowBackground(Color.clear)
			Section {
				HStack(spacing: 8) {
					Text(state.receiveFolder?.displayName ?? String(localized: L10n.Value.unavailable))
						.lineLimit(1).truncationMode(.middle)
					Spacer(minLength: 8)
					if showsFolderStatus {
						StatusPill(label: String(localized: folderStatusKey), tone: folderTone)
					}
				}
			} header: {
				Text(String(localized: L10n.Receive.savingTo))
			} footer: {
				Text("\(String(localized: L10n.Receive.senderMayApprove)) \(String(localized: L10n.Receive.noOverwriteHint))")
			}
			Section {
				nameField
			} footer: {
				VStack(alignment: .leading, spacing: 4) {
					Text(String(localized: L10n.Receive.nameHint))
					Text(String(localized: L10n.Apple.localNetworkHint))
				}
			}
		}
		.formStyle(.grouped)
		.headerProminence(.increased)
		.disabled(state.isInspecting)
	}

	private func summary(_ metadata: TransferMetadataModel) -> String {
		let size = L10n.Format.separatedPair(
			first: L10n.Transfer.fileCount(count: Int(metadata.fileCount)),
			second: formatBytes(metadata.totalSize))
		guard let sender = metadata.senderName, !sender.isEmpty else { return size }
		return L10n.Format.separatedPair(first: L10n.Saved.devicesTransferDirectionIncoming(device: sender), second: size)
	}
	#else
	private var macBody: some View {
		Form {
			Section {
				LabeledContent(String(localized: L10n.Receive.savingTo)) {
					HStack(spacing: 6) {
						Image(systemSymbol: .folderFill).foregroundStyle(Color(red: 0.24, green: 0.62, blue: 0.9))
						Text(state.receiveFolder?.displayName ?? String(localized: L10n.Value.unavailable))
							.lineLimit(1).truncationMode(.middle)
						if showsFolderStatus {
							StatusPill(label: String(localized: folderStatusKey), tone: folderTone)
						}
					}
				}
				LabeledContent(String(localized: L10n.Receive.existingFilesLabel),
							   value: String(localized: L10n.Receive.existingFilesValue))
				nameField
			} footer: {
				VStack(alignment: .leading, spacing: 4) {
					if state.folderAccessStatus == .permissionRequired {
						Text(String(localized: L10n.Macos.folderAccessHint))
					}
					Text(String(localized: L10n.Receive.nameHint))
					Text(String(localized: L10n.Receive.senderMayApprove))
				}
			}
		}
		.formStyle(.grouped)
		.disabled(state.isInspecting)
	}
	#endif

	@ViewBuilder
	private var nameField: some View {
		let text = Binding(get: { state.receiverName }, set: { model.setReceiverName($0) })
		#if os(iOS)
		LabeledContent {
			TextField(String(localized: L10n.Field.receiverName), text: text)
				.multilineTextAlignment(.trailing)
		} label: {
			Text(String(localized: L10n.Field.receiverName))
		}
		#else
		TextField(String(localized: L10n.Field.receiverName), text: text)
		#endif
	}

	/// A writable folder needs no badge; only a problem is called out.
	private var showsFolderStatus: Bool { state.folderAccessStatus != .writable }

	private var folderStatusKey: String.LocalizationValue {
		switch state.folderAccessStatus {
		case .writable: return L10n.Folder.statusWritable
		case .permissionRequired: return L10n.Folder.statusPermissionRequired
		case .unavailable: return L10n.Folder.statusUnavailable
		}
	}

	private var folderTone: PillTone {
		switch state.folderAccessStatus {
		case .writable: return .success
		case .permissionRequired: return .warning
		case .unavailable: return .destructive
		}
	}
}

/// A failed download or an unusable invitation: what happened, what to try, and
/// the one action most likely to fix it.
private struct ReceiveFailureView: View {
	@Environment(\.vniColors) private var colors
	let failure: ReceiveFailure
	let onRetry: () -> Void
	let onScanAgain: () -> Void
	let onOpenAnother: () -> Void
	let onClose: () -> Void

	private var isInvitation: Bool {
		if case .invitation = failure.kind { return true }
		return false
	}

	var body: some View {
		#if os(macOS)
		MacSheet(title: title, message: failure.message.resolved()) {
			Image(systemSymbol: isInvitation ? .exclamationmarkTriangle : .xmarkCircle)
				.font(.system(size: 30))
				.foregroundStyle(colors.danger)
				.accessibilityHidden(true)
		} content: {
			tipsBox.padding(.horizontal, 20)
		} actions: {
			Button(String(localized: L10n.Button.close), action: onClose)
				.keyboardShortcut(.cancelAction)
			primaryAction
		}
		#else
		VStack(spacing: 14) {
			Image(systemSymbol: isInvitation ? .exclamationmarkTriangle : .xmarkCircle)
				.font(.system(size: 40, weight: .regular))
				.foregroundStyle(colors.danger)
			Text(title)
				.font(VniType.titleLarge)
			Text(failure.message.resolved())
				.multilineTextAlignment(.center)
			tipsBox
			VStack(spacing: 8) {
				primaryAction
				Button(String(localized: L10n.Button.close), action: onClose)
					.buttonStyle(.bordered)
					.keyboardShortcut(.cancelAction)
			}
			.controlSize(.large)
		}
		.padding(24)
		.frame(maxWidth: .infinity)
		#endif
	}

	private var title: String {
		String(localized: isInvitation ? L10n.Receive.invitationUnusableTitle : L10n.Notifications.receiveFailedTitle)
	}

	private var tipsBox: some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(String(localized: L10n.Receive.failureTipsTitle)).font(VniType.rowTitle)
			ForEach(Array(tips.enumerated()), id: \.offset) { _, tip in
				Label(String(localized: tip), systemSymbol: .circleFill)
					.labelStyle(TipLabelStyle())
			}
		}
		.font(VniType.rowDetail)
		.foregroundStyle(.secondary)
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(14)
		.background(colors.neutralFill, in: RoundedRectangle(cornerRadius: 12))
	}

	@ViewBuilder
	private var primaryAction: some View {
		switch failure.kind {
		case .invitation(.qrCode):
			Button(String(localized: L10n.Button.scanAgain), action: onScanAgain)
				.prominentButtonStyle()
				.keyboardShortcut(.defaultAction)
		case .invitation:
			Button(String(localized: L10n.Button.openAnotherInvitation), action: onOpenAnother)
				.prominentButtonStyle()
				.keyboardShortcut(.defaultAction)
		case .download:
			if failure.canRetry {
				Button(String(localized: L10n.Button.tryAgain), action: onRetry)
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
			}
		}
	}

	private var tips: [String.LocalizationValue] {
		switch failure.kind {
		case .invitation:
			return [L10n.Receive.tipSenderStopped, L10n.Receive.tipNetworkChanged, L10n.Receive.tipChatApp]
		case .download:
			#if os(iOS)
			return [L10n.Receive.tipKeepOpen, L10n.Receive.tipMatchingNetwork, L10n.Apple.tipLocalNetwork,
					L10n.Receive.tipNothingOverwritten]
			#else
			return [L10n.Receive.tipKeepOpen, L10n.Receive.tipMatchingNetwork, L10n.Receive.tipNothingOverwritten]
			#endif
		}
	}
}

private struct TipLabelStyle: LabelStyle {
	func makeBody(configuration: Configuration) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 8) {
			configuration.icon.font(.system(size: 5)).accessibilityHidden(true)
			configuration.title
		}
	}
}
