import Foundation
import Combine
import Synchronization
@preconcurrency import VnidropCore

enum CoreNetworkLifecycleError: Error, Equatable, LocalizedError, Sendable {
	case transitionInProgress
	case activeNetworkWork

	var errorDescription: String? {
		switch self {
		case .transitionInProgress: return "A network restart is already in progress."
		case .activeNetworkWork: return "Stop active transfers and shares before restarting the network."
		}
	}
}

enum CoreNetworkLifecycle {
	nonisolated static func requireIdle(_ obligations: RuntimeObligationFactsModel) throws {
		guard !obligations.requiresRuntime else {
			throw CoreNetworkLifecycleError.activeNetworkWork
		}
	}
}

protocol CoreBindingFactory: Sendable {
	func initialize(
		appDataDir: String,
		eventSink: CoreEventSink,
		networkConfiguration: RelayConfiguration
	) throws -> VnidropCore
	func resetUnrecoverableIdentity(
		appDataDir: String,
		eventSink: CoreEventSink,
		networkConfiguration: RelayConfiguration
	) throws -> VnidropCore
}

struct NativeCoreBindingFactory: CoreBindingFactory {
	private func nativeConfiguration(_ networkConfiguration: RelayConfiguration) -> CoreNetworkConfig {
		switch networkConfiguration.mode {
		case .automatic:
			return defaultCoreNetworkConfig()
		case .strictCustom:
			return CoreNetworkConfig(mode: .strictCustom, relayUrls: networkConfiguration.relayURLs)
		case .customWithDirectFallback:
			return CoreNetworkConfig(mode: .customWithDirectFallback, relayUrls: networkConfiguration.relayURLs)
		case .localOnly:
			return CoreNetworkConfig(mode: .localOnly, relayUrls: [])
		}
	}

	func initialize(
		appDataDir: String,
		eventSink: CoreEventSink,
		networkConfiguration: RelayConfiguration
	) throws -> VnidropCore {
		let core = try VnidropCore.initializeWithLimitsAndNetworkConfig(
			appDataDir: appDataDir,
			eventSink: eventSink,
			limits: defaultCoreLimits(),
			networkConfig: nativeConfiguration(networkConfiguration)
		)
		Self.describeDevice(to: core)
		return core
	}

	private static func describeDevice(to core: VnidropCore) {
		core.setDevicePlatform(platform: devicePlatform)
		core.setDeviceFormFactor(formFactor: LocalDeviceShape.formFactor)
	}

	/// What peers are told this device is. The iPhone app can also run on an
	/// Apple-silicon Mac, where it should say Mac.
	static var devicePlatform: DevicePlatform {
		#if os(macOS)
		return .macos
		#else
		return ProcessInfo.processInfo.isiOSAppOnMac ? .macos : .ios
		#endif
	}

	func resetUnrecoverableIdentity(
		appDataDir: String,
		eventSink: CoreEventSink,
		networkConfiguration: RelayConfiguration
	) throws -> VnidropCore {
		let core = try VnidropCore.resetUnrecoverableIdentityWithLimitsAndNetworkConfig(
			appDataDir: appDataDir,
			eventSink: eventSink,
			limits: defaultCoreLimits(),
			networkConfig: nativeConfiguration(networkConfiguration)
		)
		Self.describeDevice(to: core)
		return core
	}
}

/// Swift port of `core/CoreRepository.kt`. Owns the `VnidropCore` handle, maps the
/// generated UniFFI records into app domain models, publishes an observable
/// `CoreState`, and emits coalesced `CoreSignal`s from the event sink.
///
/// UniFFI calls block (the core drives its own runtime via `block_on`), so they
/// run on a background queue and results are hopped back to the main actor.
@MainActor
final class CoreRepository: ObservableObject, CoreGateway {
	@Published private(set) var state = CoreState()
	private let startFailureSubject = PassthroughSubject<Error, Never>()
	var startFailures: AnyPublisher<Error, Never> { startFailureSubject.eraseToAnyPublisher() }
	var isStarting: Bool { isRestarting }
	var statePublisher: AnyPublisher<CoreState, Never> { $state.eraseToAnyPublisher() }

	private let signalsSubject = PassthroughSubject<CoreSignal, Never>()
	/// Coalesced change hints; subscribe to react to approval/history/transfer changes.
	var signals: AnyPublisher<CoreSignal, Never> { signalsSubject.eraseToAnyPublisher() }

