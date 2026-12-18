#if os(macOS)
import AppKit
import SFSafeSymbols
import SwiftUI

/// The Settings window (⌘,): General, Devices, Network, Storage and About.
/// Changes apply at once, except the relay choice, which waits for Apply.
struct MacSettingsView: View {
	@ObservedObject var model: SettingsModel
	@ObservedObject var receiveModel: ReceiveModel
	@ObservedObject var savedDevicesModel: SavedDevicesModel

	var body: some View {
		TabView {
			Tab(String(localized: L10n.Settings.general), systemImage: SFSymbol.gearshape.rawValue) {
				MacGeneralSettings(model: model)
			}
			Tab(String(localized: L10n.Nav.savedDevices), systemImage: SFSymbol.iphone.rawValue) {
				MacDevicesSettings(model: savedDevicesModel)
			}
			Tab(String(localized: L10n.Settings.networkTitle), systemImage: SFSymbol.wifi.rawValue) {
				MacNetworkSettings(model: model)
			}
			Tab(String(localized: L10n.Storage.title), systemImage: SFSymbol.internaldrive.rawValue) {
				MacStorageSettings(model: model, receiveModel: receiveModel)
			}
			Tab(String(localized: L10n.About.title), systemImage: SFSymbol.infoCircle.rawValue) {
				MacAboutSettings(model: model)
			}
		}
		.frame(width: 500)
		.fixedSize(horizontal: false, vertical: true)
	}
}

// MARK: - General

private struct MacGeneralSettings: View {
	@ObservedObject var model: SettingsModel
	@AppStorage(MacMenuBar.storageKey) private var showsMenuBarItem = true

	var body: some View {
		Form {
			Section {
				TextField(String(localized: L10n.Mac.deviceNameLabel), text: Binding(
					get: { model.state.username }, set: { model.setUsername($0) }
				))
				if let id = model.state.endpointId, !id.isEmpty {
					LabeledContent {
						Button(String(localized: L10n.Button.copy)) { copy(id) }
							.controlSize(.small)
					} label: {
						Text(String(localized: L10n.Device.idLabel))
						Text(id)
							.font(.system(size: 11.5, design: .monospaced))
							.fixedSize(horizontal: false, vertical: true)
							.textSelection(.enabled)
					}
				}
			} footer: {
				MacFormFooter(String(localized: L10n.Mac.deviceNameFooter))
			}
			Section {
				if model.state.supportsCustomReceiveFolders {
					LabeledContent(String(localized: L10n.Mac.saveReceivedTo)) {
						MacReceiveFolderMenu(settingsModel: model)
					}
				}
				Picker(String(localized: L10n.Mac.appearanceLabel), selection: Binding(
					get: { model.state.themeMode }, set: { model.setThemeMode($0) }
				)) {
					ForEach(ThemeMode.allCases, id: \.self) { Text(themeModeLabel($0)).tag($0) }
				}
				.pickerStyle(.menu)
			}
			Section {
				Toggle(isOn: $showsMenuBarItem) {
					Text(String(localized: L10n.Macos.menuBarToggle))
					Text(String(localized: L10n.Macos.menuBarDescription))
				}
				// Settings can be the only window left; without the menu bar item
				// the app must be back in the Dock to be found again.
				.onChange(of: showsMenuBarItem) { _, shown in
					if !shown { NSApp.setActivationPolicy(.regular) }
				}
			}
			Section(String(localized: L10n.Mac.notifyMeAbout)) {
				if model.state.notificationPermission != .granted, model.state.notificationPermission != .unsupported {
					LabeledContent {
						switch model.state.notificationPermission {
						case .notDetermined:
							Button(String(localized: L10n.Notifications.localTitle), action: model.requestNotifications)
						default:
							Button(String(localized: L10n.Button.openSettings), action: model.openNotificationSettings)
						}
					} label: {
						Text(String(localized: model.state.notificationPermission == .denied
							? L10n.Notifications.permissionDenied : L10n.Notifications.description))
					}
				}
				topic(.requests, L10n.Notifications.topicRequests)
				topic(.offers, L10n.Notifications.topicOffers)
				topic(.deliveries, L10n.Notifications.topicDeliveries)
			}
		}
		.formStyle(.grouped)
		.scrollDisabled(true)
		.onAppear { model.refreshNotificationPermission() }
	}

