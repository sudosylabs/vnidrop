import Foundation
import Combine

/// Saved-device feature state, ported from `SavedDevicesViewModel.kt`
/// (`SavedDevicesState`). One snapshot drives the list, the details surface, the
/// pairing prompt, and the targeted-offer modal.
struct SavedDevicesState: Equatable {
	var isLoading = true
	var loadFailed = false
	var eligibilities: [PairingEligibilityModel] = []
	/// Relationships still awaiting consent on one side or the other. Rendered on
	/// the main screen alongside saved devices; never usable for a transfer.
	var pendingRelationships: [DeviceRelationshipModel] = []
	var retryPeerIds: Set<String> = []
	var savedDevices: [SavedDeviceModel] = []
	/// Endpoint IDs this device refuses; the core keeps no names for them.
	var blockedPeerIds: [String] = []
	var targetedTransfers: [SavedDeviceTransferItem] = []
	var pairingPrompt = PairingPromptState()
	var targetedOffers = TargetedOfferState()
	/// Peers with a mutation in flight; their row actions are disabled.
	var busyPeerIds: Set<String> = []
	var busyTransferIds: Set<String> = []
	var pullingTransferIds: Set<String> = []
	/// Peer whose label editor is open, or nil when closed.
	var labelingPeerId: String?
	var labelDraft = ""
	var isSavingLabel = false
	/// Peer the user chose to send to, or nil when no composition is open.
	var sendTargetPeerId: String?
	/// Sources chosen for the pending targeted send.
	var sendFiles: [PickedShareFile] = []
	var sendTransferName = ""
	var isCreatingSend = false

	/// Endpoint ID of the device whose details are open. Held here, not in the
	/// view, so the sidebar and the Send menu can open a device too.
	var selectedPeerId: String?

	/// True when the device being labelled already has one, so "Clear" has
	/// something to clear.
	var hasExistingLabel: Bool {
		guard let peerId = labelingPeerId else { return false }
		return device(peerId)?.localLabel?.isEmpty == false
	}

	/// Saving is pointless when the draft matches what is already stored.
	var canSaveLabel: Bool {
		guard let peerId = labelingPeerId, !isSavingLabel else { return false }
		let draft = labelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
		let current = device(peerId)?.localLabel ?? ""
		return draft != current
	}

	/// A targeted transfer needs a destination, at least one source, and a name —
	/// the same composition rules as an invitation share.
	var canCreateTargetedTransfer: Bool {
		sendTargetPeerId != nil
			&& !sendFiles.isEmpty
			&& !sendTransferName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
			&& !isCreatingSend
	}

	var isEmpty: Bool {
		savedDevices.isEmpty && pendingRelationships.isEmpty && eligibilities.isEmpty
	}

	var attentionCount: Int {
		attentionItems.count
	}

	/// Decisions this device can make now, for Home's Needs Attention group: incoming
	/// requests, then devices ready to remember. Listed whether or not their prompt was
	/// dismissed, so "Not now" defers the question instead of losing it until relaunch.
	/// A timeout can leave an outgoing request with eligibility still available.
	var attentionItems: [AttentionItem] {
		let incoming = pendingRelationships
			.filter { $0.state == .pendingIncoming }
			.map { AttentionItem(peerEndpointId: $0.remoteEndpointId, name: $0.remoteDisplayName, kind: .incomingRequest) }
		let eligible = eligibilities
			.map { AttentionItem(peerEndpointId: $0.peerEndpointId, name: $0.remoteDisplayName, kind: .readyToRemember) }
		let retries = pendingRelationships
			.filter { $0.state == .pendingOutgoing && retryPeerIds.contains($0.remoteEndpointId) }
			.map { AttentionItem(peerEndpointId: $0.remoteEndpointId, name: $0.remoteDisplayName, kind: .retryOutgoing) }
		return incoming + retries + eligible
	}

