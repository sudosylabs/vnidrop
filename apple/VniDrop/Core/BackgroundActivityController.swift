import Combine
import Foundation
#if os(iOS)
import UIKit
#endif

enum BackgroundActivityPolicy {
	static func requiresAssertion(_ facts: RuntimeObligationFactsModel) -> Bool {
		facts.requiresRuntime
	}

	/// Quitting would end a transfer, a preparation or an invitation someone may still use.
	/// Unknown facts (no core) mean there is nothing to interrupt.
	static func quitNeedsConfirmation(_ facts: RuntimeObligationFactsModel?) -> Bool {
		facts?.requiresRuntime ?? false
	}

	static func requiresForegroundIdleHold(_ facts: RuntimeObligationFactsModel) -> Bool {
		facts.activeInvitationTransfers > 0 || facts.targetedPreparations > 0
			|| facts.activeTargetedTransfers > 0 || facts.activeOutgoingRequests > 0
	}
}

/// Maps neutral core runtime obligations to Apple's finite background grace window.
/// Events are wake-ups only; every decision comes from a fresh fact snapshot.
@MainActor
final class BackgroundActivityController {
	private let repository: any CoreGateway

	init(repository: any CoreGateway) {
		self.repository = repository
	}

	#if os(iOS)
	private var assertionId: UIBackgroundTaskIdentifier = .invalid
	private var signalCancellable: AnyCancellable?
	private var factsTask: Task<Void, Never>?
	private var isBackgrounded = false
	private var foregroundSignals: AnyCancellable?
	private var foregroundRefresh: Task<Void, Never>?
	private var holdsIdleTimer = false

	func updateForegroundIdleTimer(active: Bool) {
		if active {
			foregroundSignals = repository.signals.sink { [weak self] signal in
				guard Self.affectsRuntimeObligations(signal) else { return }
				self?.refreshIdleTimer()
			}
			refreshIdleTimer()
		} else {
			foregroundSignals = nil
			foregroundRefresh?.cancel()
			foregroundRefresh = nil
			setIdleHold(false)
		}
	}

	private func refreshIdleTimer() {
		foregroundRefresh?.cancel()
		foregroundRefresh = Task { [weak self] in
			guard let self else { return }
			let result = await repository.runtimeObligationFacts()
			guard !Task.isCancelled, foregroundSignals != nil else { return }
			setIdleHold((try? result.map(BackgroundActivityPolicy.requiresForegroundIdleHold).get()) ?? false)
		}
	}

	private func setIdleHold(_ hold: Bool) {
		guard holdsIdleTimer != hold else { return }
		holdsIdleTimer = hold
		UIApplication.shared.isIdleTimerDisabled = hold
	}

	func didEnterBackground() {
		guard !isBackgrounded else { return }
		isBackgrounded = true
		signalCancellable = repository.signals.sink { [weak self] signal in
			guard Self.affectsRuntimeObligations(signal) else { return }
			self?.scheduleRefresh()
		}
		scheduleRefresh()
	}

	func didBecomeForeground() {
		isBackgrounded = false
		factsTask?.cancel()
		factsTask = nil
		signalCancellable?.cancel()
		signalCancellable = nil
		releaseAssertion()
	}

	private static func affectsRuntimeObligations(_ signal: CoreSignal) -> Bool {
		switch signal {
		case .runtimeObligationChanged, .targetedTransferChanged, .transfersChanged:
			return true
		case .approvalChanged, .receiverHistoryChanged, .pairingChanged:
			return false
		}
	}

	private func scheduleRefresh() {
		factsTask?.cancel()
		factsTask = Task { [weak self] in
			guard let self else { return }
			let result = await repository.runtimeObligationFacts()
			guard !Task.isCancelled, isBackgrounded, case .success(let facts) = result else { return }
			if BackgroundActivityPolicy.requiresAssertion(facts) {
				beginAssertionIfNeeded()
			} else {
				releaseAssertion()
			}
		}
	}

	private func beginAssertionIfNeeded() {
		guard assertionId == .invalid else { return }
		assertionId = UIApplication.shared.beginBackgroundTask(withName: "vnidrop.transfer") { [weak self] in
			self?.didBecomeForeground()
		}
	}

	private func releaseAssertion() {
		guard assertionId != .invalid else { return }
		UIApplication.shared.endBackgroundTask(assertionId)
		assertionId = .invalid
	}
	#else
	func didEnterBackground() {}
	func didBecomeForeground() {}

	private var awakeSignals: AnyCancellable?
	private var awakeRefresh: Task<Void, Never>?
	private var awakeActivity: NSObjectProtocol?

	/// A Mac left alone mid-transfer would idle-sleep and drop the connection. While bytes are
	/// moving (not while a share merely waits), idle system sleep is held off. The display may
	/// still sleep, and closing the lid still sleeps the Mac.
	func keepAwakeDuringTransfers() {
		guard awakeSignals == nil else { return }
		awakeSignals = repository.signals.sink { [weak self] signal in
			guard Self.affectsRuntimeObligations(signal) else { return }
			self?.refreshAwake()
		}
		refreshAwake()
	}

	private static func affectsRuntimeObligations(_ signal: CoreSignal) -> Bool {
		switch signal {
		case .runtimeObligationChanged, .targetedTransferChanged, .transfersChanged:
			return true
		case .approvalChanged, .receiverHistoryChanged, .pairingChanged:
			return false
		}
	}

	private func refreshAwake() {
		awakeRefresh?.cancel()
		awakeRefresh = Task { [weak self] in
			guard let self else { return }
			let result = await repository.runtimeObligationFacts()
			guard !Task.isCancelled else { return }
			setAwake((try? result.map(BackgroundActivityPolicy.requiresForegroundIdleHold).get()) ?? false)
		}
	}

	private func setAwake(_ hold: Bool) {
		if hold, awakeActivity == nil {
			awakeActivity = ProcessInfo.processInfo.beginActivity(
				options: [.idleSystemSleepDisabled, .userInitiated],
				reason: "Transferring files"
			)
		} else if !hold, let activity = awakeActivity {
			ProcessInfo.processInfo.endActivity(activity)
			awakeActivity = nil
		}
	}
	#endif
}
