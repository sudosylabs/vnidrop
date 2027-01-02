package com.vnidrop.app.core

import kotlinx.atomicfu.locks.SynchronizedObject
import kotlinx.atomicfu.locks.synchronized
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext
import kotlin.random.Random
import uniffi.vnidrop.CoreEvent
import uniffi.vnidrop.CoreEventSink
import uniffi.vnidrop.CoreNetworkConfig
import uniffi.vnidrop.CoreRelayMode
import uniffi.vnidrop.DeviceFormFactor
import uniffi.vnidrop.DevicePlatform
import uniffi.vnidrop.DeviceRelationship
import uniffi.vnidrop.DeviceRelationshipState
import uniffi.vnidrop.PairingEligibilitySummary
import uniffi.vnidrop.PendingTargetedOffer
import uniffi.vnidrop.ReceiveOutputSink
import uniffi.vnidrop.ReceiveOutputSinkV2
import uniffi.vnidrop.TargetedOutputVerifier
import uniffi.vnidrop.ReceiverRequest
import uniffi.vnidrop.RuntimeObligationFacts
import uniffi.vnidrop.SavedDevice
import uniffi.vnidrop.SenderProgress
import uniffi.vnidrop.TransferIdentity
import uniffi.vnidrop.ShareMetadataInput
import uniffi.vnidrop.ShareResult
import uniffi.vnidrop.ShareSource
import uniffi.vnidrop.SourceKind
import uniffi.vnidrop.StoredTransfer
import uniffi.vnidrop.TargetedOfferResponse
import uniffi.vnidrop.TargetedPreparationStopOutcome
import uniffi.vnidrop.TargetedTransfer
import uniffi.vnidrop.TargetedTransferPreparation
import uniffi.vnidrop.TargetedTransferRole
import uniffi.vnidrop.TargetedTransferState
import uniffi.vnidrop.TicketInspection
import uniffi.vnidrop.TransferMetadata
import uniffi.vnidrop.TransferAccessMode
import uniffi.vnidrop.VnidropCore
import uniffi.vnidrop.clearInactiveTransferCache
import uniffi.vnidrop.defaultCoreLimits
import uniffi.vnidrop.defaultCoreNetworkConfig