	/// True while the peer has a request in the Needs Attention section.
	func hasAttentionRequest(_ peerEndpointId: String) -> Bool {
		pendingRelationships.contains { $0.remoteEndpointId == peerEndpointId }
			|| eligibilities.contains { $0.peerEndpointId == peerEndpointId }
	}

	/// The name hint for an unsaved peer. The read model already put the best known
	/// name on a pending request, so either list holds at most one entry per peer.
	func pendingName(for peerEndpointId: String) -> String? {
		pendingRelationships.first { $0.remoteEndpointId == peerEndpointId }?.remoteDisplayName
			?? eligibilities.first { $0.peerEndpointId == peerEndpointId }?.remoteDisplayName
	}

	func pendingKind(for peerEndpointId: String) -> DeviceKindModel {
		let eligible = eligibilities.first { $0.peerEndpointId == peerEndpointId }?.remoteKind ?? DeviceKindModel()
		if eligible.platform != .unknown { return eligible }
		return pendingRelationships.first { $0.remoteEndpointId == peerEndpointId }?.remoteKind ?? DeviceKindModel()
	}

	/// Whether an action the transfer offers can be used now. A running receive or
	/// resume blocks only what would conflict with it (starting another pull, deleting
	/// the record): Cancel stays available because that is when it is needed. Any
	/// action already sent for this transfer blocks the rest until it settles, so a
	/// second Cancel cannot race the first. Same rule as Windows'
	/// `TargetedTransferActionPolicy`.
	func canUse(_ action: SavedDeviceTransferAction, on transfer: SavedDeviceTransferItem) -> Bool {
		guard transfer.availableActions.contains(action), !busyTransferIds.contains(transfer.id) else { return false }
		let pulling = pullingTransferIds.contains(transfer.id)
		switch action {
		case .receive, .resume, .delete: return !pulling
		case .cancel: return true
		}
	}

	func transfers(for peerEndpointId: String) -> [SavedDeviceTransferItem] {
		targetedTransfers.filter { $0.peerEndpointId == peerEndpointId }
	}

	func device(_ peerEndpointId: String) -> SavedDeviceModel? {
		savedDevices.first { $0.endpointId == peerEndpointId }
	}
}

/// One decision in Home's Needs Attention group.
struct AttentionItem: Identifiable, Equatable {
	enum Kind: Equatable {
		/// The other device asked to remember this one: Accept or Decline.
		case incomingRequest
		/// A transfer completed with a device that is not saved: Remember or Decline.
		case readyToRemember
		case retryOutgoing
	}

	let peerEndpointId: String
	/// The peer's own, unverified name hint; nil shows as an unnamed device.
	let name: String?
	let kind: Kind
	var id: String { peerEndpointId }
}

/// Product-level Saved-device experience, ported from `SavedDevicesViewModel.kt`.
/// Views observe one snapshot and issue named commands; pairing, targeted offers,
/// transfer history, and receive destinations stay internal.
@MainActor
final class SavedDevicesModel: ObservableObject {
	@Published private(set) var state = SavedDevicesState()
	/// The provider's live requests, for Sending on outgoing direct transfers.
	@Published private(set) var senderProgress: [SenderProgressModel] = []

	/// Requests a file/folder pick, consumed by the view layer (mirrors SendModel).
	@Published var pendingFilePick = false
	@Published var pendingFolderPick = false

	private let repository: CoreGateway
	private let fileSystemService: FileSystemService
	private let messages: UiMessageController
	private let readModel = SavedDevicesReadModel()
	private var cancellables = Set<AnyCancellable>()

	/// Serializes `refresh` so overlapping signals cannot interleave their reads
	/// and publish a torn snapshot (the `refreshMutex` in the KMP model).
	private var refreshTask: Task<Void, Never>?
	/// Eligibilities the user dismissed this session. Dismissal is not a decline:
	/// it suppresses the prompt locally without consuming the core's single-use
	/// capability, so the device stays actionable from the list.
	private var dismissedEligibility: Set<String> = []
	/// Identifies each create attempt so a result arriving after the user gave up
	/// can tell whether it is the one that was abandoned.
	private var sendGeneration = 0
	private var abandonedSendGenerations: Set<Int> = []
	/// Direct core handle for the one in-flight import/registration attempt.
	/// Its stop operation linearizes with registration, so no event payload or
	/// presentation-only hidden-id overlay is needed.
	private var activeSendPreparation: (
		generation: Int,
		preparation: any TargetedTransferPreparationGateway
	)?
	private var receiveFolder: ReceiveFolder?