	private func topic(_ topic: NotificationTopic, _ label: String.LocalizationValue) -> some View {
		Toggle(String(localized: label), isOn: Binding(
			get: { !model.state.disabledNotificationTopics.contains(topic) },
			set: { model.setNotificationTopic(topic, enabled: $0) }
		))
		.toggleStyle(.checkbox)
		.disabled(model.state.notificationPermission != .granted)
	}

	private func copy(_ value: String) {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(value, forType: .string)
	}
}

// MARK: - Devices

private struct MacDevicesSettings: View {
	@ObservedObject var model: SavedDevicesModel
	@State private var request: MacDeviceRequest?

	var body: some View {
		Form {
			Section {
				if model.state.savedDevices.isEmpty {
					MacEmptyBlock(
						symbol: .person2,
						title: String(localized: L10n.Mac.noSavedDevices),
						message: String(localized: L10n.Mac.noSavedDevicesBody)
					)
					.listRowInsets(EdgeInsets())
				} else {
					ForEach(model.state.savedDevices) { device in
						HStack(spacing: 10) {
							MacDeviceSymbol(symbol: device.remoteKind.symbol)
							MacTitleSubtitle(title: device.displayName, subtitle: device.lastSeenText())
							Menu {
								Button(String(localized: L10n.Mac.renameEllipsis)) { model.openLabelEditor(device.endpointId) }
								Button(String(localized: L10n.Mac.forgetEllipsis)) {
									request = MacDeviceRequest(peerId: device.endpointId, kind: .forget)
								}
								Button(String(localized: L10n.Mac.blockEllipsis), role: .destructive) {
									request = MacDeviceRequest(peerId: device.endpointId, kind: .block)
								}
							} label: {
								Image(systemSymbol: .ellipsisCircle)
							}
							.menuStyle(.borderlessButton)
							.menuIndicator(.hidden)
							.tint(.secondary)
							.fixedSize()
							.accessibilityLabel(L10n.Saved.devicesMoreActions(device: device.displayName))
							.disabled(model.state.busyPeerIds.contains(device.endpointId))
						}
					}
				}
			} header: {
				Text(String(localized: L10n.Mac.savedDevices))
			} footer: {
				if !model.state.savedDevices.isEmpty {
					MacFormFooter(String(localized: L10n.Mac.savedDevicesFooter))
				}
			}
			Section {
				if model.state.blockedPeerIds.isEmpty {
					Text(String(localized: L10n.Mac.noBlockedDevices)).foregroundStyle(.secondary)
				} else {
					ForEach(model.state.blockedPeerIds, id: \.self) { peerId in
						HStack(spacing: 10) {
							MacDeviceSymbol(symbol: .nosign)
							Text(peerId)
								.font(.system(size: 11.5, design: .monospaced))
								.lineLimit(1)
								.truncationMode(.middle)
								.frame(maxWidth: .infinity, alignment: .leading)
							Button(String(localized: L10n.Mac.unblock)) { model.unblock(peerId) }
								.controlSize(.small)
								.disabled(model.state.busyPeerIds.contains(peerId))
						}
					}
				}
			} header: {
				Text(String(localized: L10n.Mac.blockedDevices))
			} footer: {
				MacFormFooter(String(localized: L10n.Mac.blockedDevicesFooter))
			}
		}
		.formStyle(.grouped)
		.macDeviceConfirmations(model: model, request: $request)
	}
}

/// Forget or Block, asked for one device.
struct MacDeviceRequest: Identifiable {
	enum Kind { case forget, block }
	let peerId: String
	let kind: Kind
	var id: String { "\(peerId)-\(kind)" }
}