	private let coreStorage = Mutex<VnidropCore?>(nil)
	private nonisolated var core: VnidropCore? {
		get { coreStorage.withLock { $0 } }
		set { coreStorage.withLock { $0 = newValue } }
	}
	// Core calls run through `dispatcher` (see runCore/runInterrupt); the factory
	// and transition flag drive relay-aware (re)initialization.
	private let dispatcher = CoreDispatcher()
	private let coreFactory: any CoreBindingFactory
	private var isRestarting = false
	private var shutdownTask: Task<Void, Never>?
	private var isNetworkTransitionInProgress: Bool { isRestarting || shutdownTask != nil }
	private var activeReceiveCalls = 0
	private var nextSnapshotRequest = 0
	private var appliedSnapshotRequest = 0
	private var senderProgressRead: Task<Void, Never>?
	private var senderProgressStale = false
	private lazy var sink = RepositoryEventSink { [weak self] event in
		Task { @MainActor in self?.handle(event: event) }
	}

	private nonisolated static let maxEvents = 200

	init(coreFactory: any CoreBindingFactory = NativeCoreBindingFactory()) {
		self.coreFactory = coreFactory
	}

	// MARK: - Lifecycle

	func initialize(
		appDataDir: String,
		networkConfiguration: RelayConfiguration
	) async -> Result<Void, Error> {
		await restart(appDataDir: appDataDir, networkConfiguration: networkConfiguration, clearingCache: false)
	}

	private func restart(appDataDir: String, networkConfiguration: RelayConfiguration, clearingCache: Bool) async -> Result<Void, Error> {
		guard !isNetworkTransitionInProgress else {
			return .failure(CoreNetworkLifecycleError.transitionInProgress)
		}
		guard activeReceiveCalls == 0 else {
			return .failure(CoreNetworkLifecycleError.activeNetworkWork)
		}
		isRestarting = true
		defer { isRestarting = false }

		let result = await runCore { [sink] in
			if let existing = self.core {
				try CoreNetworkLifecycle.requireIdle(existing.runtimeObligationFacts().toModel())
				existing.shutdown()
				self.core = nil
			}
			let cleanup = Result { if clearingCache { _ = try clearInactiveTransferCache(appDataDir: appDataDir) } }
			let created = try self.coreFactory.initialize(
				appDataDir: appDataDir,
				eventSink: sink,
				networkConfiguration: networkConfiguration
			)
			self.core = created
			return (created, cleanup)
		}
		switch result {
		case .success(let (created, cleanup)):
			_ = await refresh()
			guard shutdownTask == nil, core === created else {
				return .failure(CoreNetworkLifecycleError.transitionInProgress)
			}
			self.state.isInitialized = true
			return cleanup
		case .failure(let error):
			if error as? CoreNetworkLifecycleError != .activeNetworkWork {
				self.state = CoreState()
				startFailureSubject.send(error)
			}
			return .failure(error)
		}
	}

	func resetUnrecoverableIdentity(
		appDataDir: String,
		networkConfiguration: RelayConfiguration
	) async -> Result<Void, Error> {
		guard !isNetworkTransitionInProgress else {
			return .failure(CoreNetworkLifecycleError.transitionInProgress)
		}
		guard activeReceiveCalls == 0 else {
			return .failure(CoreNetworkLifecycleError.activeNetworkWork)
		}
		isRestarting = true
		defer { isRestarting = false }
		let result = await runCore { [sink] in
			let created = try self.coreFactory.resetUnrecoverableIdentity(
				appDataDir: appDataDir,
				eventSink: sink,
				networkConfiguration: networkConfiguration
			)
			self.core = created
			return created
		}
		switch result {
		case .success(let created):
			_ = await refresh()
			guard shutdownTask == nil, core === created else {
				return .failure(CoreNetworkLifecycleError.transitionInProgress)
			}
			state.isInitialized = true
			return .success(())
		case .failure(let error):
			state = CoreState()
			startFailureSubject.send(error)
			return .failure(error)
		}
	}

	func shutdown() async {
		if let shutdownTask {
			await shutdownTask.value
			return
		}
		let task = Task {
			_ = await runCore {
				let stopped = self.core
				self.core = nil
				stopped?.shutdown()
			}
			state = CoreState()
		}
		shutdownTask = task
		await task.value
		shutdownTask = nil
	}

	// MARK: - Share