	init(
		repository: CoreGateway,
		fileSystemService: FileSystemService,
		preferences: AppPreferencesRepository,
		messages: UiMessageController
	) {
		self.repository = repository
		self.fileSystemService = fileSystemService
		self.messages = messages

		// Re-resolve the destination whenever the configured folder changes, and
		// load once the core is up. Both inputs gate the first refresh: a receive
		// has nowhere to land until the folder is known.
		preferences.$preferences
			.map(\.receiveFolder)
			.combineLatest(repository.statePublisher.map(\.isInitialized))
			.removeDuplicates { $0 == $1 }
			.sink { [weak self] folder, isInitialized in
				guard let self else { return }
				self.receiveFolder = self.fileSystemService.effectiveReceiveFolder(folder)
				if isInitialized { self.scheduleRefresh() }
			}
			.store(in: &cancellables)

		repository.statePublisher
			.map(\.senderProgress)
			.removeDuplicates()
			.sink { [weak self] in self?.senderProgress = $0 }
			.store(in: &cancellables)

		repository.signals
			.sink { [weak self] signal in
				guard let self else { return }
				switch signal {
				case .pairingChanged, .targetedTransferChanged:
					// Wake-up only: re-read durable state rather than trusting the event payload.
					if self.repository.state.isInitialized { self.scheduleRefresh() }
				case .approvalChanged, .receiverHistoryChanged, .transfersChanged,
					.runtimeObligationChanged:
					// Invitation-share domain; owned by SendModel.
					break
				}
			}
			.store(in: &cancellables)
	}

	// MARK: - Loading

	func retry() {
		guard repository.state.isInitialized, !state.isLoading else { return }
		scheduleRefresh()
	}

	// MARK: - Pairing prompt

	/// `answered` is the prompt the button belonged to. The prompt can change
	/// under the user's finger: the peer's own request replaces our eligibility
	/// question. Both ask whether to remember the same device, so the answer
	/// applies to the current prompt for that device. An answer for another
	/// device is dropped.
	func acceptPairingPrompt(_ answered: PairingPrompt) {
		respondToPrompt(answered, accepted: true)
	}

	func declinePairingPrompt(_ answered: PairingPrompt) {
		respondToPrompt(answered, accepted: false)
	}

	/// Hides the prompt without answering it. Only meaningful for an eligibility —
	/// an incoming request stays until it is explicitly answered.
	func dismissPairingPrompt() {
		guard let prompt = state.pairingPrompt.prompt else { return }
		if case .eligibility(let peerId, _) = prompt { dismissedEligibility.insert(peerId) }
		state.pairingPrompt.prompt = nil
	}

	private func respondToPrompt(_ answered: PairingPrompt, accepted: Bool) {
		guard let prompt = state.pairingPrompt.prompt,
			prompt.peerEndpointId == answered.peerEndpointId,
			!state.pairingPrompt.busy
		else { return }
		state.pairingPrompt.busy = true
		// Retire the prompt as soon as it is answered. It is still pending in the
		// core until the response round-trips, and an answered-but-present prompt
		// re-presents the alert the instant the button press dismisses it. `busy`
		// keeps a concurrent refresh from putting it back before then.
		state.pairingPrompt.prompt = nil
		Task {
			let result: Result<Bool, Error>
			let unsuccessful: String.LocalizationValue?
			switch (prompt, accepted) {
			case (.eligibility(let peerId, _), true):
				result = await repository.requestSavedDevicePairing(peerEndpointId: peerId)
				unsuccessful = L10n.Pairing.requestUnsuccessful
			case (.eligibility(let peerId, _), false):
				result = await repository.declinePairingEligibility(peerEndpointId: peerId).map { true }
				unsuccessful = nil
			case (.incomingRequest(let peerId, _), _):
				result = await repository.respondToDevicePairing(peerEndpointId: peerId, accepted: accepted)
				unsuccessful = L10n.Pairing.responseUnsuccessful
			}
			state.pairingPrompt.busy = false
			reportPairingOutcome(result, unsuccessful: unsuccessful)
			// Refresh on failure too: the prompt was cleared optimistically, so the
			// snapshot is what puts an unanswered request back in front of the user.
			await refresh()
		}
	}