extension View {
	/// The rename alert and the Forget and Block confirmations, wherever a
	/// device menu offers them.
	func macDeviceConfirmations(model: SavedDevicesModel, request: Binding<MacDeviceRequest?>) -> some View {
		modifier(MacDeviceConfirmations(model: model, request: request))
	}
}

private struct MacDeviceConfirmations: ViewModifier {
	@ObservedObject var model: SavedDevicesModel
	@Binding var request: MacDeviceRequest?

	func body(content: Content) -> some View {
		content
			.alert(
				Text(String(localized: L10n.Saved.devicesLabelTitle)),
				isPresented: Binding(
					get: { model.state.labelingPeerId != nil },
					set: { if !$0 { model.dismissLabelEditor() } }
				)
			) {
				TextField(String(localized: L10n.Saved.devicesLabelPlaceholder), text: Binding(
					get: { model.state.labelDraft }, set: { model.setLabelDraft($0) }
				))
				Button(String(localized: L10n.Saved.devicesLabelSave), action: model.saveLabel)
					.disabled(!model.state.canSaveLabel)
				if model.state.hasExistingLabel {
					Button(String(localized: L10n.Saved.devicesLabelClear), action: model.clearLabel)
				}
				Button(String(localized: L10n.Button.cancel), role: .cancel, action: model.dismissLabelEditor)
			}
			.alert(item: $request) { request in
				let name = model.state.device(request.peerId)?.displayName ?? String(localized: L10n.Saved.devicesUnnamed)
				switch request.kind {
				case .forget:
					return Alert(
						title: Text(String(localized: L10n.Saved.devicesForgetConfirmTitle)),
						message: Text(L10n.Saved.devicesForgetConfirmBody(device: name)),
						primaryButton: .destructive(Text(String(localized: L10n.Saved.devicesForgetAction))) {
							model.forget(request.peerId)
						},
						secondaryButton: .cancel()
					)
				case .block:
					return Alert(
						title: Text(String(localized: L10n.Saved.devicesBlockConfirmTitle)),
						message: Text(L10n.Saved.devicesBlockConfirmBody(device: name)),
						primaryButton: .destructive(Text(String(localized: L10n.Saved.devicesBlockAction))) {
							model.block(request.peerId)
						},
						secondaryButton: .cancel()
					)
				}
			}
	}
}

// MARK: - Network

