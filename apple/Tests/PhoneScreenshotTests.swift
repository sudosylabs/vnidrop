#if os(iOS)
import SwiftUI
import UIKit
import XCTest
@testable import VniDrop

/// Renders iPhone and iPad screens from sample fixtures for visual acceptance against the
/// canvas. Skipped unless `VNIDROP_UI_SCREENSHOTS` names an output folder; pass it to
/// `xcodebuild test` as `TEST_RUNNER_VNIDROP_UI_SCREENSHOTS`, and use `-testLanguage` for
/// another localization. Names, files and devices here are samples, never real data.
@MainActor
final class PhoneScreenshotTests: XCTestCase {
	private static let local = "local7c41d0e9b2a84f6e9d1c3b5a7e9f0d2c4b6a8e0f1d3c5b7a9e1f3d5c7b9a1e3"
	private static let pixel = "a1f9c2e7d4b84a6e9c0d1e2f3a4b5c6d7e8f9a0b1c2d3e4f5a6b7c8d9e0f1a2b3"
	private static let studio = "b2e8d3f6c5a94b7f8d1e2f3a4b5c6d7e8f9a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4"
	private static let frontDesk = "c3d7e4a5b6c74d8e9f0a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3"
	private static let siteLaptop = "d4c6f5b4a3e24c9d8e7f6a5b4c3d2e1f0a9b8c7d6e5f4a3b2c1d0e9f8a7b6c5d4"

	private var output: URL!
	private var gateway: FakeCoreGateway!

	override func setUp() async throws {
		guard let folder = ProcessInfo.processInfo.environment["VNIDROP_UI_SCREENSHOTS"], !folder.isEmpty else {
			throw XCTSkip("Set VNIDROP_UI_SCREENSHOTS to render acceptance screenshots.")
		}
		output = URL(fileURLWithPath: folder, isDirectory: true)
		try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
		gateway = FakeCoreGateway()
	}

	func testHomeHistoryAndDevice() async throws {
		populate(longNames: false)
		let (send, receive, devices) = await models()
		for style in [UIUserInterfaceStyle.light, .dark] {
			let suffix = style == .dark ? "dark" : "light"
			try await render("home-\(suffix)", style: style) {
				NavigationStack { self.home(send, receive, devices) }
			}
			try await render("history-\(suffix)", style: style) {
				NavigationStack { PhoneHistoryView(sendModel: send, receiveModel: receive, savedDevices: devices.state.savedDevices) }
			}
			try await render("device-\(suffix)", style: style) {
				NavigationStack { PhoneDeviceView(model: devices, peerId: Self.pixel) }
			}
		}
	}

	func testLongNamesAndLargestAccessibilityText() async throws {
		populate(longNames: true)
		let (send, receive, devices) = await models()
		try await render("home-long-names", style: .light) {
			NavigationStack { self.home(send, receive, devices) }
		}
		try await render("home-accessibility-xxxl", style: .light, dynamicType: .accessibility3) {
			NavigationStack { self.home(send, receive, devices) }
		}
		try await render("history-accessibility-xxxl", style: .light, dynamicType: .accessibility3) {
			NavigationStack { PhoneHistoryView(sendModel: send, receiveModel: receive, savedDevices: devices.state.savedDevices) }
		}
		if UIDevice.current.userInterfaceIdiom == .pad {
			try await render("home-landscape", style: .light, landscape: true) {
				NavigationStack { self.home(send, receive, devices) }
			}
			try await render("home-landscape-accessibility-xxxl", style: .dark, dynamicType: .accessibility3, landscape: true) {
				NavigationStack { self.home(send, receive, devices) }
			}
			try await render("history-landscape", style: .light, landscape: true) {
				NavigationStack { PhoneHistoryView(sendModel: send, receiveModel: receive, savedDevices: devices.state.savedDevices) }
			}
			try await render("history-landscape-accessibility-xxxl", style: .dark, dynamicType: .accessibility3, landscape: true) {
				NavigationStack { PhoneHistoryView(sendModel: send, receiveModel: receive, savedDevices: devices.state.savedDevices) }
			}
		}
		try await render("device-long-name-accessibility-xxxl", style: .dark, dynamicType: .accessibility3) {
			NavigationStack { PhoneDeviceView(model: devices, peerId: Self.frontDesk) }
		}
	}