	// MARK: - Per-device consent actions

	func rememberEligible(_ peerEndpointId: String) {
		mutatePeer(peerEndpointId, unsuccessful: L10n.Pairing.requestUnsuccessful) {
			await self.repository.requestSavedDevicePairing(peerEndpointId: peerEndpointId)
		}
	}

	func declineEligible(_ peerEndpointId: String) {
		mutatePeer(peerEndpointId) {
			await self.repository.declinePairingEligibility(peerEndpointId: peerEndpointId).map { true }
		}
	}

	func acceptIncoming(_ peerEndpointId: String) {
		mutatePeer(peerEndpointId, unsuccessful: L10n.Pairing.responseUnsuccessful) {
			await self.repository.respondToDevicePairing(peerEndpointId: peerEndpointId, accepted: true)
		}
	}

	func declineIncoming(_ peerEndpointId: String) {
		mutatePeer(peerEndpointId, unsuccessful: L10n.Pairing.responseUnsuccessful) {
			await self.repository.respondToDevicePairing(peerEndpointId: peerEndpointId, accepted: false)
		}
	}

	// MARK: - Targeted offers

	func acceptTargetedOffer(_ transferId: String) {
		respondToTargetedOffer(transferId, accepted: true)
	}

	func declineTargetedOffer(_ transferId: String) {
		respondToTargetedOffer(transferId, accepted: false)
	}

	private func respondToTargetedOffer(_ transferId: String, accepted: Bool) {
		guard !state.targetedOffers.respondingIds.contains(transferId) else { return }
		state.targetedOffers.respondingIds.insert(transferId)
		Task {
			let response = await repository.respondToTargetedOffer(
				transferId: transferId, accepted: accepted
			)
			switch response {
			case .success(let outcome):
				// Approval only authorizes the pull; the receiver still has to run
				// it. `alreadySettled` is the idempotent replay path and must not
				// start a second one.
				if accepted, case .approved(let approvedId) = outcome {
					if case .failure(let error) = await pullTargetedTransfer(approvedId, resume: false) {
						messages.error(error)
					}
				}
				await refresh()
			case .failure(let error):
				messages.error(error)
				// The offer is hidden while responding; re-read so an offer that was
				// never actually answered comes back instead of vanishing silently.
				await refresh()
			}
			state.targetedOffers.respondingIds.remove(transferId)
		}
	}

	// MARK: - Targeted transfer lifecycle

	/// The row's status line. An outgoing transfer reads Sending, with the bytes of the
	/// requests in flight, only while the provider serves one; otherwise the durable
	/// state. Never a fraction on this side: only the receiver verifies bytes.
	func statusLine(for transfer: SavedDeviceTransferItem) -> String {
		guard transfer.direction == .outgoing, transfer.state == .approved,
			let bytes = targetedSenderActivityBytes(samples: senderProgress, transferId: transfer.id)
		else { return transfer.state.label }
		return L10n.Format.separatedPair(first: String(localized: L10n.Progress.sending), second: formatBytes(bytes))
	}

	func receiveTargetedTransfer(_ transferId: String) {
		startPull(transferId, resume: false)
	}

	func resumeTargetedTransfer(_ transferId: String) {
		startPull(transferId, resume: true)
	}

	func cancelTargetedTransfer(_ transferId: String) {
		mutateTransfer(transferId) { await self.repository.cancelTargetedTransfer(id: transferId) }
	}