	func shareSources(
		_ sources: [ShareSource],
		transferName: String,
		senderName: String,
		accessPolicy: ShareAccessPolicy
	) async -> Result<Share, Error> {
		guard !isNetworkTransitionInProgress else {
			return .failure(CoreNetworkLifecycleError.transitionInProgress)
		}
		guard !sources.isEmpty else {
			return .failure(InvitationError.shareEmpty)
		}
		let result = await runCore {
			let active = try self.requireCore()
			let share = try active.shareFiles(
				sources: sources,
				metadata: ShareMetadataInput(
					transferId: Self.nextTransferId(),
					transferName: transferName.isEmpty ? nil : transferName,
					senderName: senderName.isEmpty ? nil : senderName,
					accessMode: accessPolicy.toNative()
				)
			)
			return (active, share.toModel())
		}
		if case .success(let (active, share)) = result {
			_ = await refresh()
			if shutdownTask == nil, core === active { state.lastShare = share }
		}
		return result.map { $0.1 }
	}

	// MARK: - Inspect / Receive

	func inspectTicket(_ ticket: String) async -> Result<TicketInspectionModel, Error> {
		await runCore {
			try self.requireCore().inspectTicket(ticket: ticket).toModel()
		}.map { inspection in
			self.state.lastInspection = inspection
			return inspection
		}
	}

	func receive(ticket: String, outputDir: String, receiverName: String) async -> Result<Void, Error> {
		let result = await runReceive { core in
			try core.receive(
				ticket: ticket,
				outputDir: outputDir,
				receiverName: receiverName.isEmpty ? nil : receiverName
			)
		}
		if case .success = result { _ = await refresh() }
		return result
	}

	/// Receive into a security-scoped directory URL, holding access while the core
	/// streams (mirrors `receiveIntoSecurityScopedDirectory`).
	func receiveIntoSecurityScopedDirectory(
		ticket: String,
		outputDirectoryUrl: String,
		receiverName: String
	) async -> Result<Void, Error> {
		let result = await runReceive { core in
			try withSecurityScopedAccess(pathOrUrl: outputDirectoryUrl) {
				try core.receive(
					ticket: ticket,
					outputDir: outputDirectoryUrl,
					receiverName: receiverName.isEmpty ? nil : receiverName
				)
			}
		}
		if case .success = result { _ = await refresh() }
		return result
	}

	// MARK: - Lifecycle actions

	func cancel(transferId: UInt64) async -> Result<Void, Error> {
		let result = await runInterrupt {
			try self.requireCore().cancelTransfer(transferId: transferId)
		}
		if case .success = result { _ = await refresh() }
		return result
	}

	func setAccessPolicy(transferId: UInt64, policy: ShareAccessPolicy) async -> Result<Void, Error> {
		let result = await runCore {
			try self.requireCore().setTransferAccessMode(transferId: transferId, mode: policy.toNative())
		}
		if case .success = result { _ = await refresh() }
		return result
	}

	func delete(transferId: UInt64) async -> Result<Void, Error> {
		let result = await runCore {
			try self.requireCore().deleteTransfer(transferId: transferId)
		}
		if case .success = result {
			_ = await refresh()
			self.signalsSubject.send(.approvalChanged(transferId: transferId))
			self.signalsSubject.send(.receiverHistoryChanged(transferId: transferId))
		}
		return result
	}

	func deleteTerminalTransferHistory(appDataDir: String, networkConfiguration: RelayConfiguration) async -> Result<Void, Error> {
		let result = await runCore {
			try self.requireCore().deleteTerminalTransferHistory()
		}
		switch result {
		case .failure(let error): return .failure(error)
		case .success(false): return .success(())
		case .success(true):
			let cleanup = await restart(appDataDir: appDataDir, networkConfiguration: networkConfiguration, clearingCache: true)
			if case .failure(let error) = cleanup, error as? CoreNetworkLifecycleError == .activeNetworkWork { return .success(()) }
			return cleanup
		}
	}

	func clearReceiveHistory() async -> Result<UInt64, Error> {
		let result = await runCore {
			try self.requireCore().deleteReceiveHistory()
		}
		if case .success = result { _ = await refresh() }
		return result
	}

	func storageUsage() async -> Result<CoreStorageUsageModel, Error> {
		await runCore {
			let usage = try self.requireCore().storageUsage()
			return CoreStorageUsageModel(
				blobStoreBytes: usage.blobStoreBytes,
				appDataBytes: usage.databaseBytes + usage.logsBytes + usage.previewsBytes + usage.otherCoreBytes
			)
		}
	}

	func receivedArtifacts() async -> Result<[ReceivedArtifactModel], Error> {
		await runCore {
			try self.requireCore().listReceivedArtifacts().compactMap { artifact in
				guard artifact.locatorKind == .filesystemPath else { return nil }
				return ReceivedArtifactModel(transferLocalId: artifact.transferLocalId, locator: artifact.locator, logicalSize: artifact.logicalSize)
			}
		}
	}