private struct MacNetworkSettings: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SettingsModel
	@FocusState private var focusedServer: Int?

	private var state: SettingsState { model.state }
	private var isOnline: Bool { state.endpointId?.isEmpty == false }

	var body: some View {
		Form {
			Section {
				HStack(spacing: 10) {
					Image(systemSymbol: .wifi)
						.font(.system(size: 17, weight: .medium))
						.foregroundStyle(.white)
						.frame(width: 34, height: 34)
						.background(colors.accentFilled, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
					VStack(alignment: .leading, spacing: 1) {
						Text(String(localized: isOnline ? L10n.Mac.networkReady : L10n.Mac.networkStarting)).fontWeight(.semibold)
						Text(String(localized: statusLine)).font(.caption).foregroundStyle(.secondary)
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					Circle()
						.fill(isOnline ? colors.success : Color.secondary.opacity(0.5))
						.frame(width: 8, height: 8)
						.accessibilityHidden(true)
				}
			}
			Section {
				Picker(String(localized: L10n.Mac.relayServersLabel), selection: Binding(
					get: { state.relayMode }, set: { model.setRelayMode($0) }
				)) {
					ForEach(RelayPreferenceMode.allCases, id: \.self) { Text(relayModeLabel($0)).tag($0) }
				}
				.pickerStyle(.menu)
				.disabled(state.isApplyingRelayConfiguration)
			} header: {
				Text(String(localized: L10n.Mac.connection))
			} footer: {
				MacFormFooter(String(localized: relayModeDescription(state.relayMode)))
			}
			if state.relayMode.usesCustomRelayURLs {
				servers
			}
			Section {
				Label {
					VStack(alignment: .leading, spacing: 2) {
						Text(String(localized: L10n.Mac.aboutRelays))
						Text(String(localized: L10n.Relay.privacyDescription))
							.font(.caption)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
				} icon: {
					Image(systemSymbol: .lock).foregroundStyle(.secondary)
				}
			}
			applyRow
		}
		.formStyle(.grouped)
	}

	private var statusLine: String.LocalizationValue {
		switch state.relayMode {
		case .automatic: L10n.Mac.networkStatusAutomatic
		case .localOnly: L10n.Mac.networkStatusDirect
		case .strictCustom, .customWithDirectFallback: L10n.Mac.networkStatusCustom
		}
	}

	private var servers: some View {
		Section {
			ForEach(Array(state.relayURLs.indices), id: \.self) { index in
				VStack(alignment: .leading, spacing: 4) {
					TextField("", text: Binding(
						get: { state.relayURLs.indices.contains(index) ? state.relayURLs[index] : "" },
						set: { model.setRelayURL($0, at: index) }
					), prompt: Text(verbatim: "https://relay.example.com"))
					.labelsHidden()
					.textFieldStyle(.plain)
					.font(.system(size: 11.5, design: .monospaced))
					.autocorrectionDisabled()
					.focused($focusedServer, equals: index)
					if let error = state.relayValidationError, error.urlIndex == index {
						Text(relayValidationText(error)).font(.caption).foregroundStyle(colors.danger)
					}
				}
			}
			HStack(spacing: 0) {
				Button(action: model.addRelayURL) { Image(systemSymbol: .plus).frame(width: 22, height: 18) }
					.disabled(state.relayURLs.count >= RelayConfigurationValidator.maximumRelayCount)
					.accessibilityLabel(String(localized: L10n.Relay.addUrl))
				Divider().frame(height: 14)
				Button {
					let index = focusedServer ?? state.relayURLs.count - 1
					if state.relayURLs.indices.contains(index) { model.removeRelayURL(at: index) }
				} label: {
					Image(systemSymbol: .minus).frame(width: 22, height: 18)
				}
				.disabled(state.relayURLs.isEmpty)
				.accessibilityLabel(String(localized: L10n.Relay.removeUrl))
				Spacer()
			}
			.buttonStyle(.borderless)
			.disabled(state.isApplyingRelayConfiguration)
		} header: {
			Text(String(localized: L10n.Mac.yourRelayServers))
		} footer: {
			VStack(alignment: .leading, spacing: 6) {
				if state.relayMode == .strictCustom {
					MacCaution(text: String(localized: L10n.Relay.strictWarning))
				}
				if let error = state.relayValidationError, error.urlIndex == nil {
					Text(relayValidationText(error)).foregroundStyle(colors.danger)
				}
				MacFormFooter(String(localized: L10n.Mac.relayServersFooter))
			}
		}
	}

	private var applyRow: some View {
		HStack(spacing: 12) {
			// Only once there's a change to apply; a running share alone isn't a problem.
			if let problem = state.relayConfigurationIsDirty && state.hasActiveNetworkWork
				? L10n.Relay.applyActiveTransfers : state.relayApplyErrorKey {
				Text(String(localized: problem)).font(.caption).foregroundStyle(colors.danger)
					.frame(maxWidth: .infinity, alignment: .leading)
			} else {
				Text(String(localized: L10n.Relay.applyRestartDescription)).font(.caption).foregroundStyle(.secondary)
					.frame(maxWidth: .infinity, alignment: .leading)
			}
			if state.isApplyingRelayConfiguration { ProgressView().controlSize(.small) }
			let canApply = state.relayConfigurationIsDirty && !state.isApplyingRelayConfiguration && !state.hasActiveNetworkWork
			if canApply {
				Button(String(localized: L10n.Relay.apply), action: model.applyRelayConfiguration)
					.prominentButtonStyle()
					.keyboardShortcut(.defaultAction)
			} else {
				Button(String(localized: L10n.Relay.apply), action: model.applyRelayConfiguration)
					.disabled(true)
			}
		}
		.fixedSize(horizontal: false, vertical: true)
		.listRowBackground(Color.clear)
	}
}

private func relayValidationText(_ error: RelayConfigurationValidationError) -> String {
	switch error {
	case .missingURL: return String(localized: L10n.Relay.validationMissingUrl)
	case .tooManyURLs: return L10n.Relay.validationTooManyUrls(maximum: RelayConfigurationValidator.maximumRelayCount)
	case .httpsRequired(let index): return L10n.Relay.validationHttpsRequired(line: index + 1)
	case .invalidURL(let index): return L10n.Relay.validationInvalidUrl(line: index + 1)
	case .duplicateURL(let index): return L10n.Relay.validationDuplicateUrl(line: index + 1)
	}
}

// MARK: - Storage

private struct MacStorageSettings: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SettingsModel
	@ObservedObject var receiveModel: ReceiveModel
	@State private var confirmsDelete = false
	@State private var confirmsClear = false

	private var storage: StorageBreakdown { model.state.storage ?? StorageBreakdown() }
	private var isBusy: Bool {
		model.state.isCalculatingStorage || model.state.isCleaningStorage || model.state.isDeletingTransfers
	}
	private var hasHistory: Bool {
		receiveModel.coreState.transfers.contains { $0.direction == .receive && $0.status.isTerminalReceiveHistory }
	}
	private var hasTransfers: Bool { !receiveModel.coreState.transfers.isEmpty || storage.transferCache > 0 }

	private var parts: [(String.LocalizationValue, UInt64, Color)] {
		[
			(L10n.Mac.receivedFiles, storage.receivedFiles, colors.accentFilled),
			(L10n.Mac.transferData, storage.transferCache, colors.accent.opacity(0.45)),
			(L10n.Mac.temporaryFiles, storage.temporary, Color.secondary.opacity(0.4)),
		]
	}

	var body: some View {
		Form {
			Section { usage }
			Section {
				row(L10n.Mac.freeUpSpaceLabel, L10n.Storage.freeUpSpaceCaption) {
					Button(String(localized: L10n.Mac.freeUpSpace), action: model.freeUpSpace)
						.disabled(isBusy || storage.temporary == 0)
				}
				row(L10n.Mac.clearHistoryLabel, L10n.Settings.clearHistoryFooter) {
					Button(String(localized: L10n.Mac.clearEllipsis)) { confirmsClear = true }
						.disabled(!hasHistory || receiveModel.state.isDeletingHistory)
				}
				row(L10n.Mac.deleteAllLabel, L10n.Storage.deleteTransfersCaption) {
					Button(String(localized: L10n.Mac.deleteAllEllipsis), role: .destructive) { confirmsDelete = true }
						.foregroundStyle(hasTransfers && !isBusy ? colors.danger : .secondary)
						.disabled(isBusy || !hasTransfers)
				}
			} footer: {
				MacFormFooter(String(localized: L10n.Mac.storageNote))
			}
		}
		.formStyle(.grouped)
		.scrollDisabled(true)
		.task { model.loadStorageUsage() }
		.alert(Text(String(localized: L10n.Receive.clearHistoryTitle)), isPresented: $confirmsClear) {
			Button(String(localized: L10n.Receive.clearHistory), role: .destructive) {
				receiveModel.requestClearHistory()
				receiveModel.confirmHistoryDelete()
			}
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
		} message: {
			Text(String(localized: L10n.Receive.clearHistoryDescription))
		}
		.alert(Text(String(localized: L10n.Storage.deleteTransfers)), isPresented: $confirmsDelete) {
			Button(String(localized: L10n.Storage.deleteTransfers), role: .destructive, action: model.deleteAllTransfers)
			Button(String(localized: L10n.Button.cancel), role: .cancel) {}
		} message: {
			Text(String(localized: L10n.Storage.deleteTransfersDescription))
		}
	}

	private var usage: some View {
		VStack(alignment: .leading, spacing: 10) {
			HStack(alignment: .firstTextBaseline, spacing: 6) {
				Text(formatBytes(storage.total)).font(.system(size: 20, weight: .semibold))
				Text(String(localized: L10n.Mac.onThisMac)).foregroundStyle(.secondary)
				Spacer()
				if model.state.isCalculatingStorage { ProgressView().controlSize(.small) }
			}
			GeometryReader { proxy in
				HStack(spacing: 1) {
					ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
						if storage.total > 0, part.1 > 0 {
							part.2.frame(width: max(2, proxy.size.width * CGFloat(part.1) / CGFloat(storage.total)))
						}
					}
					Spacer(minLength: 0)
				}
			}
			.frame(height: 8)
			.background(Color.primary.opacity(0.08))
			.clipShape(Capsule())
			LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), spacing: 8) {
				ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
					HStack(alignment: .firstTextBaseline, spacing: 6) {
						Circle().fill(part.2).frame(width: 8, height: 8)
						VStack(alignment: .leading, spacing: 0) {
							Text(String(localized: part.0))
							Text(formatBytes(part.1)).font(.caption).foregroundStyle(.secondary)
						}
					}
				}
			}
		}
		.padding(.vertical, 4)
	}

	private func row<Trailing: View>(
		_ title: String.LocalizationValue, _ caption: String.LocalizationValue, @ViewBuilder trailing: () -> Trailing
	) -> some View {
		LabeledContent {
			trailing()
		} label: {
			Text(String(localized: title))
			Text(String(localized: caption))
		}
	}
}

