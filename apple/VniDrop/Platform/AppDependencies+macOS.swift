#if os(macOS)
import Foundation
import AppKit

/// Builds the macOS dependency graph, mirroring `rememberIosAppDependencies`.
@MainActor
func makeAppDependencies(externalInvitations: ExternalInvitationController) -> AppDependencies {
	let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
	let host = Host.current().localizedName ?? "Mac"
	let env = PlatformEnvironment(
		name: macOSVersionLabel(ProcessInfo.processInfo.operatingSystemVersionString),
		appVersion: version,
		defaultCoreDataDir: applicationDataDirectory(),
		defaultUsername: host
	)
	return AppDependencies(
		environment: env,
		deviceInfoProvider: MacDeviceInfoProvider(),
		fileSystemService: MacFileSystemService(),
		notificationService: LocalNotificationService(),
		externalInvitations: externalInvitations
	)
}

/// "Version 27.2.1 (Build 26B131)" as people read it: "macOS 27.2.1 (26B131)".
func macOSVersionLabel(_ versionString: String) -> String {
	let trimmed = versionString
		.replacingOccurrences(of: "Version ", with: "")
		.replacingOccurrences(of: "Build ", with: "")
	return "macOS " + trimmed
}

private func applicationDataDirectory() -> String {
	let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
	return base.appendingPathComponent("VniDrop").path
}

private struct MacDeviceInfoProvider: DeviceInfoProvider {
	func load() async -> DeviceInfo {
		DeviceInfo(
			deviceName: Host.current().localizedName,
			deviceModel: modelIdentifier(),
			operatingSystem: macOSVersionLabel(ProcessInfo.processInfo.operatingSystemVersionString),
			network: nil,
			batteryLevel: nil
		)
	}

	private func modelIdentifier() -> String? {
		var size = 0
		sysctlbyname("hw.model", nil, &size, nil, 0)
		guard size > 0 else { return nil }
		var model = [UInt8](repeating: 0, count: size)
		sysctlbyname("hw.model", &model, &size, nil, 0)
		// sysctl reports a NUL-terminated C string; drop the terminator(s).
		return String(decoding: model.prefix(while: { $0 != 0 }), as: UTF8.self)
	}
}
#endif
