import SwiftUI
#if os(macOS)
import AppKit
#endif
import SFSafeSymbols

/// Non-dismissable receiver-approval modal, presented as a native sheet that can't
/// be swiped away. The endpoint id is the trusted identity; display names are
/// peer-provided.
struct ApprovalModalHost: View {
	/// Driven by the host so presentation can be deferred until any competing sheet
	/// (the Share/QR drawer) has finished dismissing — macOS silently drops a sheet
	/// presented while another is still animating out.
	@Binding var isPresented: Bool
	let state: ApprovalState
	let onAccept: (String) -> Void
	let onRefuse: (String) -> Void

	var body: some View {
		Color.clear
			.sheet(isPresented: $isPresented) {
				if let request = state.current {
					ApprovalSheet(state: state, request: request, onAccept: onAccept, onRefuse: onRefuse)
						.interactiveDismissDisabled(true)
						.modifier(ApprovalDetents())
				}
			}
	}
}

private struct ApprovalDetents: ViewModifier {
	func body(content: Content) -> some View {
		#if os(iOS)
		content.presentationDetents([.medium])
		#else
		content
		#endif
	}
}

/// "Pixel 9 wants to receive “Holiday photos”": who is asking, the device ID that
/// identifies it (names are peer-provided and untrusted), a caution, and the
/// decision.
private struct ApprovalSheet: View {
	let state: ApprovalState
	let request: PendingApproval
	let onAccept: (String) -> Void
	let onRefuse: (String) -> Void

	#if os(macOS)
	/// Keyboard focus starts on Approve, the default button, rather than on the
	/// first control in the sheet.
	@Namespace private var focusNamespace
	#endif

	private var receiver: String {
		request.receiverName ?? request.receiverDeviceName ?? String(localized: L10n.Approval.nearbyDevice)
	}

	var body: some View {
		let busy = state.respondingIds.contains(request.id)
		#if os(macOS)
		MacSheet(
			title: L10n.Approval.requestBody(receiver: receiver, transferName: request.transferName),
			message: String(localized: L10n.Approval.sheetWarning),
			width: 380
		) {
			// A macOS alert's icon: the app asking for the decision.
			Image(nsImage: NSApp.applicationIconImage)
				.resizable()
				.frame(width: 48, height: 48)
				.accessibilityHidden(true)
		} content: {
			VStack(spacing: 0) {
				// The whole ID: the name is the peer's own claim, the ID is not.
				MacCopyableId(label: String(localized: L10n.Device.idLabel), value: request.remoteEndpointId)
				pendingCount
			}
			.padding(.horizontal, 20)
		} actions: {
			buttons
		}
		.disabled(busy)
		.overlay { if busy { ProgressView() } }
		.focusScope(focusNamespace)
		#else
		VStack(alignment: .leading, spacing: 0) {
			Text(String(localized: L10n.Approval.connectionRequest))
				.font(.body.weight(.semibold))
				.frame(maxWidth: .infinity)
			Text(L10n.Approval.requestBody(receiver: receiver, transferName: request.transferName))
				.font(.title2.bold())
				.fixedSize(horizontal: false, vertical: true)
				.padding(.top, 24)
				.padding(.horizontal, 4)
			deviceId.padding(.top, 20)
			warning
				.font(.footnote)
				.padding(.top, 10)
				.padding(.horizontal, 4)
			pendingCount
			Spacer(minLength: 22)
			buttons.disabled(busy)
		}
		.padding(.horizontal, 22)
		.padding(.top, 22)
		.padding(.bottom, 22)
		.overlay { if busy { ProgressView() } }
		#endif
	}

	private var warning: some View {
		Text(String(localized: L10n.Approval.sheetWarning))
			.font(.subheadline)
			.foregroundStyle(.secondary)
			.fixedSize(horizontal: false, vertical: true)
	}

	@ViewBuilder private var pendingCount: some View {
		if state.pending.count > 1 {
			Text(L10n.Approval.pendingCount(count: state.pending.count))
				.font(.footnote)
				.foregroundStyle(.secondary)
				.padding(.top, 8)
		}
	}

	private var deviceId: some View {
		TechnicalDetails(endpointId: request.remoteEndpointId)
			.padding(.horizontal, 4)
	}

	private var buttons: some View {
		#if os(macOS)
		Group {
			Button(String(localized: L10n.Button.refuse)) { onRefuse(request.id) }
				.keyboardShortcut(.cancelAction)
			Button(String(localized: L10n.Button.approve)) { onAccept(request.id) }
				.prominentButtonStyle()
				.keyboardShortcut(.defaultAction)
				.prefersDefaultFocus(in: focusNamespace)
		}
		#else
		HStack(spacing: 10) {
			Button { onRefuse(request.id) } label: {
				Text(String(localized: L10n.Button.refuse)).fontWeight(.semibold).frame(maxWidth: .infinity)
			}
			.buttonStyle(.glass)
			.keyboardShortcut(.cancelAction)
			Button { onAccept(request.id) } label: {
				Text(String(localized: L10n.Button.approve)).fontWeight(.semibold).frame(maxWidth: .infinity)
			}
			.glassProminentButtonStyle()
			.keyboardShortcut(.defaultAction)
		}
		.controlSize(.extraLarge)
		#endif
	}
}

/// The endpoint ID in groups of four, so two people can read it out to each other.
func groupedEndpointId(_ endpointId: String) -> String {
	stride(from: 0, to: endpointId.count, by: 4).map { start -> String in
		let from = endpointId.index(endpointId.startIndex, offsetBy: start)
		let to = endpointId.index(from, offsetBy: 4, limitedBy: endpointId.endIndex) ?? endpointId.endIndex
		return String(endpointId[from..<to])
	}.joined(separator: " · ")
}

#if os(macOS)
/// A long identifier shown whole, unbroken and selectable, with a button that
/// copies it, so it can be pasted and compared instead of read out.
struct MacCopyableId: View {
	let label: String
	let value: String
	/// Off inside a Form row, which already draws its own background.
	var boxed = true
	@State private var copied = false

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			Text(label)
				.font(.caption)
				.foregroundStyle(.secondary)
			HStack(alignment: .firstTextBaseline, spacing: 8) {
				Text(verbatim: value)
					.font(.system(size: 12).monospaced())
					.textSelection(.enabled)
					.fixedSize(horizontal: false, vertical: true)
					.frame(maxWidth: .infinity, alignment: .leading)
				Button(action: copy) {
					Image(systemSymbol: copied ? .checkmark : .docOnDoc)
						.contentTransition(.symbolEffect(.replace))
						.foregroundStyle(copied ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
				}
				.buttonStyle(.borderless)
				// A secondary control: Tab should not stop here before the answer.
				.focusable(false)
				.help(String(localized: L10n.Button.copy))
				.accessibilityLabel(String(localized: L10n.Button.copy))
			}
		}
		.padding(.horizontal, boxed ? 12 : 0)
		.padding(.vertical, boxed ? 10 : 2)
		.background(boxed ? AnyShapeStyle(.quaternary.opacity(0.5)) : AnyShapeStyle(.clear),
					in: RoundedRectangle(cornerRadius: 10, style: .continuous))
	}

	private func copy() {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(value, forType: .string)
		copied = true
		Task {
			try? await Task.sleep(for: .seconds(1.5))
			copied = false
		}
	}
}
#endif