class CoreRepository internal constructor(
	private val dispatcher: CoroutineDispatcher = Dispatchers.IO,
	private val coreFactory: CoreFactory = ProtectedCoreFactory,
) : CoreGateway {
	private val _state = MutableStateFlow(CoreState())
	override val state: StateFlow<CoreState> = _state.asStateFlow()

	private val _signals = MutableSharedFlow<CoreSignal>(
		extraBufferCapacity = 64,
		onBufferOverflow = BufferOverflow.DROP_OLDEST,
	)
	override val signals: SharedFlow<CoreSignal> = _signals.asSharedFlow()

	private var core: VnidropCore? = null
	private var currentAppDataDir: String? = null
	private var currentRelaySettings = RelaySettings()
	private val lifecycleGate = CoreLifecycleGate()
	private val coreHandoff = SynchronizedObject()
	private var isShutDown = false

	private val sink = object : CoreEventSink {
		override fun onEvent(event: CoreEvent) {
			val model = event.toModel()
			_state.update { current -> current.copy(events = (listOf(model) + current.events).take(MaxEvents)) }
			for (signal in signalsForCoreEvent(model.phase, model.transferId)) {
				_signals.tryEmit(signal)
			}
			val transferId = model.transferId
			if (transferId != null && model.shouldRefreshTransfers()) {
				val receiveStarted = model.direction == "receive" && model.phase == "lifecycle" &&
					model.kind == "started"
				_signals.tryEmit(CoreSignal.TransfersChanged(transferId, receiveStarted))
			}
		}
	}

	override suspend fun initialize(appDataDir: String, relaySettings: RelaySettings): Result<Unit> =
		start(appDataDir, relaySettings, resetUnrecoverableIdentity = false)

	override suspend fun resetUnrecoverableIdentity(appDataDir: String, relaySettings: RelaySettings): Result<Unit> =
		start(appDataDir, relaySettings, resetUnrecoverableIdentity = true)

	private suspend fun start(appDataDir: String, relaySettings: RelaySettings, resetUnrecoverableIdentity: Boolean): Result<Unit> =
		runReconfiguration {
			val previousCore = core
			if (previousCore != null) {
				require(!previousCore.runtimeObligationFacts().toModel().requiresRuntime) {
					"Stop active transfers and shares before changing relay settings"
				}
			}
			_state.update { it.copy(isInitialized = false, status = null) }
			disposeCore(takeCore())
			publishCore(coreFactory.create(appDataDir, sink, relaySettings, resetUnrecoverableIdentity))
			currentAppDataDir = appDataDir
			currentRelaySettings = relaySettings
			refreshSnapshot(requireCore())
			_state.update { it.copy(isInitialized = true) }
		}

	override fun shutdown() {
		val activeCore = synchronized(coreHandoff) {
			isShutDown = true
			core.also { core = null }
		}
		disposeCore(activeCore)
		currentAppDataDir = null
		_state.value = CoreState()
	}

	override suspend fun sharePath(
		path: String,
		transferName: String,
		senderName: String,
		accessPolicy: ShareAccessPolicy,
	): Result<Share> =
		shareSources(
			sources = listOf(
				ShareSource(
					kind = SourceKind.PATH,
					value = path,
					displayName = null,
					isDirectory = false,
				),
			),
			transferName = transferName,
			senderName = senderName,
			accessPolicy = accessPolicy,
		)

	override suspend fun shareFileDescriptor(
		fd: Int,
		displayName: String,
		transferName: String,
		senderName: String,
		accessPolicy: ShareAccessPolicy,
	): Result<Share> =
		shareSources(
			sources = listOf(
				ShareSource(
					kind = SourceKind.FILE_DESCRIPTOR,
					value = fd.toString(),
					displayName = displayName.ifBlank { "transfer" },
					isDirectory = false,
				),
			),
			transferName = transferName,
			senderName = senderName,
			accessPolicy = accessPolicy,
		)

	override suspend fun inspectTicket(ticket: String): Result<TicketInspectionModel> = runCore { activeCore ->
		activeCore.inspectTicket(ticket).toModel().also { inspection ->
			_state.update { it.copy(lastInspection = inspection) }
		}
	}

	override suspend fun receive(ticket: String, outputDir: String, receiverName: String): Result<Unit> = runCore { activeCore ->
		activeCore.receive(ticket, outputDir, receiverName.ifBlank { null })
		refreshSnapshot(activeCore)
	}

	override suspend fun receiveWithOutputSink(
		ticket: String,
		outputSink: ReceiveOutputSink,
		receiverName: String,
	): Result<Unit> = runCore { activeCore ->
		activeCore.receiveWithOutputSink(ticket, outputSink, receiverName.ifBlank { null })
		refreshSnapshot(activeCore)
	}

	override suspend fun receiveWithOutputSinkV2(
		ticket: String,
		outputSink: ReceiveOutputSinkV2,
		receiverName: String,
	): Result<Unit> = runCore { activeCore ->
		if (outputSink is TargetedOutputVerifier) {
			activeCore.receiveWithResumableSink(ticket, outputSink, outputSink, receiverName.ifBlank { null })
		} else {
			activeCore.receiveWithOutputSinkV2(ticket, outputSink, receiverName.ifBlank { null })
		}
		refreshSnapshot(activeCore)
	}

	override suspend fun storageUsage(): Result<CoreStorageUsageModel> = runCore { activeCore ->
		val usage = activeCore.storageUsage()
		CoreStorageUsageModel(
			blobStoreBytes = usage.blobStoreBytes,
			databaseBytes = usage.databaseBytes,
			logsBytes = usage.logsBytes,
			previewsBytes = usage.previewsBytes,
			otherCoreBytes = usage.otherCoreBytes,
		)
	}

	override suspend fun clearTransferCache(): Result<ULong> = runReconfiguration {
		val activeCore = requireCore()
		require(!activeCore.runtimeObligationFacts().toModel().requiresRuntime) {
			"Wait for active transfers and shares to finish before clearing the transfer cache"
		}
		val appDataDir = requireNotNull(currentAppDataDir) { "Core data directory is unavailable" }
		val relaySettings = currentRelaySettings
		_state.update { it.copy(isInitialized = false, status = null) }
		disposeCore(takeCore())
		var reclaimed = 0UL
		try {
			reclaimed = clearInactiveTransferCache(appDataDir)
		} finally {
			publishCore(coreFactory.create(appDataDir, sink, relaySettings, resetUnrecoverableIdentity = false))
			refreshSnapshot(requireCore())
			_state.update { it.copy(isInitialized = true) }
		}
		reclaimed
	}

	private fun takeCore(): VnidropCore? = synchronized(coreHandoff) { core.also { core = null } }

	// Startup blocks for seconds, so shutdown can run while a core is still being created.
	// A core published after shutdown would never be disposed and would keep the
	// process-wide profile lock, so every later core in this process fails to start.
	private fun publishCore(created: VnidropCore) {
		val published = synchronized(coreHandoff) {
			if (!isShutDown) core = created
			!isShutDown
		}
		if (!published) {
			disposeCore(created)
			error("Core repository was shut down while the core was starting")
		}
	}

	private fun disposeCore(activeCore: VnidropCore?) {
		if (activeCore == null) return
		try {
			activeCore.shutdown()
		} finally {
			// UniFFI owns the Rust Arc; explicit disposal releases Windows file handles before cache deletion.
			activeCore.close()
		}
	}

	override suspend fun receivedArtifacts(): Result<List<ReceivedArtifactModel>> = runCore { activeCore ->
		activeCore.listReceivedArtifacts().map { artifact ->
			ReceivedArtifactModel(
				id = artifact.id,
				transferLocalId = artifact.transferLocalId,
				locator = artifact.locator,
				locatorKind = artifact.locatorKind,
				logicalSize = artifact.logicalSize,
			)
		}
	}

	override suspend fun cancel(transferId: ULong): Result<Unit> = runCore { activeCore ->
		activeCore.cancelTransfer(transferId)
		refreshSnapshot(activeCore)
	}

	override suspend fun delete(transferId: ULong): Result<Unit> = runCore { activeCore ->
		activeCore.deleteTransfer(transferId)
		refreshSnapshot(activeCore)
		_signals.tryEmit(CoreSignal.ApprovalChanged(transferId))
		_signals.tryEmit(CoreSignal.ReceiverHistoryChanged(transferId))
	}

	override suspend fun deleteTerminalTransferHistory(): Result<Boolean> = runCore { activeCore ->
		val canReclaimCache = activeCore.deleteTerminalTransferHistory()
		refreshSnapshot(activeCore)
		canReclaimCache
	}

	override suspend fun clearReceiveHistory(): Result<ULong> = runCore { activeCore ->
		val deleted = activeCore.deleteReceiveHistory()
		refreshSnapshot(activeCore)
		deleted
	}

	override suspend fun receiverRequests(transferId: ULong): Result<List<ReceiverRequestModel>> = runCore { activeCore ->
		activeCore.listReceiverRequests(transferId).map(ReceiverRequest::toModel)
	}

	override suspend fun respondReceiverRequest(
		requestId: String,
		accepted: Boolean,
		reason: String?,
	): Result<Unit> = runCore { activeCore ->
		activeCore.respondReceiverRequest(requestId, accepted, reason)
	}

	override suspend fun setTransferAccessPolicy(transferId: ULong, accessPolicy: ShareAccessPolicy): Result<Unit> =
		runCore { activeCore ->
			activeCore.setTransferAccessMode(transferId, accessPolicy.toNative())
			refreshSnapshot(activeCore)
		}

	override suspend fun refresh(): Result<Unit> = runCore(::refreshSnapshot)

	override suspend fun refreshSenderProgress(): Result<Unit> = runCore { activeCore ->
		val samples = activeCore.listSenderProgress().map(SenderProgress::toModel)
		_state.update { it.copy(senderProgress = samples) }
	}

	override suspend fun listPairingEligibilities(): Result<List<PairingEligibilityModel>> = runCore { activeCore ->
		activeCore.listPairingEligibilities().map { it.toModel() }
	}

	override suspend fun declinePairingEligibility(peerEndpointId: String): Result<Unit> = runCore { activeCore ->
		activeCore.declinePairingEligibility(peerEndpointId)
	}

	override suspend fun requestSavedDevicePairing(peerEndpointId: String): Result<Boolean> = runCore { activeCore ->
		activeCore.requestSavedDevicePairing(peerEndpointId)
	}

	override suspend fun respondToDevicePairing(peerEndpointId: String, accepted: Boolean): Result<Boolean> =
		runCore { activeCore ->
			activeCore.respondToDevicePairing(peerEndpointId, accepted)
		}

	override suspend fun listDeviceRelationships(): Result<List<DeviceRelationshipModel>> = runCore { activeCore ->
		activeCore.listDeviceRelationships().map { it.toModel() }
	}

	override suspend fun listSavedDevices(): Result<List<SavedDeviceModel>> = runCore { activeCore ->
		activeCore.listSavedDevices().map { it.toModel() }
	}

	override suspend fun setSavedDeviceLabel(peerEndpointId: String, label: String?): Result<Unit> = runCore { activeCore ->
		activeCore.setSavedDeviceLabel(peerEndpointId, label)
	}

	override suspend fun forgetSavedDevice(peerEndpointId: String): Result<Unit> = runCore { activeCore ->
		activeCore.forgetSavedDevice(peerEndpointId)
	}

	override suspend fun blockDevice(peerEndpointId: String): Result<Unit> = runCore { activeCore ->
		activeCore.blockDevice(peerEndpointId)
	}

	override suspend fun unblockDevice(peerEndpointId: String): Result<Unit> = runCore { activeCore ->
		activeCore.unblockDevice(peerEndpointId)
	}

	override suspend fun listBlockedDevices(): Result<List<String>> = runCore { activeCore ->
		activeCore.listBlockedDevices()
	}

	override suspend fun listPendingTargetedOffers(): Result<List<PendingTargetedOfferModel>> = runCore { activeCore ->
		activeCore.listPendingTargetedOffers().map { it.toModel() }
	}

	override suspend fun respondToTargetedOffer(
		transferId: String,
		accepted: Boolean,
	): Result<TargetedOfferResponseModel> = runCore { activeCore ->
		activeCore.respondToTargetedOffer(transferId, accepted).toModel()
	}

	override suspend fun newTargetedTransferPreparation(
		receiverEndpointId: String,
	): Result<TargetedTransferPreparationGateway> = runCore { activeCore ->
		CoreTargetedTransferPreparation(
			owner = activeCore,
			native = activeCore.newTargetedTransferPreparation(receiverEndpointId),
		)
	}

	override suspend fun runtimeObligationFacts(): Result<RuntimeObligationFactsModel> = runCore { activeCore ->
		activeCore.runtimeObligationFacts().toModel()
	}

	override suspend fun getTargetedTransfer(id: String): Result<TargetedTransferModel?> = runCore { activeCore ->
		activeCore.getTargetedTransfer(id)?.toModel()
	}

	override suspend fun listTargetedTransfers(): Result<List<TargetedTransferModel>> = runCore { activeCore ->
		activeCore.listTargetedTransfers().map { it.toModel() }
	}

	override suspend fun receiveTargetedTransfer(transferId: String, outputDir: String): Result<Unit> =
		runCore { activeCore ->
			activeCore.receiveTargetedTransfer(transferId, outputDir)
		}

	override suspend fun receiveTargetedTransferWithOutputSink(
		transferId: String,
		outputSink: ReceiveOutputSink,
	): Result<Unit> = runCore { activeCore ->
		activeCore.receiveTargetedTransferWithOutputSink(transferId, outputSink)
	}

	override suspend fun receiveTargetedTransferWithOutputSinkV2(
		transferId: String,
		outputSink: ReceiveOutputSinkV2,
	): Result<Unit> = runCore { activeCore ->
		if (outputSink is TargetedOutputVerifier) {
			activeCore.receiveTargetedTransferWithResumableSink(transferId, outputSink, outputSink)
		} else {
			activeCore.receiveTargetedTransferWithOutputSinkV2(transferId, outputSink)
		}
	}

	override suspend fun resumeTargetedTransfer(id: String, outputDir: String): Result<Unit> = runCore { activeCore ->
		activeCore.resumeTargetedTransfer(id, outputDir)
	}

	override suspend fun resumeTargetedTransferWithOutputSinkV2(
		id: String,
		outputSink: ReceiveOutputSinkV2,
	): Result<Unit> = runCore { activeCore ->
		if (outputSink is TargetedOutputVerifier) {
			activeCore.receiveTargetedTransferWithResumableSink(id, outputSink, outputSink)
		} else {
			activeCore.resumeTargetedTransferWithOutputSinkV2(id, outputSink)
		}
	}

	override suspend fun cancelTargetedTransfer(id: String): Result<Unit> = runCore { activeCore ->
		activeCore.cancelTargetedTransfer(id)
	}

	override suspend fun deleteTargetedTransfer(id: String): Result<Unit> = runCore { activeCore ->
		activeCore.deleteTargetedTransfer(id)
	}

	override suspend fun shareSources(
		sources: List<ShareSource>,
		transferName: String,
		senderName: String,
		accessPolicy: ShareAccessPolicy,
	): Result<Share> = runCore { activeCore ->
		require(sources.isNotEmpty()) { "Select at least one file to share" }
		withPlatformPathAccess(sources) {
			activeCore.shareFiles(
				sources = sources,
				metadata = ShareMetadataInput(
					transferId = nextTransferId(),
					transferName = transferName.ifBlank { null },
					senderName = senderName.ifBlank { null },
					accessMode = accessPolicy.toNative(),
				),
			).toModel()
		}.also { share ->
			refreshSnapshot(activeCore)
			_state.update { it.copy(lastShare = share) }
		}
	}

	private suspend fun <T> withPlatformPathAccess(
		sources: List<ShareSource>,
		index: Int = 0,
		block: suspend () -> T,
	): T {
		// SAF documents are opened lazily by the core. Avoid a recursive
		// access lease for each child of a large tree.
		var next = index
		while (next < sources.size && sources[next].kind == SourceKind.ANDROID_CONTENT_URI) next++
		if (next >= sources.size) return block()
		val source = sources[next]
		return withPlatformPathAccess(source.kind, source.value) {
			withPlatformPathAccess(sources, next + 1, block)
		}
	}

	private inner class CoreTargetedTransferPreparation(
		private val owner: VnidropCore,
		private val native: TargetedTransferPreparation,
	) : TargetedTransferPreparationGateway {
		override suspend fun send(
			sources: List<ShareSource>,
			transferName: String?,
		): Result<TargetedTransferModel> = runCore { activeCore ->
			check(activeCore === owner) { "The core changed during targeted transfer preparation" }
			require(sources.isNotEmpty()) { "Select at least one file to share" }
			withPlatformPathAccess(sources) {
				native.send(sources, transferName).toModel()
			}
		}

		override suspend fun stop(): Result<TargetedPreparationStopOutcomeModel> = runCore { activeCore ->
			check(activeCore === owner) { "The core changed during targeted transfer preparation" }
			native.stop().toModel()
		}

		override fun close() = native.close()
	}

	private fun refreshSnapshot(activeCore: VnidropCore) {
		// Native reads can block on the event queue. A concurrent callback may
		// retry update's lambda, so only merge immutable snapshots inside it.
		val before = _state.value.events
		val status = activeCore.status()
		val transfers = activeCore.listTransfers().map(StoredTransfer::toModel)
		val persisted = activeCore.listEvents(null).take(MaxEvents).map(CoreEvent::toModel)
		_state.update { current ->
			current.copy(
				status = CoreStatus(status.endpointId, status.activeTransfers, status.activeShares),
				transfers = transfers,
				events = (current.events.takeWhile { it.id != before.firstOrNull()?.id } + persisted).distinctBy { it.id }
					.sortedWith(compareByDescending<CoreEventModel> { it.timestamp }.thenByDescending { it.revision }).take(MaxEvents),
			)
		}
	}

	private suspend fun <T> runCore(block: suspend (VnidropCore) -> T): Result<T> =
		withContext(dispatcher) {
			try {
				Result.success(
					lifecycleGate.withCall(
						capture = ::requireCore,
						block = block,
					),
				)
			} catch (error: Throwable) {
				if (error is CancellationException) throw error
				Result.failure(error)
			}
		}

	private suspend fun <T> runReconfiguration(block: suspend () -> T): Result<T> =
		withContext(dispatcher) {
			try {
				Result.success(lifecycleGate.withReconfiguration(block))
			} catch (error: Throwable) {
				if (error is CancellationException) throw error
				Result.failure(error)
			}
		}

	private fun requireCore(): VnidropCore = core ?: error("Initialize the core first.")

	private fun nextTransferId(): ULong = Random.nextLong(1, Long.MAX_VALUE).toULong()

	private companion object {
		const val MaxEvents = 200
	}
}

