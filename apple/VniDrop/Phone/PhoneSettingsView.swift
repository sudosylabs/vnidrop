#if os(iOS)
import SFSafeSymbols
import SwiftUI

/// Settings, a sheet from the gear. Sub-pages push inside it; changes apply at
/// once, except the relay choice, which waits for Apply.
struct PhoneSettingsView: View {
	@ObservedObject var model: SettingsModel
	@ObservedObject var receiveModel: ReceiveModel
	@ObservedObject var savedDevicesModel: SavedDevicesModel
	let onDone: () -> Void

	private var state: SettingsState { model.state }

	var body: some View {
		NavigationStack {
			List {
				Section {
					NavigationLink {
						PhoneDeviceNameView(model: model)
					} label: {
						LabeledContent(String(localized: L10n.Device.nameTitle), value: state.username)
					}
					if let id = state.endpointId, !id.isEmpty {
						PhoneDeviceIdRow(id: id)
					}
					if state.supportsCustomReceiveFolders {
						Button(action: model.chooseReceiveFolder) {
							LabeledContent(String(localized: L10n.Ios.saveTo)) {
								HStack(spacing: 6) {
									Text(state.receiveFolder?.displayName ?? "")
									Image(systemSymbol: .chevronRight).font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
								}
							}
							.contentShape(Rectangle())
						}
						.buttonStyle(.plain)
						.disabled(state.isValidatingFolder)
					}
				} header: {
					Text(String(localized: L10n.Ios.thisDevice))
				} footer: {
					Text(String(localized: L10n.Mac.deviceNameFooter))
				}
				Section {
					Picker(selection: Binding(get: { state.themeMode }, set: { model.setThemeMode($0) })) {
						ForEach(ThemeMode.allCases, id: \.self) { Text(themeModeLabel($0)).tag($0) }
					} label: {
						Label { Text(String(localized: L10n.Mac.appearanceLabel)) } icon: { PhoneSettingsIcon(symbol: .gearshape, color: .gray) }
					}
					.pickerStyle(.navigationLink)
					NavigationLink {
						PhoneNotificationsView(model: model)
					} label: {
						row(L10n.Notifications.title, icon: .bellFill, color: .red,
							value: String(localized: state.notificationPermission == .granted ? L10n.Ios.on : L10n.Ios.off))
					}
				}
				Section {
					// A value link like the device rows inside it: a view link here pushed the
					// Devices list again on top of the device page a row opened.
					NavigationLink(value: PhoneRoute.allDevices) {
						row(L10n.Nav.savedDevices, icon: .person2Fill, color: Color(red: 0.55, green: 0.18, blue: 0.88),
							value: "\(savedDevicesModel.state.savedDevices.count)")
					}
					NavigationLink {
						PhoneNetworkView(model: model)
					} label: {
						row(L10n.Settings.networkTitle, icon: .wifi, color: .blue, value: networkValue)
					}
					NavigationLink {
						PhoneStorageView(model: model, receiveModel: receiveModel)
					} label: {
						row(L10n.Storage.title, icon: .internaldriveFill, color: .green,
							value: state.storage.map { formatBytes($0.total) } ?? "")
					}
				}
				Section {
					NavigationLink(String(localized: L10n.Ios.aboutVnidrop)) { PhoneAboutView(model: model) }
					NavigationLink(String(localized: L10n.Mac.reportProblem)) { PhoneReportView(model: model) }
				}
			}
			.listStyle(.insetGrouped)
			.headerProminence(.increased)
			.navigationTitle(Text(String(localized: L10n.Nav.settings)))
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button(role: .confirm, action: onDone) {
						Label(String(localized: L10n.Common.done), systemSymbol: .checkmark)
					}
				}
			}
			.navigationDestination(for: PhoneRoute.self) { route in
				switch route {
				case .device(let peerId): PhoneDeviceView(model: savedDevicesModel, peerId: peerId)
				case .allDevices: PhoneSettingsDevicesView(model: savedDevicesModel)
				case .history: EmptyView()
				}
			}
		}
		// Home's zoom namespace reaches this sheet. Its device rows would register
		// as second sources for the same ids as Home's rows, and its pages do not zoom.
		.environment(\.phoneZoomNamespace, nil)
		.platformPickers(settingsModel: model)
		.task {
			model.refreshNotificationPermission()
			model.loadStorageUsage()
		}
	}

	private var networkValue: String {
		switch state.relayMode {
		case .automatic: String(localized: L10n.Ios.modeAutomatic)
		case .localOnly: String(localized: L10n.Ios.modeLocal)
		case .customWithDirectFallback: String(localized: L10n.Ios.modeFirst)
		case .strictCustom: String(localized: L10n.Ios.modeOnly)
		}
	}

	private func row(_ title: String.LocalizationValue, icon: SFSymbol, color: Color, value: String) -> some View {
		LabeledContent {
			Text(value)
		} label: {
			Label { Text(String(localized: title)) } icon: { PhoneSettingsIcon(symbol: icon, color: color) }
		}
	}
}