	/// Shows a received direct transfer in the receive folder it landed in. The
	/// core does not record published paths for direct transfers, so this
	/// selects the item named like the transfer; when a name clash renamed it,
	/// or it was moved since, the folder opens instead.
	func showReceivedTransfer(_ transferId: String) {
		guard let folder = receiveFolder,
			let transfer = state.targetedTransfers.first(where: { $0.id == transferId }),
			transfer.direction == .incoming, transfer.state == .completed
		else { return }
		let path = URL(fileURLWithPath: folder.value, isDirectory: true)
			.appendingPathComponent(transfer.transferName).path
		Task {
			if case .failure(let error) = await fileSystemService.revealReceivedItems([path], in: folder) {
				messages.error(error)
			}
		}
	}

	func deleteTargetedTransfer(_ transferId: String) {
		mutateTransfer(transferId) { await self.repository.deleteTargetedTransfer(id: transferId) }
	}

	private func startPull(_ id: String, resume: Bool) {
		guard !state.busyTransferIds.contains(id), state.pullingTransferIds.insert(id).inserted else { return }
		Task {
			defer { state.pullingTransferIds.remove(id) }
			switch await pullTargetedTransfer(id, resume: resume) {
			case .success: await refresh()
			case .failure(let error): messages.error(error)
			}
		}
	}

	private func pullTargetedTransfer(_ transferId: String, resume: Bool) async -> Result<Void, Error> {
		guard let folder = receiveFolder else {
			// Preferences have not resolved a usable destination yet; the pull has
			// nowhere to land. Surfaces as the generic filesystem error.
			return .failure(InvitationError.filesystemUnavailable)
		}
		let result = await fileSystemService.withReceiveFolderAccess(folder) { destination in
			if resume {
				return await repository.resumeTargetedTransfer(id: transferId, outputDirectoryUrl: destination.value)
			}
			return await repository.receiveTargetedTransfer(transferId: transferId, outputDirectoryUrl: destination.value)
		}
		if case .success = result {
			messages.tryShow(UiMessage(text: .resource(L10n.Receive.completed), tone: .success))
		}
		return result
	}

	// MARK: - Send

	func openDevice(_ peerEndpointId: String) { state.selectedPeerId = peerEndpointId }
	func closeDevice() { state.selectedPeerId = nil }

	/// Opens targeted-send composition for a saved device.
	func beginSend(to peerEndpointId: String) {
		guard !state.busyPeerIds.contains(peerEndpointId) else { return }
		let discarded = state.sendFiles
		state.sendTargetPeerId = peerEndpointId
		state.sendFiles = []
		state.sendTransferName = ""
		discardPickedFiles(discarded)
	}

	/// Leaves the send composer, whatever it is doing: before Send it discards the
	/// selection; while a send is being prepared it abandons that preparation. Every
	/// close control and dismissal goes through here so none of them can be a no-op.
	func closeSend() {
		if state.isCreatingSend { abandonSend() } else { cancelSend() }
	}

	private func cancelSend() {
		guard !state.isCreatingSend else { return }
		let discarded = state.sendFiles
		state.sendTargetPeerId = nil
		state.sendFiles = []
		state.sendTransferName = ""
		discardPickedFiles(discarded)
	}

	/// Stops import or the transfer registered by this preparation and closes the composer.
	private func abandonSend() {
		guard state.isCreatingSend else { return }
		abandonedSendGenerations.insert(sendGeneration)
		state.isCreatingSend = false
		state.sendTargetPeerId = nil
		state.sendFiles = []
		state.sendTransferName = ""

		guard let active = activeSendPreparation, active.generation == sendGeneration else { return }
		Task {
			if case .failure(let error) = await active.preparation.stop() {
				AppLogger.error("saved-devices", "targeted preparation stop failed", error)
			}
		}
	}

	func selectSendFiles() { pendingFilePick = true }
	func selectSendFolder() { pendingFolderPick = true }

