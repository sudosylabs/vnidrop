import Foundation
import Combine
import UserNotifications

/// Notification permission state, ported from `NotificationPermission`.
enum NotificationPermission {
	case notDetermined
	case granted
	case denied
	case unsupported
}

struct LocalNotification: Equatable {
	let id: String
	let title: String
	let body: String
	/// The Settings checkbox that can turn this kind off; nil is always shown.
	var topic: NotificationTopic? = nil
	/// Buttons that answer the request right from the notification.
	var answers: NotificationAnswers? = nil
}

/// The two-button answers a notification can offer, the same as its in-app alert.
enum NotificationAnswers: String, CaseIterable, Sendable {
	/// Someone asks to receive, or a saved device offers files: Approve, Decline.
	case approveOrDecline = "vnidrop.approve-or-decline"
	/// A device asks to be remembered: Remember, Decline.
	case rememberOrDecline = "vnidrop.remember-or-decline"

	static let acceptAction = "vnidrop.accept"
	static let declineAction = "vnidrop.decline"

	var category: UNNotificationCategory {
		let accept = switch self {
		case .approveOrDecline: String(localized: L10n.Button.approve)
		case .rememberOrDecline: String(localized: L10n.Pairing.accept)
		}
		return UNNotificationCategory(
			identifier: rawValue,
			actions: [
				// Accepting hands files to, or trusts, another device: never from a
				// locked phone.
				UNNotificationAction(identifier: Self.acceptAction, title: accept, options: [.authenticationRequired]),
				UNNotificationAction(
					identifier: Self.declineAction,
					title: String(localized: L10n.Saved.devicesDeclineAction),
					options: []
				),
			],
			intentIdentifiers: []
		)
	}
}

/// A button pressed on a notification.
struct NotificationAnswer: Equatable, Sendable {
	let notificationId: String
	let accepted: Bool
}

/// The kinds of notification a person can turn off in Settings.
enum NotificationTopic: String, CaseIterable, Sendable {
	/// Someone asks to receive from you, or to save this device.
	case requests
	/// A saved device offers to send you files.
	case offers
	/// A transfer finished or failed, on either side.
	case deliveries
}

/// Presents notifications even while the app is active. Without a delegate the
/// system drops the banner when the app is frontmost — very visible on macOS,
/// where the app window is usually open when a transfer completes.
///
/// `@MainActor` is required, not just convenient: these delegate methods are
/// `async`, so their continuation resumes at the return point on whatever executor
/// they ran on. When the system hands a notification-tap back to UIKit it performs
/// state-restoration/snapshot work synchronously on that thread — which asserts
/// "Call must be made on main thread" and crashes if the method returned off-main.
/// Main-actor isolation guarantees the return happens on the main thread.
// `@preconcurrency` on the conformance: these delegate requirements are nonisolated
// with non-Sendable UN* parameters, which strict concurrency won't otherwise let a
// main actor-isolated type witness. The main-actor isolation is what fixes the
// crash (see the type doc above); the attribute inserts the runtime hop.
@MainActor
private final class NotificationPresenter: NSObject, @preconcurrency UNUserNotificationCenterDelegate {
	let answers = PassthroughSubject<NotificationAnswer, Never>()

	func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		willPresent notification: UNNotification
	) async -> UNNotificationPresentationOptions {
		[.banner, .sound, .list]
	}

	/// Handle a notification tap inside the running instance and bring the existing
	/// window forward, rather than letting the default launch behavior surface (which
	/// on macOS can spin up a second process). The approval/transfer UI is driven by
	/// core state, so activating the window is enough to reveal a pending approval.
	func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		didReceive response: UNNotificationResponse
	) async {
		let id = response.notification.request.identifier
		switch response.actionIdentifier {
		case NotificationAnswers.acceptAction:
			answers.send(NotificationAnswer(notificationId: id, accepted: true))
			return
		case NotificationAnswers.declineAction:
			answers.send(NotificationAnswer(notificationId: id, accepted: false))
			return
		default:
			break
		}
		#if os(macOS)
		NSApp.activate(ignoringOtherApps: true)
		// Reopen/focus the single main window (activation triggers SwiftUI's
		// reopen handling when it was closed).
		for window in NSApp.windows where window.canBecomeMain {
			window.makeKeyAndOrderFront(nil)
			break
		}
		#endif
	}
}