	func testSheetsSettingsRecoveryAndRetry() async throws {
		populate(longNames: false, extraSenderProgress: [
			SenderProgressModel(transfer: .targeted(id: "direct-out"), receiverKey: Self.pixel, requestId: 2, requestPayloadBytes: 21_000_000),
		])
		let now = Int64(Date().timeIntervalSince1970 * 1000)
		gateway.deviceRelationships.append(DeviceRelationshipModel(
			remoteEndpointId: Self.siteLaptop, state: .pendingOutgoing, generation: 1, minimumProtocolVersion: 1,
			createdAt: now - 600_000, updatedAt: now - 600_000, remoteDisplayName: "Site laptop"
		))
		gateway.targetedTransfers = [
			TargetedTransferModel(
				id: "direct-out", role: .sender, senderEndpointId: Self.local, receiverEndpointId: Self.pixel, manifestId: "m1",
				transferName: "Market day", fileCount: 12, totalSize: 48_000_000, verifiedBytes: 0,
				state: .approved, createdAt: now - 120_000, updatedAt: now - 60_000
			),
			TargetedTransferModel(
				id: "direct-in", role: .receiver, senderEndpointId: Self.pixel, receiverEndpointId: Self.local, manifestId: "m2",
				transferName: "Site notes", fileCount: 3, totalSize: 9_000_000, verifiedBytes: 5_400_000,
				state: .transferring, createdAt: now - 300_000, updatedAt: now - 10_000
			),
			TargetedTransferModel(
				id: "direct-old", role: .receiver, senderEndpointId: Self.pixel, receiverEndpointId: Self.local, manifestId: "m3",
				transferName: "Invoice sample", fileCount: 1, totalSize: 240_000, verifiedBytes: 240_000,
				state: .completed, createdAt: now - 90_000_000, updatedAt: now - 90_000_000
			),
		]
		let (send, receive, devices) = await models()
		await waitUntil(timeout: 5) { devices.state.attentionItems.contains { $0.kind == .retryOutgoing } }
		let settings = SettingsModel(
			environment: PlatformEnvironment(name: "iOS", appVersion: "1.0", defaultCoreDataDir: NSTemporaryDirectory()),
			deviceInfoProvider: FakeDeviceInfoProvider(), fileSystemService: FakeFileSystemService(),
			repository: gateway, preferences: Fixtures.preferences(username: "Market stall"),
			notifications: LocalNotificationService(), messages: UiMessageController(), bugReports: FakeBugReportService()
		)
		let approvals = ApprovalCoordinator(
			repository: gateway, notifications: LocalNotificationService(), visibility: AppVisibility(), messages: UiMessageController()
		)
		for style in [UIUserInterfaceStyle.light, .dark] {
			let suffix = style == .dark ? "dark" : "light"
			try await render("home-retry-\(suffix)", style: style) {
				NavigationStack { self.home(send, receive, devices) }
			}
			try await render("device-direct-activity-\(suffix)", style: style) {
				NavigationStack { PhoneDeviceView(model: devices, peerId: Self.pixel) }
			}
			try await render("settings-\(suffix)", style: style) {
				PhoneSettingsView(model: settings, receiveModel: receive, savedDevicesModel: devices, onDone: {})
			}
		}
		send.openTransfer(1)
		try await render("send-sharing-light", style: .light) {
			PhoneSendSheet(model: send, approvals: approvals)
		}
		var ready = gateway.state
		ready.transfers = ready.transfers.map { t in
			guard t.transferId == 1 else { return t }
			return Transfer(
				localId: t.localId, transferId: t.transferId, direction: t.direction, status: t.status, peerId: t.peerId,
				transferName: t.transferName, contentHash: t.contentHash, fileCount: t.fileCount, totalSize: t.totalSize,
				ticket: "vnd1:sample-invitation", accessPolicy: t.accessPolicy, createdAt: t.createdAt, updatedAt: t.updatedAt
			)
		}
		gateway.setState(ready)
		await waitUntil { send.coreState.transfers.first { $0.transferId == 1 }?.ticket != nil }
		try await render("send-invitation-ready-dark", style: .dark) {
			PhoneSendSheet(model: send, approvals: approvals)
		}
		send.closeTransferDetails()
		send.openComposer()
		try await render("send-composer-light", style: .light) {
			PhoneSendSheet(model: send, approvals: approvals)
		}
		for (name, error, network, recovery) in [
			("recovery-strict-relay", UiText.resource(L10n.Error.socketBind), true, AppStartupRecovery?.none),
			("recovery-secure-storage", nil, false, .secureStorageUnavailable),
		] {
			try await render(name, style: .light) {
				CoreStartingOverlay(
					error: error, detail: nil, onRetry: {}, onNetworkSettings: network ? {} : nil,
					recovery: recovery, isResettingIdentity: false, onResetIdentity: {}
				)
			}
		}

		// The largest text size on every screen whose rows lead with an arrow or thumbnail.
		let xxxl = DynamicTypeSize.accessibility3
		try await render("device-direct-activity-accessibility-xxxl", style: .light, dynamicType: xxxl, tall: true) {
			NavigationStack { PhoneDeviceView(model: devices, peerId: Self.pixel) }
		}
		send.dismissComposer()
		send.onFilesPicked([
			PickedShareFile(value: "/tmp/Invoice sample.pdf", displayName: "Invoice sample.pdf"),
			PickedShareFile(value: "/tmp/Crowd.jpg", displayName: "Crowd.jpg"),
			PickedShareFile(value: "/tmp/Site notes", displayName: "Site notes", isDirectory: true),
		])
		try await render("send-review-accessibility-xxxl", style: .light, dynamicType: xxxl) {
			PhoneSendSheet(model: send, approvals: approvals)
		}
		send.dismissComposer()
		send.openTransfer(1)
		try await render("send-sharing-accessibility-xxxl", style: .dark, dynamicType: xxxl, tall: true) {
			PhoneSendSheet(model: send, approvals: approvals)
		}
		gateway.inspectionResult = .success(TicketInspectionModel(kind: "vnidrop", metadata: TransferMetadataModel(
			transferId: 9, transferName: "Market day", senderName: "Site laptop", contentHash: "hash-9", fileCount: 12, totalSize: 48_000_000
		)))
		receive.onInvitationResult(.invitationFile, .success("ticket"))
		await waitUntil(timeout: 5) { receive.state.inspection != nil && receive.state.receiveFolder != nil }
		try await render("receive-review-accessibility-xxxl", style: .light, dynamicType: xxxl) {
			PhoneReceiveSheet(model: receive, settingsModel: settings, savedDevices: devices.state.savedDevices, onScanAgain: {})
		}
		receive.dismissAcquisition()
		receive.openTransfer(2)
		try await render("receive-receiving-accessibility-xxxl", style: .dark, dynamicType: xxxl) {
			PhoneReceiveSheet(model: receive, settingsModel: settings, savedDevices: devices.state.savedDevices, onScanAgain: {})
		}
	}