	func onSendFilesPicked(_ files: [PickedShareFile]) {
		guard !files.isEmpty else { return }
		// Replacing a selection discards the picker copies the previous one owned.
		let selectedValues = Set(files.map(\.value))
		let discarded = state.sendFiles.filter { !selectedValues.contains($0.value) }
		state.sendFiles = files
		state.sendTransferName = defaultTransferName(files)
		discardPickedFiles(discarded)
	}

	/// Adds files to the ones already chosen, as the phone's Add Files does. A
	/// file picked twice is kept once, and a name the person has not edited
	/// follows the new selection.
	func addSendFiles(_ files: [PickedShareFile]) {
		let known = Set(state.sendFiles.map(\.value))
		let added = files.filter { !known.contains($0.value) }
		if added.isEmpty { return }
		let wasDefault = state.sendTransferName == defaultTransferName(state.sendFiles)
		state.sendFiles += added
		if wasDefault { state.sendTransferName = defaultTransferName(state.sendFiles) }
	}

	func onSendFilePickFailed(_ reason: String) {
		messages.error(reason.isEmpty ? InvitationError.selectionFailed : InvitationError.raw(reason))
	}

	func onPicksSkipped(_ count: Int) {
		if count > 0 { messages.show(.picksSkipped(count)) }
	}

	func removeSendFile(_ value: String) {
		let discarded = state.sendFiles.filter { $0.value == value }
		let remaining = state.sendFiles.filter { $0.value != value }
		// Keep a name the user typed; only re-derive one we generated.
		let wasDefault = state.sendTransferName == defaultTransferName(state.sendFiles)
		state.sendFiles = remaining
		state.sendTransferName = remaining.isEmpty
			? ""
			: (wasDefault ? defaultTransferName(remaining) : state.sendTransferName)
		discardPickedFiles(discarded)
	}

	func clearSendFiles() {
		let discarded = state.sendFiles
		state.sendFiles = []
		state.sendTransferName = ""
		discardPickedFiles(discarded)
	}

	func setSendTransferName(_ value: String) {
		guard !state.isCreatingSend else { return }
		state.sendTransferName = value
	}

	/// Creates the targeted transfer. The receiver still has to approve it — a
	/// saved device never grants automatic receipt.
	func createTargetedTransfer() {
		guard state.canCreateTargetedTransfer, let peerId = state.sendTargetPeerId else { return }
		let files = state.sendFiles
		let name = state.sendTransferName.trimmingCharacters(in: .whitespacesAndNewlines)
		sendGeneration &+= 1
		let generation = sendGeneration
		state.isCreatingSend = true
		Task {
			let preparationResult = await repository.newTargetedTransferPreparation(
				receiverEndpointId: peerId
			)
			guard case .success(let preparation) = preparationResult else {
				if abandonedSendGenerations.contains(generation) {
					abandonedSendGenerations.remove(generation)
					discardPickedFiles(files)
					return
				}
				state.isCreatingSend = false
				if case .failure(let error) = preparationResult { messages.error(error) }
				return
			}
			if abandonedSendGenerations.contains(generation) {
				await reconcileAbandonedSend(preparation: preparation, files: files, generation: generation)
				return
			}
			activeSendPreparation = (generation, preparation)
			let result = await fileSystemService.sendPickedFilesToSavedDevice(
				preparation: preparation,
				files: files,
				transferName: name
			)
			// The user walked away from this attempt, and may already have started
			// another one; touching the composer now would stomp that newer state.
			if abandonedSendGenerations.contains(generation) {
				await reconcileAbandonedSend(preparation: preparation, files: files, generation: generation)
				return
			}
			state.isCreatingSend = false
			if activeSendPreparation?.generation == generation { activeSendPreparation = nil }
			preparation.close()
			switch result {
			case .success:
				// No toast: the transfer's row on the device page already says it
				// is waiting for approval, and a toast there covered Forget Device.
				state.sendTargetPeerId = nil
				state.sendFiles = []
				state.sendTransferName = ""
				// The core owns the bytes now; release any picker copies.
				discardPickedFiles(files)
				await refresh()
			case .failure(let error):
				// Keep the composition intact so the user can retry without
				// re-picking, mirroring the label editor's failure behavior.
				messages.error(error)
			}
		}
	}

