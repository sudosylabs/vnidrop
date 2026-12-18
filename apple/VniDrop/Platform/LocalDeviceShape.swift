import Foundation
@preconcurrency import VnidropCore
#if os(macOS)
import IOKit.ps
#endif

/// The shape of this device, told to peers so their icon for it is right: a
/// Mac mini must not show as a MacBook.
enum LocalDeviceShape {
	static var formFactor: DeviceFormFactor {
		#if os(macOS)
		// Every Mac laptop has an internal battery and no desktop Mac does. The
		// model name cannot tell them apart: recent desktops and laptops alike
		// report "MacXX,Y".
		return hasInternalBattery ? .laptop : .desktop
		#else
		// The iPhone app on an Apple-silicon Mac cannot ask the Mac.
		if ProcessInfo.processInfo.isiOSAppOnMac { return .unknown }
		let environment = ProcessInfo.processInfo.environment
		return formFactor(modelIdentifier: environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine)
		#endif
	}

	/// "iPhone17,1" is a phone and "iPad16,3" a tablet. Read without UIKit so it
	/// works off the main actor, where the core is started.
	static func formFactor(modelIdentifier: String) -> DeviceFormFactor {
		if modelIdentifier.hasPrefix("iPhone") { return .phone }
		if modelIdentifier.hasPrefix("iPad") { return .tablet }
		return .unknown
	}

	#if os(macOS)
	private static var hasInternalBattery: Bool {
		guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
		      let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
		else { return false }
		return sources.contains { source in
			let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
			return description?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
		}
	}
	#else
	private static var machine: String {
		var size = 0
		sysctlbyname("hw.machine", nil, &size, nil, 0)
		var bytes = [CChar](repeating: 0, count: size)
		sysctlbyname("hw.machine", &bytes, &size, nil, 0)
		return String(decoding: bytes.prefix { $0 != 0 }.map(UInt8.init), as: UTF8.self)
	}
	#endif
}