/// The white glyph on a coloured square, as Settings rows have.
private struct PhoneSettingsIcon: View {
	let symbol: SFSymbol
	let color: Color

	var body: some View {
		Image(systemSymbol: symbol)
			.font(.system(size: 14, weight: .semibold))
			.foregroundStyle(.white)
			.frame(width: 29, height: 29)
			.background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
	}
}

// MARK: - Device name

private struct PhoneDeviceNameView: View {
	@ObservedObject var model: SettingsModel
	@FocusState private var focused: Bool

	var body: some View {
		List {
			Section {
				TextField(String(localized: L10n.Device.nameTitle), text: Binding(
					get: { model.state.username }, set: { model.setUsername($0) }
				))
				.focused($focused)
				.submitLabel(.done)
			} footer: {
				Text(String(localized: L10n.Mac.deviceNameFooter))
			}
		}
		.navigationTitle(Text(String(localized: L10n.Device.nameTitle)))
		.navigationBarTitleDisplayMode(.inline)
		.onAppear { focused = true }
	}
}

// MARK: - Notifications

private struct PhoneNotificationsView: View {
	@ObservedObject var model: SettingsModel

	private var permission: NotificationPermission { model.state.notificationPermission }

	var body: some View {
		List {
			Section {
				Toggle(String(localized: L10n.Notifications.localTitle), isOn: Binding(
					get: { permission == .granted },
					set: { on in
						// The system owns the permission: the first ask shows its
						// prompt, after that only Settings can change it.
						if on, permission == .notDetermined { model.requestNotifications() } else { model.openNotificationSettings() }
					}
				))
				.disabled(permission == .unsupported)
			} footer: {
				Text(String(localized: permission == .denied ? L10n.Notifications.permissionDenied : L10n.Ios.notificationsFooter))
			}
			Section(String(localized: L10n.Mac.notifyMeAbout)) {
				topic(.requests, L10n.Ios.topicRequests, L10n.Ios.topicRequestsDetail)
				topic(.offers, L10n.Mac.savedDevices, L10n.Notifications.topicOffers)
				topic(.deliveries, L10n.Ios.topicFinished, L10n.Notifications.topicDeliveries)
			}
			.disabled(permission != .granted)
		}
		.headerProminence(.increased)
		.navigationTitle(Text(String(localized: L10n.Notifications.title)))
		.navigationBarTitleDisplayMode(.inline)
		.onAppear { model.refreshNotificationPermission() }
	}

	private func topic(_ topic: NotificationTopic, _ title: String.LocalizationValue, _ detail: String.LocalizationValue) -> some View {
		Toggle(isOn: Binding(
			get: { !model.state.disabledNotificationTopics.contains(topic) },
			set: { model.setNotificationTopic(topic, enabled: $0) }
		)) {
			Text(String(localized: title))
			Text(String(localized: detail))
		}
	}
}

// MARK: - Devices

private struct PhoneSettingsDevicesView: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SavedDevicesModel

	var body: some View {
		List {
			if model.state.savedDevices.isEmpty {
				Section {
					ContentUnavailableView {
						Label(String(localized: L10n.Mac.noSavedDevices), systemSymbol: .person2)
					} description: {
						Text(String(localized: L10n.Ios.noSavedDevicesBody))
					}
				}
				.listRowBackground(Color.clear)
			} else {
				Section {
					ForEach(model.state.savedDevices) { PhoneDeviceRow(device: $0) }
				} header: {
					Text(String(localized: L10n.Mac.savedDevices))
				} footer: {
					Text(String(localized: L10n.Ios.savedDevicesFooter))
				}
			}
			Section {
				if model.state.blockedPeerIds.isEmpty {
					Text(String(localized: L10n.Mac.noBlockedDevices)).foregroundStyle(.secondary)
				} else {
					ForEach(model.state.blockedPeerIds, id: \.self) { peerId in
						HStack(spacing: 12) {
							PhoneDeviceGlyph(symbol: .nosign)
							Text(peerId)
								.font(.system(.footnote, design: .monospaced))
								.lineLimit(1)
								.truncationMode(.middle)
								.frame(maxWidth: .infinity, alignment: .leading)
							Button(String(localized: L10n.Mac.unblock)) { model.unblock(peerId) }
								.buttonStyle(.borderless)
								.foregroundStyle(colors.accent)
								.disabled(model.state.busyPeerIds.contains(peerId))
						}
					}
				}
			} header: {
				Text(String(localized: L10n.Mac.blockedDevices))
			} footer: {
				Text(String(localized: L10n.Ios.blockedFooter))
			}
		}
		.headerProminence(.increased)
		.navigationTitle(Text(String(localized: L10n.Nav.savedDevices)))
		.navigationBarTitleDisplayMode(.inline)
	}
}