	private func home(_ send: SendModel, _ receive: ReceiveModel, _ devices: SavedDevicesModel) -> some View {
		PhoneHomeView(
			onSend: { _ in }, sendModel: send, receiveModel: receive, savedDevicesModel: devices,
			onReceive: {}, onSettings: {}
		)
	}

	private func models() async -> (SendModel, ReceiveModel, SavedDevicesModel) {
		let send = SendModel(
			repository: gateway, fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(username: "Market stall"),
			filePreviewRepository: FilePreviewRepository(appDataDir: NSTemporaryDirectory() + UUID().uuidString),
			messages: UiMessageController()
		)
		let receive = ReceiveModel(
			repository: gateway, fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(username: "Market stall"), messages: UiMessageController()
		)
		let devices = SavedDevicesModel(
			repository: gateway, fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(username: "Market stall"), messages: UiMessageController()
		)
		await waitUntil(timeout: 5) { !devices.state.isLoading && !send.coreState.transfers.isEmpty }
		return (send, receive, devices)
	}

	private func populate(longNames: Bool, extraSenderProgress: [SenderProgressModel] = []) {
		let now = Int64(Date().timeIntervalSince1970 * 1000)
		func transfer(_ id: UInt64, _ name: String, _ direction: TransferDirection, _ status: TransferStatus, _ age: Int64) -> Transfer {
			Transfer(
				localId: "local-\(id)", transferId: id, direction: direction, status: status, peerId: nil,
				transferName: name, contentHash: "hash-\(id)", fileCount: id + 1, totalSize: 4_200_000 * id,
				ticket: nil, accessPolicy: .requireApproval, createdAt: now - age * 1000, updatedAt: now - age * 1000
			)
		}
		var state = CoreState()
		state.isInitialized = true
		state.status = CoreStatus(endpointId: Self.local, activeTransfers: 1, activeShares: 1)
		state.transfers = [
			transfer(1, longNames ? "Market day photos for the spring newsletter and the stall signs" : "Market day", .send, .sharing, 60),
			transfer(2, "Site notes", .receive, .receiving, 30),
			transfer(3, "Invoice sample", .receive, .done, 3_600),
			transfer(4, "Site notes", .send, .failed, 7_200),
			transfer(5, "Market day", .receive, .cancelled, 90_000),
			transfer(6, "Invoice sample", .send, .done, 200_000),
		]
		state.senderProgress = [
			SenderProgressModel(transfer: .invitation(id: 1), receiverKey: Self.siteLaptop, requestId: 1, requestPayloadBytes: 1_900_000),
		] + extraSenderProgress
		gateway.setState(state)
		// The sample above is activity only while this receiver is approved.
		gateway.requests[1] = [ReceiverRequestModel(
			id: "r-site", transferId: 1, remoteEndpointId: Self.siteLaptop, transferName: "Market day",
			receiverName: "Site laptop", receiverDeviceName: nil, appVersion: "1", status: .accepted,
			reason: nil, requestedAt: now - 50_000, respondedAt: now - 45_000, completedAt: nil, progressKey: Self.siteLaptop
		)]
		gateway.savedDevices = [
			SavedDeviceModel(endpointId: Self.pixel, localLabel: nil, remoteDisplayName: "Pixel 9", createdAt: now - 400_000_000, lastAuthenticatedAt: now - 3_600_000),
			SavedDeviceModel(endpointId: Self.studio, localLabel: "Studio Mac", remoteDisplayName: "Studio", createdAt: now - 900_000_000, lastAuthenticatedAt: now - 90_000_000),
			SavedDeviceModel(
				endpointId: Self.frontDesk, localLabel: nil,
				remoteDisplayName: longNames ? "Front desk reception computer on the second floor" : "Front desk PC",
				createdAt: now - 1_000_000_000, lastAuthenticatedAt: nil
			),
		]
		gateway.deviceRelationships = gateway.savedDevices.map {
			DeviceRelationshipModel(
				remoteEndpointId: $0.endpointId, state: .saved, generation: 1, minimumProtocolVersion: 1,
				createdAt: $0.createdAt, updatedAt: $0.createdAt, remoteDisplayName: $0.remoteDisplayName
			)
		}
		gateway.pairingEligibilities = [
			PairingEligibilityModel(
				peerEndpointId: Self.siteLaptop,
				remoteDisplayName: longNames ? "Site laptop used by the survey team in the north field" : "Site laptop",
				sessionId: "session-site", protocolVersion: 1, createdAt: now - 120_000, expiresAt: now + 3_600_000
			),
		]
	}

