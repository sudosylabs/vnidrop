import Foundation
import Combine

/// A localizable UI string: either a catalog key or dynamic text, ported from
/// `UiText` in `ui/feedback/UiMessageController.kt`.
enum UiText: Equatable {
	case resource(String.LocalizationValue)   // Localizable.xcstrings key (use L10n.*)
	case dynamic(String)

	/// Resolves to display text. Keys go through the string catalog.
	func resolved() -> String {
		switch self {
		case .dynamic(let value): return value
		case .resource(let value): return String(localized: value)
		}
	}
}

enum UiMessageTone {
	case info
	case success
	case warning
	case error
}

struct UiMessage: Identifiable {
	let id = UUID()
	let text: UiText
	var tone: UiMessageTone = .info
	var actionLabel: UiText? = nil
	var onAction: (() -> Void)? = nil

	/// Some picked items could not be read and were left out of the selection.
	static func picksSkipped(_ count: Int) -> UiMessage {
		UiMessage(text: .dynamic(L10n.Picker.itemsSkipped(count: count)), tone: .warning)
	}
}

/// Queues user-facing messages (snackbars) and dismissal requests. Ported from
/// `UiMessageController.kt`. Errors that are user cancellations are suppressed.
@MainActor
final class UiMessageController: ObservableObject {
	@Published private(set) var current: UiMessage?
	private var queue: [UiMessage] = []

	/// The snackbar host that draws messages: the one shown most recently. A sheet
	/// covers the hosts beneath it, so its own host takes over while it is open and
	/// hands back when it closes. Exactly one host draws, so a message never shows twice.
	@Published private(set) var activeHost: UUID?
	private var hosts: [UUID] = []

	func attachHost(_ id: UUID) {
		hosts.removeAll { $0 == id }
		hosts.append(id)
		activeHost = hosts.last
	}

	func detachHost(_ id: UUID) {
		hosts.removeAll { $0 == id }
		activeHost = hosts.last
	}

	func show(_ message: UiMessage) {
		if current == nil {
			current = message
		} else {
			queue.append(message)
		}
	}

	@discardableResult
	func tryShow(_ message: UiMessage) -> Bool {
		show(message)
		return true
	}

	/// Called by a host when `message` is dismissed or times out. Ignored when another
	/// message is already current, so a host that lost focus mid-timer cannot skip one.
	func advance(dismissing message: UiMessage.ID) {
		guard current?.id == message else { return }
		advance()
	}

	/// Moves to the next queued message.
	func advance() {
		if queue.isEmpty {
			current = nil
		} else {
			current = queue.removeFirst()
		}
	}

	/// Surfaces a user-facing error. Logs the technical detail; suppresses user
	/// cancellations. Mirrors `UiMessageController.error(Throwable)`.
	func error(_ error: Error) {
		if error.isUserCancellation {
			AppLogger.info("ui", "suppressed user cancellation", ["detail": error.technicalDetail])
			return
		}
		AppLogger.error("ui", "user-facing error", error)
		show(UiMessage(text: error.toUiText(), tone: .error))
	}

	func error(_ text: UiText) {
		show(UiMessage(text: text, tone: .error))
	}
}