// MARK: - Network

private struct PhoneNetworkView: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SettingsModel

	private var state: SettingsState { model.state }

	private let modes: [(RelayPreferenceMode, String.LocalizationValue, String.LocalizationValue)] = [
		(.automatic, L10n.Ios.modeAutomatic, L10n.Ios.modeAutomaticDescription),
		(.localOnly, L10n.Ios.modeLocal, L10n.Ios.modeLocalDescription),
		(.customWithDirectFallback, L10n.Ios.modeFirst, L10n.Ios.modeFirstDescription),
		(.strictCustom, L10n.Ios.modeOnly, L10n.Ios.modeOnlyDescription),
	]

	var body: some View {
		List {
			Section {
				ForEach(modes, id: \.0) { mode, title, detail in
					Button {
						model.setRelayMode(mode)
					} label: {
						HStack {
							VStack(alignment: .leading, spacing: 2) {
								Text(String(localized: title)).foregroundStyle(.primary)
								Text(String(localized: detail)).font(.subheadline).foregroundStyle(.secondary)
							}
							Spacer()
							if state.relayMode == mode {
								Image(systemSymbol: .checkmark).fontWeight(.semibold).foregroundStyle(colors.accent)
							}
						}
						.contentShape(Rectangle())
					}
					.buttonStyle(.plain)
					.accessibilityAddTraits(state.relayMode == mode ? .isSelected : [])
				}
			} header: {
				Text(String(localized: L10n.Relay.customUrlsLabel))
			} footer: {
				Text(String(localized: L10n.Ios.networkFooter))
			}
			.disabled(state.isApplyingRelayConfiguration)
			if state.relayMode.usesCustomRelayURLs {
				Section {
					ForEach(Array(state.relayURLs.indices), id: \.self) { index in
						VStack(alignment: .leading, spacing: 4) {
							TextField(text: Binding(
								get: { state.relayURLs.indices.contains(index) ? state.relayURLs[index] : "" },
								set: { model.setRelayURL($0, at: index) }
							), prompt: Text(verbatim: "https://relay.example.org")) { EmptyView() }
							.keyboardType(.URL)
							.textInputAutocapitalization(.never)
							.autocorrectionDisabled()
							if let error = state.relayValidationError, error.urlIndex == index {
								Text(phoneRelayValidationText(error)).font(.footnote).foregroundStyle(colors.danger)
							}
						}
					}
					.onDelete { offsets in offsets.sorted(by: >).forEach { model.removeRelayURL(at: $0) } }
					Button(String(localized: L10n.Ios.addRelay), action: model.addRelayURL)
						.foregroundStyle(colors.accent)
						.disabled(state.relayURLs.count >= RelayConfigurationValidator.maximumRelayCount)
				} header: {
					Text(String(localized: L10n.Ios.yourServers))
				} footer: {
					VStack(alignment: .leading, spacing: 6) {
						if let error = state.relayValidationError, error.urlIndex == nil {
							Text(phoneRelayValidationText(error)).foregroundStyle(colors.danger)
						}
						Text(String(localized: L10n.Mac.relayServersFooter))
					}
				}
				.disabled(state.isApplyingRelayConfiguration)
			}
			if state.relayConfigurationIsDirty {
				Section {
					Text(String(localized: state.hasActiveNetworkWork ? L10n.Relay.applyActiveTransfers
						: (state.relayApplyErrorKey ?? L10n.Relay.applyRestartDescription)))
						.font(.footnote)
						.foregroundStyle(state.hasActiveNetworkWork || state.relayApplyErrorKey != nil ? colors.danger : .secondary)
				}
				.listRowBackground(Color.clear)
			}
		}
		.headerProminence(.increased)
		.navigationTitle(Text(String(localized: L10n.Settings.networkTitle)))
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			if state.relayConfigurationIsDirty {
				ToolbarItem(placement: .confirmationAction) {
					Button(role: .confirm, action: model.applyRelayConfiguration) {
						if state.isApplyingRelayConfiguration { ProgressView() } else { Text(String(localized: L10n.Relay.apply)) }
					}
					.disabled(state.isApplyingRelayConfiguration || state.hasActiveNetworkWork)
				}
			}
		}
	}
}