	func transferFiles(transferId: UInt64) async -> Result<[TransferFileModel], Error> {
		await runCore {
			try self.requireCore().listTransferFiles(transferId: transferId).map {
				TransferFileModel(name: $0.relativePath, size: $0.size)
			}
		}
	}

	// Approval deadlines keep running during a local import. Both the
	// pending read and the response must be able to pass the serial queue.
	func receiverRequests(transferId: UInt64) async -> Result<[ReceiverRequestModel], Error> {
		await runInterrupt {
			try self.requireCore().listReceiverRequests(transferId: transferId).map { $0.toModel() }
		}
	}

	func respondReceiverRequest(
		requestId: String,
		accepted: Bool,
		reason: String? = nil
	) async -> Result<Void, Error> {
		await runInterrupt {
			try self.requireCore().respondReceiverRequest(requestId: requestId, accepted: accepted, reason: reason)
		}
	}

	func refresh() async -> Result<Void, Error> {
		nextSnapshotRequest += 1
		let request = nextSnapshotRequest
		return await runInterrupt { self.readSnapshot() }.map { snapshot in
			if let snapshot, self.shutdownTask == nil, self.core === snapshot.core,
				request > self.appliedSnapshotRequest {
				self.appliedSnapshotRequest = request
				self.applySnapshot(snapshot)
			}
		}
	}
	// MARK: - Saved devices

	// The saved-device snapshot reads these in sequence. A single queued
	// read would put the entire approval path behind a long-running import.
	func listPairingEligibilities() async -> Result<[PairingEligibilityModel], Error> {
		await runInterrupt { try self.requireCore().listPairingEligibilities().map { $0.toModel() } }
	}

	func declinePairingEligibility(peerEndpointId: String) async -> Result<Void, Error> {
		await runCore { try self.requireCore().declinePairingEligibility(peerEndpointId: peerEndpointId) }
	}

	func requestSavedDevicePairing(peerEndpointId: String) async -> Result<Bool, Error> {
		await runCore { try self.requireCore().requestSavedDevicePairing(peerEndpointId: peerEndpointId) }
	}

	func respondToDevicePairing(peerEndpointId: String, accepted: Bool) async -> Result<Bool, Error> {
		await runInterrupt {
			try self.requireCore().respondToDevicePairing(peerEndpointId: peerEndpointId, accepted: accepted)
		}
	}

	func listDeviceRelationships() async -> Result<[DeviceRelationshipModel], Error> {
		await runInterrupt { try self.requireCore().listDeviceRelationships().map { $0.toModel() } }
	}

	func listSavedDevices() async -> Result<[SavedDeviceModel], Error> {
		await runInterrupt { try self.requireCore().listSavedDevices().map { $0.toModel() } }
	}

	func setSavedDeviceLabel(peerEndpointId: String, label: String?) async -> Result<Void, Error> {
		await runCore { try self.requireCore().setSavedDeviceLabel(peerEndpointId: peerEndpointId, label: label) }
	}

	func forgetSavedDevice(peerEndpointId: String) async -> Result<Void, Error> {
		// Forget cancels the peer's active/resumable targeted transfers, so it can
		// run while one is streaming on the serial lane — same reasoning as `cancel`.
		await runInterrupt { try self.requireCore().forgetSavedDevice(peerEndpointId: peerEndpointId) }
	}

	func blockDevice(peerEndpointId: String) async -> Result<Void, Error> {
		// Block is immediate and identity-wide, cancelling traffic in flight.
		await runInterrupt { try self.requireCore().blockDevice(peerEndpointId: peerEndpointId) }
	}

	func unblockDevice(peerEndpointId: String) async -> Result<Void, Error> {
		await runCore { try self.requireCore().unblockDevice(peerEndpointId: peerEndpointId) }
	}

	func listBlockedDevices() async -> Result<[String], Error> {
		await runInterrupt { try self.requireCore().listBlockedDevices() }
	}

	// MARK: - Targeted transfers

	func listPendingTargetedOffers() async -> Result<[PendingTargetedOfferModel], Error> {
		// `listPendingTargetedOffers` is itself non-throwing, but `requireCore` is.
		await runInterrupt { try self.requireCore().listPendingTargetedOffers().map { $0.toModel() } }
	}

	func respondToTargetedOffer(
		transferId: String,
		accepted: Bool
	) async -> Result<TargetedOfferResponseModel, Error> {
		await runInterrupt {
			try self.requireCore()
				.respondToTargetedOffer(transferId: transferId, accepted: accepted)
				.toModel()
		}
	}

