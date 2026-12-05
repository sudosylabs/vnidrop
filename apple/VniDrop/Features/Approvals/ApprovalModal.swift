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
		content.frame(width: 420)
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

	private var receiver: String {
		request.receiverName ?? request.receiverDeviceName ?? String(localized: L10n.Approval.nearbyDevice)
	}

	var body: some View {
		let busy = state.respondingIds.contains(request.id)
		#if os(macOS)
		VStack(spacing: 0) {
			Image(systemSymbol: .iphone)
				.font(.system(size: 30, weight: .light))
				.foregroundStyle(.tint)
				.padding(.bottom, 12)
			Text(L10n.Approval.requestBody(receiver: receiver, transferName: request.transferName))
				.font(.headline)
				.multilineTextAlignment(.center)
				.fixedSize(horizontal: false, vertical: true)
			warning
				.multilineTextAlignment(.center)
				.padding(.top, 8)
			deviceId.padding(.top, 16)
			pendingCount
			Spacer(minLength: 16)
			buttons.disabled(busy)
		}
		.padding(.horizontal, 20)
		.padding(.top, 24)
		.padding(.bottom, 16)
		.overlay { if busy { ProgressView() } }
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
		HStack(alignment: .firstTextBaseline, spacing: 12) {
			Text(String(localized: L10n.Device.idLabel))
			Spacer(minLength: 8)
			Text(verbatim: groupedEndpointId(request.remoteEndpointId))
				.font(.subheadline.monospaced())
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.trailing)
				.textSelection(.enabled)
		}
		.padding(.horizontal, 16)
		.frame(minHeight: 48)
		.background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
		.accessibilityElement(children: .combine)
	}

	private var buttons: some View {
		HStack(spacing: 10) {
			Button { onRefuse(request.id) } label: {
				Text(String(localized: L10n.Button.refuse)).fontWeight(.semibold).frame(maxWidth: .infinity)
			}
			#if os(iOS)
			.buttonStyle(.glass)
			#endif
			.keyboardShortcut(.cancelAction)
			Button { onAccept(request.id) } label: {
				Text(String(localized: L10n.Button.approve)).fontWeight(.semibold).frame(maxWidth: .infinity)
			}
			#if os(iOS)
			.glassProminentButtonStyle()
			#else
			.prominentButtonStyle()
			#endif
			.keyboardShortcut(.defaultAction)
		}
		.controlSize(.large)
		#if os(iOS)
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