private func phoneRelayValidationText(_ error: RelayConfigurationValidationError) -> String {
	switch error {
	case .missingURL: return String(localized: L10n.Relay.validationMissingUrl)
	case .tooManyURLs: return L10n.Relay.validationTooManyUrls(maximum: RelayConfigurationValidator.maximumRelayCount)
	case .httpsRequired(let index): return L10n.Relay.validationHttpsRequired(line: index + 1)
	case .invalidURL(let index): return L10n.Relay.validationInvalidUrl(line: index + 1)
	case .duplicateURL(let index): return L10n.Relay.validationDuplicateUrl(line: index + 1)
	}
}

// MARK: - Storage

private struct PhoneStorageView: View {
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SettingsModel
	@ObservedObject var receiveModel: ReceiveModel
	@State private var confirmsDelete = false

	private var storage: StorageBreakdown { model.state.storage ?? StorageBreakdown() }
	private var isBusy: Bool {
		model.state.isCalculatingStorage || model.state.isCleaningStorage || model.state.isDeletingTransfers
	}
	private var hasTransfers: Bool { !receiveModel.coreState.transfers.isEmpty || storage.transferCache > 0 }

	private var parts: [(String.LocalizationValue, UInt64, Color)] {
		[
			(L10n.Storage.receivedFiles, storage.receivedFiles, colors.accentFilled),
			(L10n.Storage.transferData, storage.transferCache, colors.accent.opacity(0.45)),
			(L10n.Storage.temporary, storage.temporary, Color.secondary.opacity(0.4)),
		]
	}

	var body: some View {
		List {
			Section {
				VStack(alignment: .leading, spacing: 10) {
					HStack(alignment: .firstTextBaseline, spacing: 6) {
						Text(formatBytes(storage.total)).font(.title2.bold())
						Text(L10n.Ios.onThisDevice(device: UIDevice.current.model)).foregroundStyle(.secondary)
						Spacer()
						if model.state.isCalculatingStorage { ProgressView() }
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
					.background(Color(.systemFill))
					.clipShape(Capsule())
				}
				.padding(.vertical, 6)
				ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
					LabeledContent {
						Text(formatBytes(part.1))
					} label: {
						Label { Text(String(localized: part.0)) } icon: { Circle().fill(part.2).frame(width: 10, height: 10) }
					}
				}
			}
			Section {
				Button(String(localized: L10n.Storage.freeUpSpace), action: model.freeUpSpace)
					.foregroundStyle(isBusy || storage.temporary == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(colors.accent))
					.disabled(isBusy || storage.temporary == 0)
			} footer: {
				Text(String(localized: L10n.Storage.freeUpSpaceCaption))
			}
			Section {
				Button(String(localized: L10n.Storage.deleteTransfers), role: .destructive) { confirmsDelete = true }
					.disabled(isBusy || !hasTransfers)
			} footer: {
				Text(String(localized: L10n.Storage.deleteTransfersCaption))
			}
		}
		.navigationTitle(Text(String(localized: L10n.Storage.title)))
		.navigationBarTitleDisplayMode(.inline)
		.task { model.loadStorageUsage() }
		.confirmationDialog(
			Text(String(localized: L10n.Storage.deleteTransfers)),
			isPresented: $confirmsDelete,
			titleVisibility: .visible
		) {
			Button(String(localized: L10n.Storage.deleteTransfers), role: .destructive, action: model.deleteAllTransfers)
		} message: {
			Text(String(localized: L10n.Storage.deleteTransfersDescription))
		}
	}
}

// MARK: - About

private struct PhoneAboutView: View {
	@Environment(\.openURL) private var openURL
	@Environment(\.vniColors) private var colors
	@ObservedObject var model: SettingsModel

	private static let licenseURL = URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!