	func newTargetedTransferPreparation(
		receiverEndpointId: String
	) async -> Result<any TargetedTransferPreparationGateway, Error> {
		guard !isNetworkTransitionInProgress else {
			return .failure(CoreNetworkLifecycleError.transitionInProgress)
		}
		let result: Result<TargetedTransferPreparation, Error> = await runCore {
			try self.requireCore().newTargetedTransferPreparation(
				receiverEndpointId: receiverEndpointId
			)
		}
		return result.map { CoreTargetedTransferPreparation(native: $0, dispatcher: dispatcher) }
	}

	func runtimeObligationFacts() async -> Result<RuntimeObligationFactsModel, Error> {
		await runInterrupt { try self.requireCore().runtimeObligationFacts().toModel() }
	}

	func listTargetedTransfers() async -> Result<[TargetedTransferModel], Error> {
		await runInterrupt { try self.requireCore().listTargetedTransfers().map { $0.toModel() } }
	}

	func receiveTargetedTransfer(
		transferId: String,
		outputDirectoryUrl: String
	) async -> Result<Void, Error> {
		await runReceive { core in
			try withSecurityScopedAccess(pathOrUrl: outputDirectoryUrl) {
				try core.receiveTargetedTransfer(
					transferId: transferId,
					outputDir: outputDirectoryUrl
				)
			}
		}
	}

	func resumeTargetedTransfer(
		id: String,
		outputDirectoryUrl: String
	) async -> Result<Void, Error> {
		await runReceive { core in
			try withSecurityScopedAccess(pathOrUrl: outputDirectoryUrl) {
				try core.resumeTargetedTransfer(id: id, outputDir: outputDirectoryUrl)
			}
		}
	}

	func cancelTargetedTransfer(id: String) async -> Result<Void, Error> {
		await runInterrupt { try self.requireCore().cancelTargetedTransfer(id: id) }
	}

	func deleteTargetedTransfer(id: String) async -> Result<Void, Error> {
		await runCore { try self.requireCore().deleteTargetedTransfer(id: id) }
	}

	// MARK: - Event sink handling (ported from CoreRepository.sink)

	private func handle(event: CoreEvent) {
		let model = event.toModel()
		var events = state.events
		events.insert(model, at: 0)
		if events.count > Self.maxEvents { events = Array(events.prefix(Self.maxEvents)) }
		state.events = events
		if model.movesSenderProgress { scheduleSenderProgressRead() }

		// Saved-device events carry no invitation `transferId` and must be
		// dispatched before the guard below. Both are refresh wake-ups: the
		// consumer re-reads durable state rather than trusting the event payload.
		switch model.eventPhase {
		case .pairing:
			signalsSubject.send(.pairingChanged)
			return
		case .targetedTransfer:
			signalsSubject.send(.targetedTransferChanged)
			return
		case .runtimeObligation:
			signalsSubject.send(.runtimeObligationChanged)
			return
		default:
			break
		}

		guard let transferId = model.transferId else { return }
		switch model.phase {
		case "approval", "access": signalsSubject.send(.approvalChanged(transferId: transferId))
		case "delivery": signalsSubject.send(.receiverHistoryChanged(transferId: transferId))
		default: break
		}
		if model.shouldRefreshTransfers {
			let receiveStarted = model.eventDirection == .receive && model.eventPhase == .lifecycle
				&& model.eventKind == .started
			signalsSubject.send(.transfersChanged(transferId: transferId, receiveStarted: receiveStarted))
		}
	}

	// MARK: - Internals

	/// Snapshot of the values read from the core in one pass.
	private struct CoreSnapshot: Sendable {
		let core: VnidropCore
		let status: CoreStatus
		let transfers: [Transfer]
		let events: [CoreEventModel]
	}

	/// Reads the current core state. Safe to call off the main actor (pure core
	/// FFI reads); does not touch `@Published` state.
	private nonisolated func readSnapshot() -> CoreSnapshot? {
		guard let core = self.core else { return nil }
		let status = core.status()
		let transfers = (try? core.listTransfers())?.map { $0.toModel() } ?? []
		let events = (try? core.listEvents(transferId: nil))?.prefix(Self.maxEvents).map { $0.toModel() } ?? []
		return CoreSnapshot(
			core: core,
			status: CoreStatus(
				endpointId: status.endpointId,
				activeTransfers: status.activeTransfers,
				activeShares: status.activeShares
			),
			transfers: transfers,
			events: Array(events)
		)
	}