// MARK: - About

private struct MacAboutSettings: View {
	@Environment(\.vniColors) private var colors
	@Environment(\.openWindow) private var openWindow
	@Environment(\.openURL) private var openURL
	@ObservedObject var model: SettingsModel

	private static let licenseURL = URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!

	var body: some View {
		VStack(alignment: .leading, spacing: MacMetrics.groupSpacing) {
			HStack(spacing: 14) {
				BrandMark(size: 56)
				VStack(alignment: .leading, spacing: 2) {
					Text(verbatim: "VniDrop").font(.system(size: 17, weight: .bold))
					Text(L10n.Format.separatedPair(first: L10n.Mac.version(version: model.state.appVersion), second: "Apache 2.0"))
						.font(.caption).foregroundStyle(.secondary)
					Text(String(localized: L10n.About.tagline)).font(.caption).foregroundStyle(.secondary)
				}
			}
			HStack(alignment: .top, spacing: 12) {
				column(L10n.Mac.aboutIs, [L10n.About.isDirect, L10n.About.isEncrypted, L10n.About.isInControl,
					L10n.About.isNoAccount, L10n.About.isOpen], symbol: .checkmark, tint: colors.success)
				column(L10n.Mac.aboutIsnt, [L10n.About.isntCloud, L10n.About.isntPublic, L10n.About.isntSync],
					symbol: .xmark, tint: .secondary)
			}
			.fixedSize(horizontal: false, vertical: true)
			MacGroup {
				link(String(localized: L10n.About.licenseLabel), detail: "Apache 2.0") { openURL(Self.licenseURL) }
				link(String(localized: L10n.Mac.privacyPolicy)) { openURL(AppConfig.privacyPolicyURL) }
				HStack(spacing: 10) {
					MacTitleSubtitle(title: String(localized: L10n.Mac.reportProblem), subtitle: String(localized: L10n.Mac.reportProblemBody))
					Button(String(localized: L10n.Mac.reportProblemEllipsis)) { openWindow(id: macReportWindowId) }
				}
				.macRow()
			}
		}
		.padding(MacMetrics.margin)
	}