	private func reconcileAbandonedSend(
		preparation: any TargetedTransferPreparationGateway,
		files: [PickedShareFile],
		generation: Int
	) async {
		if case .failure(let error) = await preparation.stop() {
			AppLogger.error("saved-devices", "targeted preparation stop failed", error)
		}
		if activeSendPreparation?.generation == generation { activeSendPreparation = nil }
		abandonedSendGenerations.remove(generation)
		preparation.close()
		discardPickedFiles(files)
		await refresh()
	}

	private func discardPickedFiles(_ files: [PickedShareFile]) {
		guard !files.isEmpty else { return }
		Task { await fileSystemService.discardPickedFiles(files) }
	}

	// MARK: - Label editing

	func openLabelEditor(_ peerEndpointId: String) {
		guard !state.isSavingLabel, !state.busyPeerIds.contains(peerEndpointId) else { return }
		state.labelingPeerId = peerEndpointId
		state.labelDraft = state.device(peerEndpointId)?.localLabel ?? ""
	}

	func setLabelDraft(_ value: String) {
		// Frozen while saving so the committed value cannot drift from the draft
		// the user is looking at.
		guard !state.isSavingLabel else { return }
		state.labelDraft = value
	}

	func dismissLabelEditor() {
		// Refuse to close mid-save: the draft must survive to be retried.
		guard !state.isSavingLabel else { return }
		state.labelingPeerId = nil
		state.labelDraft = ""
	}

	func saveLabel() {
		let trimmed = state.labelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
		commitLabel(trimmed.isEmpty ? nil : trimmed)
	}

	func clearLabel() {
		commitLabel(nil)
	}

	/// Transactional from the UI's perspective: on failure the draft and the
	/// editor survive so the user can retry; the editor closes only after the
	/// core confirms the write.
	private func commitLabel(_ label: String?) {
		guard let peerId = state.labelingPeerId else { return }
		guard !state.isSavingLabel, !state.busyPeerIds.contains(peerId) else { return }
		state.isSavingLabel = true
		state.busyPeerIds.insert(peerId)
		Task {
			let result = await repository.setSavedDeviceLabel(peerEndpointId: peerId, label: label)
			switch result {
			case .success:
				await refresh()
				messages.tryShow(UiMessage(text: .resource(L10n.Saved.devicesLabeled), tone: .success))
			case .failure(let error):
				messages.error(error)
			}
			state.busyPeerIds.remove(peerId)
			state.isSavingLabel = false
			// Only close the editor the user still has open on this peer — they may
			// have switched to another device while the write was in flight.
			if case .success = result, state.labelingPeerId == peerId {
				state.labelingPeerId = nil
				state.labelDraft = ""
			}
		}
	}

	// MARK: - Destructive actions

	func forget(_ peerEndpointId: String) {
		mutatePeer(peerEndpointId) {
			let result = await self.repository.forgetSavedDevice(peerEndpointId: peerEndpointId)
			if case .success = result {
				self.messages.tryShow(
					UiMessage(text: .resource(L10n.Saved.devicesForgotten), tone: .success)
				)
			}
			return result.map { true }
		}
	}

	func block(_ peerEndpointId: String) {
		mutatePeer(peerEndpointId) {
			let result = await self.repository.blockDevice(peerEndpointId: peerEndpointId)
			if case .success = result {
				self.messages.tryShow(
					UiMessage(text: .resource(L10n.Saved.devicesBlocked), tone: .success)
				)
			}
			return result.map { true }
		}
	}

	func unblock(_ peerEndpointId: String) {
		mutatePeer(peerEndpointId) { await self.repository.unblockDevice(peerEndpointId: peerEndpointId).map { true } }
	}

	// MARK: - Mutation helpers