	/// Provider events only say a request moved or ended; the samples come from the
	/// core, read at most every 250 ms. A request leaves the core's list after its last
	/// transfer event, and the obligation event that follows triggers the read that
	/// clears it.
	private func scheduleSenderProgressRead() {
		senderProgressStale = true
		guard senderProgressRead == nil else { return }
		senderProgressRead = Task { [weak self] in
			while let self, self.senderProgressStale, !Task.isCancelled {
				self.senderProgressStale = false
				let read = await self.runInterrupt { try self.requireCore().listSenderProgress() }
				if case .success(let samples) = read, self.shutdownTask == nil {
					self.state.senderProgress = samples.map { $0.toModel() }
				}
				try? await Task.sleep(for: .milliseconds(250))
			}
			self?.senderProgressRead = nil
		}
	}

	/// Applies a snapshot to `@Published state`. Must run on the main actor.
	private func applySnapshot(_ snapshot: CoreSnapshot) {
		state.status = snapshot.status
		state.transfers = snapshot.transfers
		state.events = snapshot.events
	}

	private nonisolated func requireCore() throws -> VnidropCore {
		guard let core = self.core else {
			throw InvitationError.coreNotInitialized
		}
		return core
	}

	/// Runs a blocking core call off the main actor and hops the result back.
	private nonisolated func runCore<T: Sendable>(_ block: @escaping @Sendable () throws -> T) async -> Result<T, Error> {
		await dispatcher.run(block)
	}

	/// Runs a core call that can overlap reads, transfers, and cancellation.
	private nonisolated func runInterrupt<T: Sendable>(_ block: @escaping @Sendable () throws -> T) async -> Result<T, Error> {
		await dispatcher.runInterrupt(block)
	}

	private func runReceive(
		_ block: @escaping @Sendable (VnidropCore) throws -> Void
	) async -> Result<Void, Error> {
		guard !isNetworkTransitionInProgress else {
			return .failure(CoreNetworkLifecycleError.transitionInProgress)
		}
		let active: VnidropCore
		do { active = try requireCore() } catch { return .failure(error) }
		// A restart must see the receive even before its native call starts.
		activeReceiveCalls += 1
		defer { activeReceiveCalls -= 1 }
		return await runInterrupt { try block(active) }
	}

	private nonisolated static func nextTransferId() -> UInt64 {
		UInt64.random(in: 1...UInt64(Int64.max))
	}
}

@MainActor
private final class CoreTargetedTransferPreparation: TargetedTransferPreparationGateway {
	private var native: TargetedTransferPreparation?
	private let dispatcher: CoreDispatcher

	init(native: TargetedTransferPreparation, dispatcher: CoreDispatcher) {
		self.native = native
		self.dispatcher = dispatcher
	}

	func send(
		sources: [ShareSource],
		transferName: String?
	) async -> Result<TargetedTransferModel, Error> {
		guard !sources.isEmpty else { return .failure(InvitationError.shareEmpty) }
		guard let native else { return .failure(InvitationError.coreNotInitialized) }
		return await dispatcher.run {
			try native.send(sources: sources, transferName: transferName).toModel()
		}
	}

	func stop() async -> Result<TargetedPreparationStopOutcomeModel, Error> {
		guard let native else { return .success(.alreadyTerminal) }
		return await dispatcher.runInterrupt { try native.stop().toModel() }
	}

	func close() {
		native = nil
	}
}

/// Event sink bridged to the repository. `onEvent` is invoked on core-owned
/// threads; the handler hops to the main actor.
private final class RepositoryEventSink: CoreEventSink, @unchecked Sendable {
	private let handler: @Sendable (CoreEvent) -> Void
	init(handler: @escaping @Sendable (CoreEvent) -> Void) { self.handler = handler }
	func onEvent(event: CoreEvent) { handler(event) }
}

/// Runs `body` while holding security-scoped access to a bookmarked URL/path.
private func withSecurityScopedAccess<T>(pathOrUrl: String, _ body: () throws -> T) throws -> T {
	let url = URL(string: pathOrUrl) ?? URL(fileURLWithPath: pathOrUrl)
	let started = url.startAccessingSecurityScopedResource()
	defer { if started { url.stopAccessingSecurityScopedResource() } }
	return try body()
}

// MARK: - Mapping (ported from CoreRepository.kt)

private extension CoreEvent {
	func toModel() -> CoreEventModel {
		CoreEventModel(
			id: id, revision: revision, timestamp: timestamp, scope: scope, transferId: transferId,
			direction: direction, phase: phase, kind: kind, dataJson: dataJson
		)
	}
}

private let refreshPhases: Set<EventPhase> = [.lifecycle, .error, .ticket, .importing, .download, .export, .handshake]
private let refreshKinds: Set<EventKind> = [
	.started, .done, .created, .failed, .cancelled, .shareStopped, .foundCollection, .connected,
]

