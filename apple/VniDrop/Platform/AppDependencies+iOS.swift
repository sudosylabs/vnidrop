#if os(iOS)
import Foundation
import UIKit

/// Builds the iOS dependency graph, ported from `rememberIosAppDependencies`.
@MainActor
func makeAppDependencies(externalInvitations: ExternalInvitationController) -> AppDependencies {
	let device = UIDevice.current
	let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
	let env = PlatformEnvironment(
		name: "\(device.systemName) \(device.systemVersion)",
		appVersion: version,
		defaultCoreDataDir: applicationDataDirectory(),
		defaultUsername: device.name.isEmpty ? "Receiver" : device.name
	)
	return AppDependencies(
		environment: env,
		deviceInfoProvider: IosDeviceInfoProvider(),
		fileSystemService: IosFileSystemService(),
		notificationService: LocalNotificationService(),
		externalInvitations: externalInvitations
	)
}

private func applicationDataDirectory() -> String {
	let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
	var profile = base.appendingPathComponent("VniDrop", isDirectory: true)
	do {
		try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
		// A restored database would reference device-bound keys and could
		// include cached transfer payloads. User exports live elsewhere.
		var values = URLResourceValues()
		values.isExcludedFromBackup = true
		try profile.setResourceValues(values)
	} catch {
		AppLogger.error("profile", "Could not exclude local core data from backup", error)
	}
	return profile.path
}

private struct IosDeviceInfoProvider: DeviceInfoProvider {
	@MainActor
	func load() async -> DeviceInfo {
		let device = UIDevice.current
		let battery: String? = {
			let wasMonitoring = device.isBatteryMonitoringEnabled
			device.isBatteryMonitoringEnabled = true
			defer { device.isBatteryMonitoringEnabled = wasMonitoring }
			let level = device.batteryLevel
			return level >= 0 ? L10n.Battery.levelValue(level: "\(Int(level * 100))") : nil
		}()
		return DeviceInfo(
			deviceName: device.name,
			// `UIDevice.model` is only "iPhone" or "iPad", which says nothing in a bug report.
			deviceModel: hardwareModelIdentifier(machine: Self.machine(), environment: ProcessInfo.processInfo.environment),
			operatingSystem: "\(device.systemName) \(device.systemVersion)",
			network: nil,
			batteryLevel: battery
		)
	}

	private static func machine() -> String {
		var info = utsname()
		uname(&info)
		return withUnsafeBytes(of: info.machine) { bytes in
			String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
		}
	}
}
#endif
