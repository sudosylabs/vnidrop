import Foundation
import Combine

/// Which acquisition method produced an invitation, ported from `ReceiveMethod`.
enum ReceiveMethod {
	case invitationFile
	case qrCode
	/// Pushed by a remembered device and already accepted by the user, so no
	/// invitation was acquired by hand.
	case offer
}

/// Why a receive could not go ahead, shown in the receive sheet with what to try.
struct ReceiveFailure: Equatable {
	enum Kind: Equatable {
		/// The invitation could not be read or used; the user needs another one.
		case invitation(ReceiveMethod?)
		/// The download started (or tried to) and failed; the invitation is kept.
		case download
	}

	let kind: Kind
	let message: UiText
	/// The same invitation can be tried again without changing anything.
	let canRetry: Bool
}

enum ReceiveHistoryDeleteTarget: Equatable {
	case transfer(transferId: UInt64)
	case all
}

/// Receive feature state, ported from `feature/receive/ReceiveViewModel.kt`.
struct ReceiveState: Equatable {
	var isAcquisitionOpen = false
	var ticket = ""
	var method: ReceiveMethod?
	var inspection: TicketInspectionModel?
	var receiverName = ""
	var receiveFolder: ReceiveFolder?
	var folderAccessStatus: FolderAccessStatus = .unavailable
	var isInspecting = false
	var isReceiving = false
	var activeReceiveTransferId: UInt64?
	var failure: ReceiveFailure?
	/// Incoming transfer whose details are open (pushed on phones, beside the
	/// list on wider windows).
	var selectedTransferId: UInt64?
	var historyDeleteTarget: ReceiveHistoryDeleteTarget?
	var isDeletingHistory = false

	func canReceive(coreInitialized: Bool) -> Bool {
		coreInitialized && !ticket.isEmpty && inspection != nil
			&& folderAccessStatus == .writable && !isReceiving && !isInspecting
	}

	static func == (lhs: ReceiveState, rhs: ReceiveState) -> Bool {
		lhs.isAcquisitionOpen == rhs.isAcquisitionOpen && lhs.ticket == rhs.ticket
			&& lhs.inspection == rhs.inspection && lhs.receiverName == rhs.receiverName
			&& lhs.receiveFolder == rhs.receiveFolder && lhs.folderAccessStatus == rhs.folderAccessStatus
			&& lhs.isInspecting == rhs.isInspecting && lhs.isReceiving == rhs.isReceiving
			&& lhs.activeReceiveTransferId == rhs.activeReceiveTransferId
			&& lhs.failure == rhs.failure && lhs.selectedTransferId == rhs.selectedTransferId
			&& lhs.historyDeleteTarget == rhs.historyDeleteTarget && lhs.isDeletingHistory == rhs.isDeletingHistory
	}
}

@MainActor
final class ReceiveModel: ObservableObject {
	@Published private(set) var state = ReceiveState()
	@Published private(set) var coreState = CoreState()

	private let repository: CoreGateway
	private let fileSystemService: FileSystemService
	private let messages: UiMessageController
	private var cancellables = Set<AnyCancellable>()

	private var inspectionID: UUID?
	private var receiveRegistered = false
	private var cancelPending = false

	init(
		repository: CoreGateway,
		fileSystemService: FileSystemService,
		preferences: AppPreferencesRepository,
		messages: UiMessageController
	) {
		self.repository = repository
		self.fileSystemService = fileSystemService
		self.messages = messages

		repository.statePublisher.sink { [weak self] in self?.coreState = $0 }.store(in: &cancellables)

		preferences.$preferences
			.sink { [weak self] prefs in
				guard let self else { return }
				Task {
					let folder = self.fileSystemService.effectiveReceiveFolder(prefs.receiveFolder)
					let status = await self.fileSystemService.validateReceiveFolder(folder)
					if self.state.receiverName.isEmpty { self.state.receiverName = prefs.username }
					self.state.receiveFolder = folder
					self.state.folderAccessStatus = status
				}
			}
			.store(in: &cancellables)

		repository.signals
			.sink { [weak self] signal in
				guard let self else { return }
				if case .transfersChanged(let id, let receiveStarted) = signal {
					if receiveStarted && id == self.state.activeReceiveTransferId {
						self.receiveRegistered = true
						if self.cancelPending { self.cancelActiveReceive() }
					}
					Task { _ = await self.repository.refresh() }
				}
			}
			.store(in: &cancellables)
	}

	func waitUntilReadyForExternalInvitation() async -> Bool {
		let (readiness, continuation) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
		let subscription = repository.statePublisher.combineLatest($state).sink { core, receive in
			continuation.yield(core.isInitialized && !receive.isAcquisitionOpen && !receive.isInspecting && !receive.isReceiving
				&& receive.ticket.isEmpty)
		}
		defer {
			subscription.cancel()
			continuation.finish()
		}
		for await ready in readiness where ready { return !Task.isCancelled }
		return false
	}