	private func link(_ title: String, detail: String? = nil, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			HStack(spacing: 6) {
				Text(title).frame(maxWidth: .infinity, alignment: .leading)
				if let detail { Text(detail).foregroundStyle(.secondary) }
				Image(systemSymbol: .chevronRight).font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
			}
			.macRow()
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}

	private func column(
		_ title: String.LocalizationValue, _ items: [String.LocalizationValue], symbol: SFSymbol, tint: Color
	) -> some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(String(localized: title)).fontWeight(.semibold).padding(.leading, 2)
			VStack(alignment: .leading, spacing: 8) {
				ForEach(Array(items.enumerated()), id: \.offset) { _, item in
					HStack(alignment: .firstTextBaseline, spacing: 6) {
						Image(systemSymbol: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(tint)
						Text(String(localized: item)).font(.caption).fixedSize(horizontal: false, vertical: true)
					}
				}
			}
			.padding(12)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
			.macCard()
		}
		.frame(maxWidth: .infinity, alignment: .topLeading)
	}
}

/// A grouped form's note: small, grey, left-aligned.
struct MacFormFooter: View {
	let text: String
	init(_ text: String) { self.text = text }

	var body: some View {
		Text(text)
			.font(.caption)
			.foregroundStyle(.secondary)
			.fixedSize(horizontal: false, vertical: true)
			.frame(maxWidth: .infinity, alignment: .leading)
	}
}