internal fun interface CoreFactory {
	fun create(
		appDataDir: String,
		eventSink: CoreEventSink,
		relaySettings: RelaySettings,
		resetUnrecoverableIdentity: Boolean,
	): VnidropCore
}

private object ProtectedCoreFactory : CoreFactory {
	override fun create(
		appDataDir: String,
		eventSink: CoreEventSink,
		relaySettings: RelaySettings,
		resetUnrecoverableIdentity: Boolean,
	): VnidropCore = if (resetUnrecoverableIdentity) {
		VnidropCore.resetUnrecoverableIdentityWithLimitsAndNetworkConfig(
			appDataDir, eventSink, defaultCoreLimits(), relaySettings.toNative(),
		)
	} else {
		VnidropCore.initializeWithLimitsAndNetworkConfig(
			appDataDir, eventSink, defaultCoreLimits(), relaySettings.toNative(),
		)
	}.also {
		localAndroidDocuments()?.let(it::setAndroidDocuments)
		it.setDevicePlatform(localDevicePlatform())
		it.setDeviceFormFactor(localDeviceFormFactor())
	}
}

/** What peers are told this device is; the app knows it at build time. */
internal expect fun localDevicePlatform(): DevicePlatform

internal expect fun localAndroidDocuments(): uniffi.vnidrop.AndroidDocuments?

