import Foundation
import os

/// Keep dynamic values private. Framework error descriptions can include
/// filenames and URLs even when the caller supplied no explicit fields.
enum AppLogger {
	private static let logger = Logger(subsystem: "com.vnidrop.app", category: "app")

	static func info(_ scope: String, _ message: String, _ fields: [String: String] = [:]) {
		logger.info("[\(scope, privacy: .private)] \(message, privacy: .private) \(fieldString(fields), privacy: .private)")
	}

	static func error(_ scope: String, _ message: String, _ error: Error? = nil) {
		if let error {
			logger.error("[\(scope, privacy: .private)] \(message, privacy: .private): \(error.technicalDetail, privacy: .private)")
		} else {
			logger.error("[\(scope, privacy: .private)] \(message, privacy: .private)")
		}
	}

	private static func fieldString(_ fields: [String: String]) -> String {
		fields.isEmpty ? "" : fields.map { "\($0)=\($1)" }.joined(separator: " ")
	}
}