private extension CoreEventModel {
	var shouldRefreshTransfers: Bool {
		guard let eventPhase, let eventKind else { return false }
		return refreshPhases.contains(eventPhase) && refreshKinds.contains(eventKind)
	}
}

extension ShareAccessPolicy {
	func toNative() -> TransferAccessMode {
		switch self {
		case .requireApproval: return .approvalRequired
		case .anyoneWithTransfer: return .public
		}
	}
}

private extension TransferAccessMode {
	func toModel() -> ShareAccessPolicy {
		switch self {
		case .approvalRequired: return .requireApproval
		case .public: return .anyoneWithTransfer
		}
	}
}

private extension StoredTransfer {
	func toModel() -> Transfer {
		Transfer(
			localId: localId,
			transferId: transferId,
			direction: Self.direction(direction),
			status: Self.status(status),
			peerId: peerId,
			transferName: transferName,
			contentHash: contentHash,
			fileCount: fileCount,
			totalSize: totalSize,
			ticket: ticket,
			accessPolicy: accessMode.toModel(),
			createdAt: createdAt,
			updatedAt: updatedAt
		)
	}

	static func direction(_ raw: String) -> TransferDirection {
		switch raw {
		case "send": return .send
		case "receive": return .receive
		default: return .send
		}
	}

	static func status(_ raw: String) -> TransferStatus {
		switch raw {
		case "importing": return .importing
		case "sharing": return .sharing
		case "receiving": return .receiving
		case "done": return .done
		case "failed": return .failed
		case "cancelled": return .cancelled
		case "stopped": return .stopped
		default: return .failed
		}
	}
}

private extension ShareResult {
	func toModel() -> Share {
		Share(
			transferId: transferId, ticket: ticket, transferName: transferName,
			contentHash: hash, fileCount: fileCount, totalSize: totalSize
		)
	}
}

private extension TicketInspection {
	func toModel() -> TicketInspectionModel {
		TicketInspectionModel(kind: kind, metadata: metadata.toModel())
	}
}

private extension TransferMetadata {
	func toModel() -> TransferMetadataModel {
		TransferMetadataModel(
			transferId: transferId, transferName: transferName, senderName: senderName,
			senderPlatform: senderPlatform.toModel(), senderFormFactor: senderFormFactor.toModel(),
			contentHash: contentHash, fileCount: fileCount, totalSize: totalSize
		)
	}
}

// MARK: - Saved-device mapping (ported from CoreRepository.kt)

private extension DeviceFormFactor {
	func toModel() -> DeviceFormFactorModel {
		switch self {
		case .unknown: return .unknown
		case .phone: return .phone
		case .tablet: return .tablet
		case .laptop: return .laptop
		case .desktop: return .desktop
		}
	}
}

private extension DevicePlatform {
	func toModel() -> DevicePlatformModel {
		switch self {
		case .unknown: return .unknown
		case .android: return .android
		case .ios: return .ios
		case .macos: return .macos
		case .linux: return .linux
		case .windows: return .windows
		}
	}
}

private extension SavedDevice {
	func toModel() -> SavedDeviceModel {
		SavedDeviceModel(
			endpointId: endpointId, localLabel: localLabel, remoteDisplayName: remoteDisplayName,
			remotePlatform: remotePlatform.toModel(), remoteFormFactor: remoteFormFactor.toModel(),
			createdAt: createdAt, lastAuthenticatedAt: lastAuthenticatedAt
		)
	}
}

private extension DeviceRelationshipState {
	func toModel() -> DeviceRelationshipStateModel {
		switch self {
		case .pendingOutgoing: return .pendingOutgoing
		case .pendingIncoming: return .pendingIncoming
		case .saved: return .saved
		case .revoked: return .revoked
		case .blocked: return .blocked
		}
	}
}

private extension DeviceRelationship {
	func toModel() -> DeviceRelationshipModel {
		DeviceRelationshipModel(
			remoteEndpointId: remoteEndpointId, state: state.toModel(), generation: generation,
			minimumProtocolVersion: minimumProtocolVersion, createdAt: createdAt, updatedAt: updatedAt,
			remoteDisplayName: remoteDisplayName, remotePlatform: remotePlatform.toModel(),
			remoteFormFactor: remoteFormFactor.toModel()
		)
	}
}

private extension PairingEligibilitySummary {
	func toModel() -> PairingEligibilityModel {
		PairingEligibilityModel(
			peerEndpointId: peerEndpointId, remoteDisplayName: remoteDisplayName,
			remotePlatform: remotePlatform.toModel(), remoteFormFactor: remoteFormFactor.toModel(),
			sessionId: sessionId,
			protocolVersion: protocolVersion, createdAt: createdAt, expiresAt: expiresAt
		)
	}
}