/// What the notification coordinators need from the notification service, so
/// tests can see what would be shown.
@MainActor
protocol LocalNotificationPublishing: AnyObject {
	var permission: NotificationPermission { get }
	var permissionPublisher: AnyPublisher<NotificationPermission, Never> { get }
	/// Buttons pressed on this app's notifications.
	var answerPublisher: AnyPublisher<NotificationAnswer, Never> { get }
	@discardableResult
	func publish(_ notification: LocalNotification) async -> Result<Void, Error>
	func cancel(id: String)
}

extension LocalNotificationService: LocalNotificationPublishing {
	var permissionPublisher: AnyPublisher<NotificationPermission, Never> { $permission.eraseToAnyPublisher() }
	var answerPublisher: AnyPublisher<NotificationAnswer, Never> { presenter.answers.eraseToAnyPublisher() }
}

/// Local notification service backed by `UNUserNotificationCenter`.
@MainActor
final class LocalNotificationService: ObservableObject {
	@Published private(set) var permission: NotificationPermission = .notDetermined

	private let center = UNUserNotificationCenter.current()
	private let presenter = NotificationPresenter()

	init() {
		center.delegate = presenter
		center.setNotificationCategories(Set(NotificationAnswers.allCases.map(\.category)))
		// Seed the permission immediately so gating (approval/lifecycle
		// notifications) never races a not-yet-refreshed `.notDetermined`.
		Task { _ = await refreshPermission() }
	}

	func refreshPermission() async -> NotificationPermission {
		let settings = await center.notificationSettings()
		let mapped = Self.map(settings.authorizationStatus)
		permission = mapped
		return mapped
	}

	func requestPermission() async -> NotificationPermission {
		do {
			_ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
		} catch {
			AppLogger.error("notifications", "authorization request failed", error)
		}
		return await refreshPermission()
	}

	func openSettings() async -> Result<Void, Error> {
		#if os(iOS)
		guard let url = URL(string: UIApplication.openSettingsURLString) else {
			return .failure(NotificationError.settingsUnavailable)
		}
		let opened = await UIApplication.shared.open(url)
		return opened ? .success(()) : .failure(NotificationError.settingsUnavailable)
		#else
		guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") else {
			return .failure(NotificationError.settingsUnavailable)
		}
		NSWorkspace.shared.open(url)
		return .success(())
		#endif
	}

	/// Whether Settings lets this notification through.
	static func shouldPublish(_ notification: LocalNotification, defaults: UserDefaults = .standard) -> Bool {
		guard let topic = notification.topic else { return true }
		return AppPreferencesRepository.isNotificationTopicEnabled(topic, defaults: defaults)
	}

	@discardableResult
	func publish(_ notification: LocalNotification) async -> Result<Void, Error> {
		guard Self.shouldPublish(notification) else { return .success(()) }
		let content = UNMutableNotificationContent()
		content.title = notification.title
		content.body = notification.body
		content.sound = .default
		if let answers = notification.answers { content.categoryIdentifier = answers.rawValue }
		let request = UNNotificationRequest(identifier: notification.id, content: content, trigger: nil)
		do {
			try await center.add(request)
			return .success(())
		} catch {
			return .failure(error)
		}
	}

	func cancel(id: String) {
		center.removePendingNotificationRequests(withIdentifiers: [id])
		center.removeDeliveredNotifications(withIdentifiers: [id])
	}

	private static func map(_ status: UNAuthorizationStatus) -> NotificationPermission {
		switch status {
		case .authorized, .provisional, .ephemeral: return .granted
		case .denied: return .denied
		case .notDetermined: return .notDetermined
		@unknown default: return .notDetermined
		}
	}
}

private enum NotificationError: LocalizedError {
	case settingsUnavailable
	var errorDescription: String? { "Could not open notification settings" }
}

#if os(iOS)
import UIKit
#else
import AppKit
#endif