	/// Opens the receive sheet, or the running receive's details: one receive
	/// runs at a time, and its sheet closes once the download starts.
	func openAcquisition() {
		if state.isReceiving, let id = state.activeReceiveTransferId {
			state.selectedTransferId = id
			return
		}
		state.isAcquisitionOpen = true
	}

	func openTransfer(_ transferId: UInt64) { state.selectedTransferId = transferId }
	func closeTransferDetails() { state.selectedTransferId = nil }

	/// Tries the same invitation again after a download failure.
	func retryFailedReceive() {
		guard state.failure?.canRetry == true else { return }
		state.failure = nil
		receive()
	}

	/// Leaves the failure for the method chooser, to try another invitation.
	func chooseAnotherInvitation() {
		resetAcquisition()
		state.isAcquisitionOpen = true
	}

	func showReceivedFiles() {
		if let folder = state.receiveFolder { revealReceiveFolder(folder) }
	}

	/// Opens a single-file transfer's file in its default app.
	func openReceivedFile(of transfer: Transfer) {
		guard let folder = state.receiveFolder else { return }
		Task {
			let locators = ((try? await repository.receivedArtifacts().get()) ?? [])
				.filter { $0.transferLocalId == transfer.localId }
				.map(\.locator)
			let result: Result<Void, Error> = if locators.count == 1 {
				await fileSystemService.openReceivedItem(locators[0], in: folder)
			} else {
				.failure(InvitationError.filesystemUnavailable)
			}
			if case .failure = result {
				messages.show(UiMessage(text: .resource(L10n.Macos.openFileFailed), tone: .error))
			}
		}
	}

	/// Selects this transfer's files in Finder, not just the folder they are in.
	func showReceivedFiles(of transfer: Transfer) {
		guard let folder = state.receiveFolder else { return }
		Task {
			let locators = ((try? await repository.receivedArtifacts().get()) ?? [])
				.filter { $0.transferLocalId == transfer.localId }
				.map(\.locator)
			let targets = receivedRevealTargets(locators: locators, folder: folder.value)
			let result = await fileSystemService.revealReceivedItems(targets, in: folder)
			if case .failure = result {
				messages.show(UiMessage(text: .resource(L10n.Receive.openFilesFailed), tone: .error))
			}
		}
	}

	func transferFiles(_ transferId: UInt64) async -> [TransferFileModel] {
		(try? await repository.transferFiles(transferId: transferId).get()) ?? []
	}

	var canShowReceivedFiles: Bool {
		state.receiveFolder.map(fileSystemService.canRevealReceiveFolder) ?? false
	}

	func dismissAcquisition() {
		if !state.isReceiving && !state.isInspecting { resetAcquisition() }
	}
	func setReceiverName(_ value: String) { state.receiverName = value }

	func requestDeleteHistoryItem(_ transferId: UInt64) {
		let canDelete = coreState.transfers.contains {
			$0.transferId == transferId && $0.direction == .receive && $0.status.isTerminalReceiveHistory
		}
		if canDelete { state.historyDeleteTarget = .transfer(transferId: transferId) }
	}

	func requestClearHistory() {
		if coreState.transfers.contains(where: { $0.direction == .receive && $0.status.isTerminalReceiveHistory }) {
			state.historyDeleteTarget = .all
		}
	}

	func dismissHistoryDelete() {
		if !state.isDeletingHistory { state.historyDeleteTarget = nil }
	}

	func confirmHistoryDelete() {
		guard let target = state.historyDeleteTarget, !state.isDeletingHistory else { return }
		state.isDeletingHistory = true
		// Close synchronously: the alert's dismiss binding runs async and no-ops while
		// `isDeletingHistory`, which would otherwise leave the target set and macOS
		// re-present it.
		state.historyDeleteTarget = nil
		Task {
			let result: Result<Void, Error>
			switch target {
			case .transfer(let id):
				result = await repository.delete(transferId: id)
			case .all:
				result = (await repository.clearReceiveHistory()).map { _ in () }
			}
			switch result {
			case .success:
				state.historyDeleteTarget = nil
				state.isDeletingHistory = false
				let key = target == .all ? L10n.Receive.historyCleared : L10n.Transfer.deleted
				messages.tryShow(UiMessage(text: .resource(key), tone: .success))
			case .failure(let error):
				state.isDeletingHistory = false
				messages.error(error)
			}
		}
	}

	func onInvitationResult(_ method: ReceiveMethod, _ result: Result<String, Error>) {
		switch result {
		case .success(let raw): inspectInvitation(method, raw)
		case .failure(let error): messages.error(error)
		}
	}

