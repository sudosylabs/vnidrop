import Foundation
import Combine
import VnidropCore

enum AppStartupRecovery: Equatable {
	case identityUnrecoverable
	/// The secret store itself is unreachable, so no secret can be read *or*
	/// written. Distinct from `identityUnrecoverable`, whose repair writes a new
	/// identity to a store that is working, so that repair cannot help here. A
	/// locked device or busy keychain often recovers, so Retry is offered.
	case secureStorageUnavailable
}

/// Top-level app state, ported from `feature/app/AppViewModel.kt`. Initializes the
/// core on launch and tracks the selected destination + theme.
@MainActor
final class AppModel: ObservableObject {
	@Published private(set) var destination: AppDestination = .transfers
	@Published private(set) var themeMode: ThemeMode = .system
	/// Why startup failed, or nil while it is still in progress or has succeeded.
	/// The startup overlay covers the snackbar, so without this a failed
	/// `initialize` was indistinguishable from an app that never finished loading.
	/// Stays nil for failures `startupRecovery` can offer a repair for, so the
	/// user is shown the repair rather than a dead end.
	@Published private(set) var startupError: UiText?
	/// Untranslated failure detail, kept for the debug overlay only. The friendly
	/// message alone cannot distinguish a missing keychain item from a database
	/// fault, which makes a startup failure undiagnosable on a real device.
	@Published private(set) var startupErrorDetail: String?
	@Published private(set) var startupRecovery: AppStartupRecovery?
	@Published private(set) var isResettingIdentity = false
	/// macOS: the Settings window is the key window. Messages then show there
	/// instead of in the main window, so a toast is never shown twice or behind.
	@Published var isSettingsWindowKey = false

	private let environment: PlatformEnvironment
	private let repository: CoreGateway
	private let messages: UiMessageController
	private let appDataDir: String
	private let preferences: AppPreferencesRepository
	private var isStartingCore = false
	private var cancellables = Set<AnyCancellable>()

	/// Read at each start: a relay change saved since launch must be what Retry uses.
	private var networkConfiguration: RelayConfiguration { preferences.preferences.relayConfiguration }

	init(
		environment: PlatformEnvironment,
		repository: CoreGateway,
		preferences: AppPreferencesRepository,
		messages: UiMessageController
	) {
		self.environment = environment
		self.repository = repository
		self.messages = messages
		self.appDataDir = environment.defaultCoreDataDir
		self.preferences = preferences

		AppLogger.info("lifecycle", "app started", ["platform": environment.name])

		Task { await initializeCore() }

		preferences.$preferences
			.map(\.themeMode)
			.removeDuplicates()
			.sink { [weak self] mode in self?.themeMode = mode }
			.store(in: &cancellables)

		// A relay change whose rollback failed, or a failed cache clear, stops the core
		// after launch. Show why, with the same recovery as a failed launch. Decided on the
		// next turn: a failed relay change is followed at once by its rollback, which may
		// still bring the core back.
		repository.startFailures
			.receive(on: DispatchQueue.main)
			.sink { [weak self] error in self?.coreStopped(error) }
			.store(in: &cancellables)
		repository.statePublisher
			.map(\.isInitialized)
			.removeDuplicates()
			.filter { $0 }
			.sink { [weak self] _ in self?.clearStartFailure() }
			.store(in: &cancellables)
	}

	private func coreStopped(_ error: Error) {
		guard !repository.state.isInitialized, !repository.isStarting,
			  !isStartingCore, !isResettingIdentity,
			  startupError == nil, startupRecovery == nil else { return }
		AppLogger.error("lifecycle", "core stopped after a failed restart", error)
		presentStartFailure(error)
	}

	private func clearStartFailure() {
		startupError = nil
		startupErrorDetail = nil
		startupRecovery = nil
	}

	/// Runs core startup, keeping the failure reason for the overlay to show.
	/// Also logged, because a user-facing message alone is not diagnosable.
	func initializeCore() async {
		startupError = nil
		startupErrorDetail = nil
		startupRecovery = nil
		isStartingCore = true
		let result = await repository.initialize(
			appDataDir: appDataDir,
			networkConfiguration: networkConfiguration
		)
		isStartingCore = false
		if case .failure(let error) = result {
			AppLogger.error("lifecycle", "core initialization failed", error)
			presentStartFailure(error)
		}
	}

	private func presentStartFailure(_ error: Error) {
		// A repairable identity gets the reset flow instead of a generic
		// failure, which would offer only a retry that cannot succeed.
		if error.hasUnrecoverableEndpointIdentity {
			startupRecovery = .identityUnrecoverable
			return
		}
		// An unreachable secret store is terminal: retrying re-runs the call
		// that just failed, and the identity reset writes to the same store.
		// Offering either would be a loop the user cannot get out of, so show
		// the one thing that does help instead.
		if error.hasUnreachableSecureStorage {
			startupRecovery = .secureStorageUnavailable
			return
		}
		startupError = error.toUiText()
		#if DEBUG
		startupErrorDetail = error.technicalDetail
		#endif
		messages.error(error)
	}

	/// Startup failed while the saved mode allows only the person's own relays. A retry
	/// cannot help while those are down, so the page says why and offers Network Settings,
	/// where choosing another mode starts the core with it. The policy itself is unchanged.
	var startupNeedsNetworkSettings: Bool {
		startupError != nil && networkConfiguration.mode == .strictCustom
	}

	func retryStartup() {
		guard startupError != nil else { return }
		Task { await initializeCore() }
	}

	func selectDestination(_ destination: AppDestination) {
		guard destination != self.destination else { return }
		self.destination = destination
	}

	func resetUnrecoverableIdentity() async {
		guard startupRecovery == .identityUnrecoverable, !isResettingIdentity else { return }
		isResettingIdentity = true
		defer { isResettingIdentity = false }
		let result = await repository.resetUnrecoverableIdentity(
			appDataDir: appDataDir,
			networkConfiguration: networkConfiguration
		)
		switch result {
		case .success:
			startupRecovery = nil
			startupError = nil
			startupErrorDetail = nil
		case .failure(let error):
			AppLogger.error("lifecycle", "identity reset failed", error)
			messages.error(error)
		}
	}
}

private extension Error {
	var hasUnrecoverableEndpointIdentity: Bool {
		guard let error = self as? VnidropError else { return false }
		switch error {
		case .SecureStorageMissing, .SecureStorageCorrupted: return true
		default: return false
		}
	}

	/// The store could not be reached at all. `SecureStorageLocked` is excluded
	/// on purpose: a locked keychain unlocks, so retrying there does succeed.
	var hasUnreachableSecureStorage: Bool {
		guard let error = self as? VnidropError else { return false }
		switch error {
		case .SecureStorageUnavailable: return true
		default: return false
		}
	}
}