/** This device's shape, so peers can show a tablet as a tablet. */
internal expect fun localDeviceFormFactor(): DeviceFormFactor

private fun RelaySettings.toNative(): CoreNetworkConfig = when (mode) {
	RelayMode.Automatic -> defaultCoreNetworkConfig()
	RelayMode.StrictCustom -> CoreNetworkConfig(
		mode = CoreRelayMode.STRICT_CUSTOM,
		relayUrls = relayUrls,
	)
	RelayMode.CustomWithDirectFallback -> CoreNetworkConfig(
		mode = CoreRelayMode.CUSTOM_WITH_DIRECT_FALLBACK,
		relayUrls = relayUrls,
	)
	RelayMode.LocalOnly -> CoreNetworkConfig(
		mode = CoreRelayMode.LOCAL_ONLY,
		relayUrls = emptyList(),
	)
}

private fun CoreEvent.toModel(): CoreEventModel = CoreEventModel(
	id = id,
	revision = revision,
	timestamp = timestamp,
	scope = scope,
	transferId = transferId,
	direction = direction,
	phase = phase,
	kind = kind,
	dataJson = dataJson,
)

private fun CoreEventModel.shouldRefreshTransfers(): Boolean =
	phase in setOf("lifecycle", "error", "ticket", "import", "download", "export", "handshake") &&
		kind in setOf(
			"started", "done", "created", "failed", "cancelled", "share-stopped",
			"found-collection", "connected",
		)