// MARK: - Report a Problem

/// The Report a Problem window (480 × 560), from Settings › About and the Help menu.
struct MacReportWindow: View {
	@Environment(\.dismiss) private var dismiss
	@ObservedObject var model: SettingsModel

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text(String(localized: L10n.Mac.reportIntro)).font(.caption).foregroundStyle(.secondary)
			field(L10n.Bug.reportWhatLabel, lines: 3, text: Binding(get: { model.state.bugWhatHappened }, set: { model.setBugWhatHappened($0) }))
			field(L10n.Bug.reportExpectedLabel, lines: 2, text: Binding(get: { model.state.bugExpected }, set: { model.setBugExpected($0) }))
			field(L10n.Mac.stepsLabel, lines: 2, text: Binding(get: { model.state.bugSteps }, set: { model.setBugSteps($0) }))
			field(L10n.Mac.contactLabel, prompt: L10n.Mac.contactHint, lines: 1,
				text: Binding(get: { model.state.bugContact }, set: { model.setBugContact($0) }))
			VStack(alignment: .leading, spacing: 2) {
				Toggle(String(localized: L10n.Mac.includeLogs), isOn: Binding(
					get: { model.state.bugIncludeLogs }, set: { model.setBugIncludeLogs($0) }
				))
				.toggleStyle(.checkbox)
				Text(model.state.bugLogPreviewBytes > 0
					? L10n.Mac.logsCaption(size: formatBytes(UInt64(model.state.bugLogPreviewBytes)))
					: String(localized: L10n.Bug.reportIncludeLogsDescription))
					.font(.caption)
					.foregroundStyle(.secondary)
					.padding(.leading, 20)
			}
			if let error = model.state.bugReportError {
				MacInlineError(title: String(localized: L10n.Mac.reportProblem), message: error.resolved())
			}
			Spacer(minLength: 0)
			HStack(spacing: 8) {
				Spacer()
				if model.state.isSubmittingBugReport { ProgressView().controlSize(.small) }
				Button(String(localized: L10n.Button.cancel)) {
					model.cancelBugReport()
					dismiss()
				}
				.keyboardShortcut(.cancelAction)
				Button(String(localized: L10n.Mac.sendReport)) {
					model.submitBugReport(onSuccess: { dismiss() })
				}
				.prominentButtonStyle()
				.keyboardShortcut(.defaultAction)
				.disabled(model.state.isSubmittingBugReport || !model.state.hasRequiredBugAnswers)
			}
		}
		.disabled(model.state.isSubmittingBugReport)
		.padding(MacMetrics.margin)
		.frame(width: 480, height: 520)
		.onAppear(perform: model.prepareBugReport)
	}

	private func field(
		_ label: String.LocalizationValue, prompt: String.LocalizationValue? = nil, lines: Int, text: Binding<String>
	) -> some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(String(localized: label)).fontWeight(.semibold)
			TextField("", text: text, prompt: prompt.map { Text(String(localized: $0)) }, axis: .vertical)
				.labelsHidden()
				.lineLimit(lines, reservesSpace: true)
				.textFieldStyle(.roundedBorder)
		}
	}
}
#endif
