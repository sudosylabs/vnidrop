import Foundation

/// Platform environment, ported from `Platform.kt` (`PlatformEnvironment`).
struct PlatformEnvironment {
	let name: String
	let appVersion: String
	let defaultCoreDataDir: String
	var defaultUsername: String = "Receiver"
}

/// Device info for diagnostics/about, ported from `DeviceInfo`.
struct DeviceInfo {
	let deviceName: String?
	let deviceModel: String?
	let operatingSystem: String
	let network: String?
	let batteryLevel: String?
}

/// The hardware model identifier, such as `iPhone18,1`. A simulator reports its
/// host's CPU as the machine, so the simulated model comes from its environment.
func hardwareModelIdentifier(machine: String, environment: [String: String]) -> String {
	switch machine {
	case "arm64", "x86_64", "i386": return environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine
	default: return machine
	}
}

@MainActor
protocol DeviceInfoProvider {
	func load() async -> DeviceInfo
}

/// Bundle of platform dependencies, ported from `AppDependencies`.
struct AppDependencies {
	let environment: PlatformEnvironment
	let deviceInfoProvider: DeviceInfoProvider
	let fileSystemService: FileSystemService
	let notificationService: LocalNotificationService
	let externalInvitations: ExternalInvitationController
}