private fun StoredTransfer.toModel(): Transfer = Transfer(
	localId = localId,
	transferId = transferId,
	direction = direction.toTransferDirection(),
	status = status.toTransferStatus(),
	peerId = peerId,
	transferName = transferName,
	contentHash = contentHash,
	fileCount = fileCount,
	totalSize = totalSize,
	ticket = ticket,
	accessPolicy = accessMode.toModel(),
	createdAt = createdAt,
	updatedAt = updatedAt,
)

private fun ShareAccessPolicy.toNative(): TransferAccessMode = when (this) {
	ShareAccessPolicy.RequireApproval -> TransferAccessMode.APPROVAL_REQUIRED
	ShareAccessPolicy.AnyoneWithTransfer -> TransferAccessMode.PUBLIC
}

private fun TransferAccessMode.toModel(): ShareAccessPolicy = when (this) {
	TransferAccessMode.APPROVAL_REQUIRED -> ShareAccessPolicy.RequireApproval
	TransferAccessMode.PUBLIC -> ShareAccessPolicy.AnyoneWithTransfer
}

private fun String.toTransferDirection(): TransferDirection = when (this) {
	"send" -> TransferDirection.Send
	"receive" -> TransferDirection.Receive
	else -> error("Unknown transfer direction: $this")
}