	var body: some View {
		List {
			Section {
				VStack(spacing: 4) {
					BrandMark(size: 80).padding(.bottom, 10)
					Text(verbatim: "VniDrop").font(.title2.bold())
					Text(L10n.Format.separatedPair(first: L10n.Mac.version(version: model.state.appVersion), second: "Apache 2.0"))
						.font(.subheadline).foregroundStyle(.secondary)
					Text(String(localized: L10n.About.tagline))
						.font(.subheadline).foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
						.padding(.top, 6)
				}
				.frame(maxWidth: .infinity)
			}
			.listRowBackground(Color.clear)
			facts(L10n.Mac.aboutIs, AboutFacts.isItems, symbol: .checkmark, tint: colors.success)
			facts(L10n.Mac.aboutIsnt, AboutFacts.isntItems, symbol: .xmark, tint: .secondary)
			Section {
				link(String(localized: L10n.About.licenseLabel)) { openURL(Self.licenseURL) }
				link(String(localized: L10n.Mac.privacyPolicy)) { openURL(AppConfig.privacyPolicyURL) }
			}
		}
		.navigationTitle(Text(String(localized: L10n.About.title)))
		.navigationBarTitleDisplayMode(.inline)
	}

	private func facts(
		_ title: String.LocalizationValue, _ items: [String.LocalizationValue], symbol: SFSymbol, tint: Color
	) -> some View {
		Section(String(localized: title)) {
			ForEach(items.indices, id: \.self) { index in
				Label {
					Text(String(localized: items[index]))
				} icon: {
					Image(systemSymbol: symbol).foregroundStyle(tint).fontWeight(.semibold)
				}
			}
		}
	}

	private func link(_ title: String, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			HStack {
				Text(title).foregroundStyle(.primary)
				Spacer()
				Image(systemSymbol: .chevronRight).font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}
}

// MARK: - Report a Problem

private struct PhoneReportView: View {
	@Environment(\.dismiss) private var dismiss
	@ObservedObject var model: SettingsModel

	private var state: SettingsState { model.state }

	var body: some View {
		List {
			Section {
				field(L10n.Bug.reportWhatLabel, lines: 3, text: Binding(get: { state.bugWhatHappened }, set: { model.setBugWhatHappened($0) }))
				field(L10n.Bug.reportExpectedLabel, lines: 2, text: Binding(get: { state.bugExpected }, set: { model.setBugExpected($0) }))
				field(L10n.Mac.stepsLabel, prompt: L10n.Ios.optional, lines: 2,
					text: Binding(get: { state.bugSteps }, set: { model.setBugSteps($0) }))
				field(L10n.Mac.contactLabel, prompt: L10n.Mac.contactHint, lines: 1,
					text: Binding(get: { state.bugContact }, set: { model.setBugContact($0) }))
					.keyboardType(.emailAddress)
					.textInputAutocapitalization(.never)
			}
			Section {
				Toggle(String(localized: L10n.Bug.reportIncludeLogs), isOn: Binding(
					get: { state.bugIncludeLogs }, set: { model.setBugIncludeLogs($0) }
				))
			} footer: {
				Text(String(localized: L10n.Bug.reportIncludeLogsDescription))
			}
			if let error = state.bugReportError {
				Section {
					PhoneErrorCard(title: String(localized: L10n.Mac.reportProblem), message: error.resolved())
				}
				.listRowBackground(Color.clear)
				.listRowInsets(EdgeInsets())
			}
		}
		.disabled(state.isSubmittingBugReport)
		.navigationTitle(Text(String(localized: L10n.Mac.reportProblem)))
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .confirmationAction) {
				Button(role: .confirm) {
					model.submitBugReport(onSuccess: { dismiss() })
				} label: {
					if state.isSubmittingBugReport { ProgressView() } else { Text(String(localized: L10n.Send.title)) }
				}
				.disabled(state.isSubmittingBugReport || !state.hasRequiredBugAnswers)
			}
		}
		.onAppear(perform: model.prepareBugReport)
	}

	private func field(
		_ label: String.LocalizationValue, prompt: String.LocalizationValue? = nil, lines: Int, text: Binding<String>
	) -> some View {
		VStack(alignment: .leading, spacing: 4) {
			Text(String(localized: label)).font(.subheadline).foregroundStyle(.secondary)
			TextField("", text: text, prompt: prompt.map { Text(String(localized: $0)) }, axis: .vertical)
				.lineLimit(lines, reservesSpace: true)
		}
		.padding(.vertical, 2)
	}
}
#endif