	/// Runs one change to a peer (a pairing decision, forget, block). `false` from the core means the call
	/// worked but nothing happened (declined, expired, already answered), which is
	/// reported as `unsuccessful` rather than passing as success. Every outcome
	/// re-reads state: a refusal usually means the peer changed under the screen.
	private func mutatePeer(
		_ peerEndpointId: String,
		unsuccessful: String.LocalizationValue? = nil,
		_ block: @escaping () async -> Result<Bool, Error>
	) {
		guard !state.busyPeerIds.contains(peerEndpointId) else { return }
		state.busyPeerIds.insert(peerEndpointId)
		Task {
			let outcome = await block()
			reportPairingOutcome(outcome, unsuccessful: unsuccessful)
			await refresh()
			state.busyPeerIds.remove(peerEndpointId)
		}
	}

	private func reportPairingOutcome(_ outcome: Result<Bool, Error>, unsuccessful: String.LocalizationValue?) {
		switch outcome {
		case .success(true): break
		case .success(false): if let unsuccessful { messages.error(.resource(unsuccessful)) }
		case .failure(let error): messages.error(error)
		}
	}

	private func mutateTransfer(
		_ transferId: String,
		_ block: @escaping () async -> Result<Void, Error>
	) {
		guard !state.busyTransferIds.contains(transferId) else { return }
		state.busyTransferIds.insert(transferId)
		Task {
			switch await block() {
			case .success: await refresh()
			case .failure(let error): messages.error(error)
			}
			state.busyTransferIds.remove(transferId)
		}
	}

	// MARK: - Refresh

	/// Coalesces refreshes onto one serial chain. Signals can arrive in bursts;
	/// without this their reads interleave and publish a torn snapshot.
	private func scheduleRefresh() {
		let previous = refreshTask
		refreshTask = Task {
			await previous?.value
			await refresh()
		}
	}

	private func refresh() async {
		state.isLoading = true
		state.loadFailed = false

		// Five reads make one snapshot; if any fails the snapshot is incomplete, so
		// surface the failure rather than render a partial list. Sequential by
		// design: the gateway funnels core calls through one serial dispatcher, so
		// issuing these concurrently would queue behind each other anyway.
		do {
			let eligibilities = try await repository.listPairingEligibilities().get()
			let relationships = try await repository.listDeviceRelationships().get()
			let savedDevices = try await repository.listSavedDevices().get()
			let pendingOffers = try await repository.listPendingTargetedOffers().get()
			let transfers = try await repository.listTargetedTransfers().get()
			// Settings-only, so failing to read it keeps the last list rather than
			// hiding the saved devices.
			let blocked = (try? await repository.listBlockedDevices().get()) ?? state.blockedPeerIds

			let snapshot = readModel.derive(
				SavedDevicesReadInputs(
					eligibilities: eligibilities,
					relationships: relationships,
					savedDevices: savedDevices,
					pendingOffers: pendingOffers,
					targetedTransfers: transfers,
					blockedPeerIds: blocked
				),
				dismissedEligibilityIds: dismissedEligibility
			)

			// One assignment, so observers never see the load finished with the
			// previous lists still in place.
			var next = state
			next.isLoading = false
			next.loadFailed = false
			next.eligibilities = snapshot.eligibilities
			next.pendingRelationships = snapshot.pendingRelationships
			next.retryPeerIds = Set(eligibilities.map(\.peerEndpointId)).subtracting(blocked)
			next.savedDevices = snapshot.savedDevices
			next.blockedPeerIds = blocked
			next.targetedTransfers = snapshot.targetedTransfers
			// Leave a prompt mid-answer alone; replacing it would strand the
			// in-flight request behind a prompt the user never saw.
			if !next.pairingPrompt.busy {
				next.pairingPrompt = PairingPromptState(
					prompt: snapshot.nextPairingPrompt
				)
			}
			next.targetedOffers.pending = snapshot.pendingOffers
			next.targetedOffers.senderDisplayNames = snapshot.senderDisplayNames
			state = next
		} catch {
			state.isLoading = false
			state.loadFailed = true
			messages.error(error)
		}
	}

}