private fun String.toTransferStatus(): TransferStatus = when (this) {
	"importing" -> TransferStatus.Importing
	"sharing" -> TransferStatus.Sharing
	"receiving" -> TransferStatus.Receiving
	"done" -> TransferStatus.Done
	"failed" -> TransferStatus.Failed
	"cancelled" -> TransferStatus.Cancelled
	"stopped" -> TransferStatus.Stopped
	else -> error("Unknown transfer status: $this")
}

private fun ShareResult.toModel(): Share = Share(
	transferId = transferId,
	ticket = ticket,
	transferName = transferName,
	contentHash = hash,
	fileCount = fileCount,
	totalSize = totalSize,
)

private fun TicketInspection.toModel(): TicketInspectionModel = TicketInspectionModel(
	kind = kind,
	metadata = metadata.toModel(),
)

private fun TransferMetadata.toModel(): TransferMetadataModel = TransferMetadataModel(
	transferId = transferId,
	transferName = transferName,
	senderName = senderName,
	contentHash = contentHash,
	fileCount = fileCount,
	totalSize = totalSize,
)

private fun ReceiverRequest.toModel(): ReceiverRequestModel = ReceiverRequestModel(
	id = id,
	transferId = transferId,
	remoteEndpointId = remoteEndpointId,
	progressKey = uniffi.vnidrop.receiverProgressKey(remoteEndpointId),
	transferName = transferName,
	receiverName = receiverName,
	receiverDeviceName = receiverDeviceName,
	receiverPlatform = receiverPlatform,
	receiverFormFactor = receiverFormFactor,
	appVersion = appVersion,
	status = when (status) {
		"requested" -> ReceiverDeliveryStatus.Requested
		"accepted" -> ReceiverDeliveryStatus.Accepted
		"refused" -> ReceiverDeliveryStatus.Refused
		"expired" -> ReceiverDeliveryStatus.Expired
		"completed" -> ReceiverDeliveryStatus.Completed
		"failed" -> ReceiverDeliveryStatus.Failed
		else -> ReceiverDeliveryStatus.Unknown
	},
	reason = reason,
	requestedAt = requestedAt,
	respondedAt = respondedAt,
	completedAt = completedAt,
)