	private func render<Content: View>(
		_ name: String,
		style: UIUserInterfaceStyle,
		dynamicType: DynamicTypeSize = .large,
		landscape: Bool = false,
		tall: Bool = false,
		@ViewBuilder content: @escaping () -> Content
	) async throws {
		let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
		let window = UIWindow(windowScene: scene)
		let bounds = scene.screen.bounds
		window.frame = landscape
			? CGRect(x: 0, y: 0, width: max(bounds.width, bounds.height), height: min(bounds.width, bounds.height))
			: bounds
		// A taller window shows rows that would sit below the fold at the largest text sizes.
		if tall { window.frame.size.height *= 2.5 }
		window.windowLevel = .alert + 1
		window.overrideUserInterfaceStyle = style
		window.rootViewController = UIHostingController(
			rootView: content()
				.readableListWidth()
				.environment(\.dynamicTypeSize, dynamicType)
				.modifier(VniDropTheme(isDark: style == .dark))
				.preferredColorScheme(style == .dark ? .dark : .light)
		)
		window.makeKeyAndVisible()
		try await Task.sleep(for: .milliseconds(1_200))
		let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
			window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
		}
		let idiom = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
		let language = Bundle.main.preferredLocalizations.first ?? "en"
		try XCTUnwrap(image.pngData()).write(to: output.appendingPathComponent("\(idiom)-\(language)-\(name).png"))
		window.isHidden = true
	}
}
#endif
