import SwiftUI
import SFSafeSymbols

/// Bottom toast host driven by `UiMessageController`, ported from
/// `ui/feedback/VniDropSnackbarHost.kt`. Tone drives the accent color; errors get
/// a longer display duration.
struct SnackbarHost: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var controller: UiMessageController
	@State private var dismissTask: Task<Void, Never>?
	@State private var hostId = UUID()

	var body: some View {
		VStack {
			Spacer()
			if controller.activeHost == hostId, let message = controller.current {
				content(for: message)
					.frame(maxWidth: 520)
					.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
					.overlay(RoundedRectangle(cornerRadius: 14).stroke(.gray.opacity(0.25), lineWidth: 0.5))
					.shadow(color: .black.opacity(0.15), radius: 8, y: 2)
					.padding(.horizontal, 16)
					.padding(.bottom, 8)
					.transition(.move(edge: .bottom).combined(with: .opacity))
					.id(message.id)
					.onAppear { scheduleDismiss(for: message) }
			}
		}
		.animation(.easeInOut(duration: 0.2), value: controller.current?.id)
		.onAppear { controller.attachHost(hostId) }
		.onDisappear { controller.detachHost(hostId) }
	}

	@ViewBuilder
	private func content(for message: UiMessage) -> some View {
		let accent: Color = {
			switch message.tone {
			case .info: return colors.accent
			case .success: return colors.success
			case .warning: return colors.warning
			case .error: return colors.danger
			}
		}()
		HStack(alignment: .center, spacing: 8) {
			Circle().fill(accent).frame(width: 8, height: 8)
			Text(message.text.resolved())
				.font(.subheadline)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.vertical, 10)
			if let actionLabel = message.actionLabel {
				Button(action: {
					message.onAction?()
					dismiss(message)
				}) {
					Text(actionLabel.resolved()).fontWeight(.semibold)
				}
				.buttonStyle(.borderless)
			}
			Button(action: { dismiss(message) }) {
				Image(systemSymbol: .xmark)
					.font(.footnote.weight(.semibold))
					.foregroundStyle(.secondary)
					.frame(width: 36, height: 36)
			}
			.buttonStyle(.plain)
		}
		.padding(.leading, 16)
		.padding(.trailing, 4)
	}

	private func scheduleDismiss(for message: UiMessage) {
		dismissTask?.cancel()
		let seconds: UInt64 = message.tone == .error ? 6 : 4
		dismissTask = Task {
			try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
			if !Task.isCancelled { controller.advance(dismissing: message.id) }
		}
	}

	private func dismiss(_ message: UiMessage) {
		dismissTask?.cancel()
		controller.advance(dismissing: message.id)
	}
}

extension View {
	/// Gives a sheet its own snackbar host. Sheets cover the window's host, so
	/// without this a message raised while one is open would be drawn behind it.
	func messageHost() -> some View {
		modifier(MessageHostModifier())
	}
}

private struct MessageHostModifier: ViewModifier {
	@EnvironmentObject private var messages: UiMessageController

	func body(content: Content) -> some View {
		content.overlay { SnackbarHost(controller: messages) }
	}
}