private fun PairingEligibilitySummary.toModel(): PairingEligibilityModel = PairingEligibilityModel(
	peerEndpointId = peerEndpointId,
	remoteDisplayName = remoteDisplayName,
	sessionId = sessionId,
	protocolVersion = protocolVersion,
	createdAt = createdAt,
	expiresAt = expiresAt,
)

private fun DeviceRelationship.toModel(): DeviceRelationshipModel = DeviceRelationshipModel(
	remoteEndpointId = remoteEndpointId,
	state = state.toModel(),
	generation = generation,
	minimumProtocolVersion = minimumProtocolVersion,
	createdAt = createdAt,
	updatedAt = updatedAt,
	remoteDisplayName = remoteDisplayName,
)

private fun DeviceRelationshipState.toModel(): DeviceRelationshipStateModel = when (this) {
	DeviceRelationshipState.PENDING_OUTGOING -> DeviceRelationshipStateModel.PendingOutgoing
	DeviceRelationshipState.PENDING_INCOMING -> DeviceRelationshipStateModel.PendingIncoming
	DeviceRelationshipState.SAVED -> DeviceRelationshipStateModel.Saved
	DeviceRelationshipState.REVOKED -> DeviceRelationshipStateModel.Revoked
	DeviceRelationshipState.BLOCKED -> DeviceRelationshipStateModel.Blocked
}

private fun SavedDevice.toModel(): SavedDeviceModel = SavedDeviceModel(
	endpointId = endpointId,
	localLabel = localLabel,
	remoteDisplayName = remoteDisplayName,
	createdAt = createdAt,
	lastAuthenticatedAt = lastAuthenticatedAt,
	remotePlatform = remotePlatform,
	remoteFormFactor = remoteFormFactor,
)

