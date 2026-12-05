import SwiftUI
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
		content.frame(minWidth: 420, minHeight: 320)
		#endif
	}
}

private struct ApprovalSheet: View {
	let state: ApprovalState
	let request: PendingApproval
	let onAccept: (String) -> Void
	let onRefuse: (String) -> Void

	private var footnote: String {
		let scope = String(localized: L10n.Approval.scopeNote)
		guard state.pending.count > 1 else { return scope }
		return L10n.Format.separatedPair(first: L10n.Approval.pendingCount(count: state.pending.count), second: scope)
	}

	var body: some View {
		let busy = state.respondingIds.contains(request.id)
		let receiver = request.receiverName ?? request.receiverDeviceName ?? String(localized: L10n.Approval.nearbyDevice)
		VStack(spacing: 14) {
			StatusTile(symbol: .personBadgeShieldCheckmarkFill, tone: .brand, size: 56)
				.padding(.top, 8)
			Text(String(localized: L10n.Approval.connectionRequest))
				.font(.title3.weight(.semibold))
			Text(L10n.Approval.requestBody(receiver: receiver, transferName: request.transferName))
				.multilineTextAlignment(.center)
				.fixedSize(horizontal: false, vertical: true)
			Text(L10n.Approval.endpointId(deviceId: request.remoteEndpointId))
				.font(.caption.monospaced())
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.center)
				.textSelection(.enabled)
			Text(footnote)
				.font(.caption)
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.center)
				.fixedSize(horizontal: false, vertical: true)
			Spacer(minLength: 0)
			if busy { ProgressView() }
			HStack(spacing: 10) {
				Button(role: .destructive, action: { onRefuse(request.id) }) {
					Text(String(localized: L10n.Button.refuse)).frame(maxWidth: .infinity)
				}
				.buttonStyle(.bordered)
				Button(action: { onAccept(request.id) }) {
					Text(String(localized: L10n.Button.approve)).frame(maxWidth: .infinity)
				}
				.prominentButtonStyle()
				.keyboardShortcut(.defaultAction)
			}
			.controlSize(.large)
			.disabled(busy)
		}
		.padding(24)
	}
}