	/// Receive a transfer the user has already accepted in the offer prompt.
	///
	/// The consent happened in that prompt, so this does not ask again: it
	/// inspects the ticket and starts, falling back to the ordinary review sheet
	/// only when the destination is not usable and the user has to fix it.
	func receiveOffered(ticket: String) {
		let trimmed = ticket.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return messages.error(.resource(L10n.Error.invitationEmpty)) }
		state.ticket = trimmed
		state.method = .offer
		state.inspection = nil
		state.isInspecting = true
		Task {
			switch await repository.inspectTicket(trimmed) {
			case .success(let inspection):
				state.inspection = inspection
				state.isInspecting = false
				if state.canReceive(coreInitialized: coreState.isInitialized) {
					receive()
				} else {
					// Usually a missing or unwritable destination: show the review
					// sheet so the user can point it somewhere valid.
					state.isAcquisitionOpen = true
				}
			case .failure(let error):
				state.ticket = ""
				state.method = nil
				state.inspection = nil
				state.isInspecting = false
				messages.error(error)
			}
		}
	}

	func receive() {
		let current = state
		guard let folder = current.receiveFolder else { return }
		if !current.canReceive(coreInitialized: coreState.isInitialized) { return }
		guard let transferId = current.inspection?.metadata.transferId else { return }
		receiveRegistered = false
		cancelPending = false
		state.isReceiving = true
		state.failure = nil
		state.activeReceiveTransferId = transferId
		// The download continues on the transfer's own page; the sheet would
		// otherwise block the list until it finishes.
		state.isAcquisitionOpen = false
		state.selectedTransferId = transferId
		Task {
			let result = await fileSystemService.withReceiveFolderAccess(folder) { destination in
				if destination.kind == .iosSecurityScopedUrl {
					return await repository.receiveIntoSecurityScopedDirectory(
						ticket: current.ticket, outputDirectoryUrl: destination.value, receiverName: current.receiverName
					)
				}
				return await repository.receive(
					ticket: current.ticket, outputDir: destination.value, receiverName: current.receiverName
				)
			}
			switch result {
			case .success:
				resetAcquisition()
				let canReveal = fileSystemService.canRevealReceiveFolder(folder)
				messages.tryShow(UiMessage(
					text: .resource(L10n.Receive.completed),
					tone: .success,
					actionLabel: canReveal ? .resource(L10n.Button.showInFiles) : nil,
					onAction: canReveal ? { self.revealReceiveFolder(folder) } : nil
				))
			case .failure(let error):
				if error.isUserCancellation {
					resetAcquisition()
					return
				}
				state.isReceiving = false
				state.activeReceiveTransferId = nil
				state.failure = ReceiveFailure(
					kind: .download, message: error.toUiText(), canRetry: error.canRetryWithoutChangingInput
				)
				state.isAcquisitionOpen = true
			}
		}
	}

	func cancelActiveReceive() {
		let activeId = state.activeReceiveTransferId
		if activeId != nil && !receiveRegistered {
			cancelPending = true
			return
		}
		let transferId = activeId
			?? coreState.transfers.first { $0.direction == .receive && $0.status == .receiving }?.transferId
		guard let transferId else { return }
		cancelPending = false
		Task {
			let result = await repository.cancel(transferId: transferId)
			switch result {
			case .success:
				_ = await repository.refresh()
			case .failure(let error):
				messages.error(error)
			}
		}
	}

	private func revealReceiveFolder(_ folder: ReceiveFolder) {
		Task {
			let result = await fileSystemService.revealReceiveFolder(folder)
			if case .failure = result {
				messages.show(UiMessage(text: .resource(L10n.Receive.openFilesFailed), tone: .error))
			}
		}
	}

	private func inspectInvitation(_ method: ReceiveMethod, _ raw: String) {
		guard !state.isReceiving else { return }
		let ticket = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		if ticket.isEmpty { return messages.error(.resource(L10n.Error.invitationEmpty)) }
		state.isAcquisitionOpen = true
		state.ticket = ticket
		state.method = method
		state.inspection = nil
		state.isInspecting = true
		let attempt = UUID()
		inspectionID = attempt
		Task {
			let result = await repository.inspectTicket(ticket)
			guard inspectionID == attempt else { return }
			switch result {
			case .success(let inspection):
				state.inspection = inspection
				state.isInspecting = false
			case .failure(let error):
				state.ticket = ""
				state.method = nil
				state.inspection = nil
				state.isInspecting = false
				state.failure = ReceiveFailure(kind: .invitation(method), message: error.toUiText(), canRetry: false)
			}
		}
	}

	private func resetAcquisition() {
		inspectionID = nil
		state.isAcquisitionOpen = false
		state.ticket = ""
		state.method = nil
		state.inspection = nil
		state.isInspecting = false
		state.isReceiving = false
		state.activeReceiveTransferId = nil
		state.failure = nil
	}
}