private fun PendingTargetedOffer.toModel(): PendingTargetedOfferModel = PendingTargetedOfferModel(
	transferId = transferId,
	senderEndpointId = senderEndpointId,
	receiverEndpointId = receiverEndpointId,
	manifestId = manifestId,
	contentHash = contentHash,
	transferName = transferName,
	fileCount = fileCount,
	totalSize = totalSize,
	protocolVersion = protocolVersion,
	receivedAt = receivedAt,
)

private fun TargetedTransfer.toModel(): TargetedTransferModel = TargetedTransferModel(
	id = id,
	role = role.toModel(),
	senderEndpointId = senderEndpointId,
	receiverEndpointId = receiverEndpointId,
	manifestId = manifestId,
	transferName = transferName,
	fileCount = fileCount,
	totalSize = totalSize,
	verifiedBytes = verifiedBytes,
	state = state.toModel(),
	createdAt = createdAt,
	updatedAt = updatedAt,
)

private fun TargetedTransferRole.toModel(): TargetedTransferRoleModel = when (this) {
	TargetedTransferRole.SENDER -> TargetedTransferRoleModel.Sender
	TargetedTransferRole.RECEIVER -> TargetedTransferRoleModel.Receiver
}

private fun TargetedTransferState.toModel(): TargetedTransferStateModel = when (this) {
	TargetedTransferState.PREPARING -> TargetedTransferStateModel.Preparing
	TargetedTransferState.OFFERING -> TargetedTransferStateModel.Offering
	TargetedTransferState.AWAITING_APPROVAL -> TargetedTransferStateModel.AwaitingApproval
	TargetedTransferState.APPROVED -> TargetedTransferStateModel.Approved
	TargetedTransferState.CONNECTING -> TargetedTransferStateModel.Connecting
	TargetedTransferState.TRANSFERRING -> TargetedTransferStateModel.Transferring
	TargetedTransferState.INTERRUPTED -> TargetedTransferStateModel.Interrupted
	TargetedTransferState.COMPLETED -> TargetedTransferStateModel.Completed
	TargetedTransferState.DECLINED -> TargetedTransferStateModel.Declined
	TargetedTransferState.CANCELLED -> TargetedTransferStateModel.Cancelled
	TargetedTransferState.FAILED -> TargetedTransferStateModel.Failed
	TargetedTransferState.DELETED -> TargetedTransferStateModel.Deleted
}

private fun RuntimeObligationFacts.toModel(): RuntimeObligationFactsModel = RuntimeObligationFactsModel(
	activeInvitationTransfers = activeInvitationTransfers,
	invitationProviderAvailability = invitationProviderAvailability,
	targetedPreparations = targetedPreparations,
	activeTargetedTransfers = activeTargetedTransfers,
	targetedProviderAvailability = targetedProviderAvailability,
)

private fun TargetedPreparationStopOutcome.toModel(): TargetedPreparationStopOutcomeModel = when (this) {
	TargetedPreparationStopOutcome.PREPARATION_STOPPED -> TargetedPreparationStopOutcomeModel.PreparationStopped
	TargetedPreparationStopOutcome.TRANSFER_ABANDONED -> TargetedPreparationStopOutcomeModel.TransferAbandoned
	TargetedPreparationStopOutcome.TRANSFER_CANCELLED -> TargetedPreparationStopOutcomeModel.TransferCancelled
	TargetedPreparationStopOutcome.ALREADY_TERMINAL -> TargetedPreparationStopOutcomeModel.AlreadyTerminal
}

private fun TargetedOfferResponse.toModel(): TargetedOfferResponseModel = when (this) {
	is TargetedOfferResponse.Approved -> TargetedOfferResponseModel.Approved(transferId)
	TargetedOfferResponse.Declined -> TargetedOfferResponseModel.Declined
	is TargetedOfferResponse.AlreadySettled -> TargetedOfferResponseModel.AlreadySettled(transferId)
}

private fun SenderProgress.toModel() = SenderProgressModel(
	transfer = when (val identity = transfer) {
		is TransferIdentity.Invitation -> TransferIdentityModel.Invitation(identity.id)
		is TransferIdentity.Targeted -> TransferIdentityModel.Targeted(identity.id)
	},
	receiverKey = receiverKey,
	requestId = requestId,
	requestPayloadBytes = requestPayloadBytes,
)