private extension PendingTargetedOffer {
	func toModel() -> PendingTargetedOfferModel {
		PendingTargetedOfferModel(
			transferId: transferId, senderEndpointId: senderEndpointId,
			receiverEndpointId: receiverEndpointId, manifestId: manifestId, contentHash: contentHash,
			transferName: transferName, fileCount: fileCount, totalSize: totalSize,
			protocolVersion: protocolVersion, receivedAt: receivedAt
		)
	}
}

private extension TargetedTransferState {
	func toModel() -> TargetedTransferStateModel {
		switch self {
		case .preparing: return .preparing
		case .offering: return .offering
		case .awaitingApproval: return .awaitingApproval
		case .approved: return .approved
		case .connecting: return .connecting
		case .transferring: return .transferring
		case .interrupted: return .interrupted
		case .completed: return .completed
		case .declined: return .declined
		case .cancelled: return .cancelled
		case .failed: return .failed
		case .deleted: return .deleted
		}
	}
}

private extension TargetedTransfer {
	func toModel() -> TargetedTransferModel {
		TargetedTransferModel(
			id: id, role: role.toModel(),
			senderEndpointId: senderEndpointId, receiverEndpointId: receiverEndpointId,
			manifestId: manifestId, transferName: transferName, fileCount: fileCount,
			totalSize: totalSize, verifiedBytes: verifiedBytes, state: state.toModel(),
			createdAt: createdAt, updatedAt: updatedAt
		)
	}
}

private extension TargetedTransferRole {
	func toModel() -> TargetedTransferRoleModel {
		switch self {
		case .sender: return .sender
		case .receiver: return .receiver
		}
	}
}

private extension RuntimeObligationFacts {
	func toModel() -> RuntimeObligationFactsModel {
		RuntimeObligationFactsModel(
			activeInvitationTransfers: activeInvitationTransfers,
			invitationProviderAvailability: invitationProviderAvailability,
			targetedPreparations: targetedPreparations,
			activeTargetedTransfers: activeTargetedTransfers,
			targetedProviderAvailability: targetedProviderAvailability,
			activeOutgoingRequests: activeOutgoingRequests
		)
	}
}

private extension TargetedPreparationStopOutcome {
	func toModel() -> TargetedPreparationStopOutcomeModel {
		switch self {
		case .preparationStopped: return .preparationStopped
		case .transferAbandoned: return .transferAbandoned
		case .transferCancelled: return .transferCancelled
		case .alreadyTerminal: return .alreadyTerminal
		}
	}
}

private extension TargetedOfferResponse {
	func toModel() -> TargetedOfferResponseModel {
		switch self {
		case .approved(let transferId): return .approved(transferId: transferId)
		case .declined: return .declined
		case .alreadySettled(let transferId): return .alreadySettled(transferId: transferId)
		}
	}
}

private extension ReceiverRequest {
	func toModel() -> ReceiverRequestModel {
		ReceiverRequestModel(
			id: id, transferId: transferId, remoteEndpointId: remoteEndpointId,
			transferName: transferName, receiverName: receiverName, receiverDeviceName: receiverDeviceName,
			receiverPlatform: receiverPlatform.toModel(), receiverFormFactor: receiverFormFactor.toModel(),
			appVersion: appVersion, status: Self.status(status), reason: reason,
			requestedAt: requestedAt, respondedAt: respondedAt, completedAt: completedAt, progressKey: receiverProgressKey(endpointId: remoteEndpointId)
		)
	}

	static func status(_ raw: String) -> ReceiverDeliveryStatus {
		switch raw {
		case "requested": return .requested
		case "accepted": return .accepted
		case "refused": return .refused
		case "expired": return .expired
		case "completed": return .completed
		case "failed": return .failed
		default: return .unknown
		}
	}
}

private extension CoreEventModel {
	var movesSenderProgress: Bool {
		(eventPhase == .transfer && eventDirection == .send) || eventPhase == .runtimeObligation
	}
}

private extension SenderProgress {
	func toModel() -> SenderProgressModel {
		let identity: TransferIdentityModel
		switch transfer {
		case .invitation(let id): identity = .invitation(id: id)
		case .targeted(let id): identity = .targeted(id: id)
		}
		return SenderProgressModel(
			transfer: identity, receiverKey: receiverKey,
			requestId: requestId, requestPayloadBytes: requestPayloadBytes
		)
	}
}
