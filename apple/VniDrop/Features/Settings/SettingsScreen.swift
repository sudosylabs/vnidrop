import SwiftUI
import SFSafeSymbols

/// Settings: toolbar tabs in the macOS Settings window, a pushed grouped list
/// elsewhere. The model's `selectedSection` stays the source of truth.
struct SettingsScreen: View {
	@ObservedObject var model: SettingsModel
	@ObservedObject var receiveModel: ReceiveModel
	let windowClass: WindowClass

	var body: some View {
		#if os(macOS)
		SettingsTabs(model: model, receiveModel: receiveModel)
		#else
		SettingsList(model: model, receiveModel: receiveModel)
		#endif
	}
}

#if os(macOS)
private enum SettingsTab: Hashable {
	case general, network, storage, bugReport, about

	init(_ section: SettingsSection) {
		switch section {
		case .overview, .preferences, .appearance, .notifications: self = .general
		case .network: self = .network
		case .storage: self = .storage
		case .bugReport: self = .bugReport
		case .about: self = .about
		}
	}

	var section: SettingsSection {
		switch self {
		case .general: return .preferences
		case .network: return .network
		case .storage: return .storage
		case .bugReport: return .bugReport
		case .about: return .about
		}
	}
}

private struct SettingsTabs: View {
	@ObservedObject var model: SettingsModel
	@ObservedObject var receiveModel: ReceiveModel
	@State private var confirmsClearHistory = false

	private var hasHistory: Bool {
		receiveModel.coreState.transfers.contains { $0.direction == .receive && $0.status.isTerminalReceiveHistory }
	}

	private var selection: Binding<SettingsTab> {
		Binding(
			get: { SettingsTab(model.state.selectedSection) },
			set: { model.selectSection($0.section) }
		)
	}

	var body: some View {
		TabView(selection: selection) {
			Tab(value: SettingsTab.general) {
				Form {
					PreferencesSettings(model: model)
					AppearanceSettings(model: model)
					NotificationSettings(model: model)
					Section {
						// What clearing keeps sits under the label, where it is read
						// before the button, not in a footer below the group.
						LabeledContent {
							Button(String(localized: L10n.Settings.clearTransferHistoryEllipsis)) {
								confirmsClearHistory = true
							}
							.disabled(!hasHistory || receiveModel.state.isDeletingHistory)
						} label: {
							Text(String(localized: L10n.Linux.deviceTransferHistory))
							Text(String(localized: L10n.Settings.clearHistoryFooter))
						}
					}
				}
				.formStyle(.grouped)
				.alert(Text(String(localized: L10n.Receive.clearHistoryTitle)), isPresented: $confirmsClearHistory) {
					Button(String(localized: L10n.Receive.clearHistory), role: .destructive) {
						receiveModel.requestClearHistory()
						receiveModel.confirmHistoryDelete()
					}
					Button(String(localized: L10n.Button.cancel), role: .cancel) {}
				} message: {
					Text(String(localized: L10n.Receive.clearHistoryDescription))
				}
			} label: {
				Label(String(localized: L10n.Settings.general), systemSymbol: .gearshape)
			}
			Tab(value: SettingsTab.network) {
				Form { NetworkSettings(model: model) }.formStyle(.grouped)
			} label: {
				Label(String(localized: L10n.Settings.networkTitle), systemSymbol: .network)
			}
			Tab(value: SettingsTab.storage) {
				Form { StorageSettings(model: model) }.formStyle(.grouped)
			} label: {
				Label(String(localized: L10n.Storage.title), systemSymbol: .internaldrive)
			}
			Tab(value: SettingsTab.bugReport) {
				Form { BugReportSettings(model: model) }.formStyle(.grouped)
			} label: {
				Label(String(localized: L10n.About.bugReport), systemSymbol: .ladybug)
			}
			Tab(value: SettingsTab.about) {
				Form { AboutSettings(model: model) }.formStyle(.grouped)
			} label: {
				Label(String(localized: L10n.About.title), systemSymbol: .infoCircle)
			}
		}
	}
}
#else
private struct SettingsList: View {
	@ObservedObject var model: SettingsModel
	@ObservedObject var receiveModel: ReceiveModel
	@State private var showBugReport = false
	@State private var confirmsClearHistory = false

	private var path: Binding<[SettingsSection]> {
		Binding(
			get: {
				switch model.state.selectedSection {
				case .overview, .bugReport: return []
				case let section: return [section]
				}
			},
			set: { newPath in model.selectSection(newPath.last ?? .overview) }
		)
	}

	private var hasHistory: Bool {
		receiveModel.coreState.transfers.contains { $0.direction == .receive && $0.status.isTerminalReceiveHistory }
	}

	var body: some View {
		NavigationStack(path: path) {
			Form {
				Section {
					link(.preferences, L10n.Device.nameTitle, value: model.state.username)
				} footer: {
					Text(String(localized: L10n.Settings.deviceNameFooter))
				}
				Section {
					if model.state.supportsCustomReceiveFolders {
						link(.preferences, L10n.Settings.saveReceivedTo, value: model.state.receiveFolder?.displayName)
					} else {
						// The folder is fixed to the app's Documents, so the row opens it in Files.
						Button(action: receiveModel.showReceivedFiles) {
							SettingsRow(title: String(localized: L10n.Settings.saveReceivedTo),
								value: model.state.receiveFolder?.displayName, showsChevron: true)
						}
						.foregroundStyle(.primary)
						.disabled(!receiveModel.canShowReceivedFiles)
					}
					link(.notifications, L10n.Notifications.title,
						value: model.state.notificationPermission == .granted ? String(localized: L10n.Windows.on) : nil)
					link(.network, L10n.Settings.networkTitle, value: model.state.relayMode == .automatic
						? String(localized: L10n.Settings.networkDefaultRelays) : relayModeLabel(model.state.relayMode))
					link(.appearance, L10n.Appearance.title, value: themeModeLabel(model.state.themeMode))
				}
				Section {
					link(.storage, L10n.Storage.title, value: model.state.storage.map { formatBytes($0.total) })
					link(.about, L10n.Linux.about, value: nil)
					Button { showBugReport = true } label: {
						SettingsRow(title: String(localized: L10n.Settings.reportProblem), value: nil, showsChevron: true)
					}
					.foregroundStyle(.primary)
				}
				Section {
					Button(String(localized: L10n.Settings.clearTransferHistory), role: .destructive) {
						confirmsClearHistory = true
					}
					.disabled(!hasHistory || receiveModel.state.isDeletingHistory)
				} footer: {
					Text(String(localized: L10n.Settings.clearHistoryFooter))
				}
			}
			.formStyle(.grouped)
			.listSectionSpacing(.compact)
			.navigationTitle(Text(String(localized: L10n.Settings.title)))
			.onAppear { if model.state.storage == nil { model.loadStorageUsage() } }
			.navigationDestination(for: SettingsSection.self) { section in
				Form {
					SettingsSectionContent(model: model, section: section)
				}
				.formStyle(.grouped)
				.navigationTitle(Text(String(localized: section.titleKey)))
				.navigationBarTitleDisplayMode(.inline)
			}
			.sheet(isPresented: $showBugReport) {
				BugReportSheet(model: model)
			}
			// The Transfers tab hosts the receive model's own confirmation, which
			// cannot present while another tab is showing, so this asks here and
			// then runs the same request and confirm pair.
			.alert(Text(String(localized: L10n.Receive.clearHistoryTitle)), isPresented: $confirmsClearHistory) {
				Button(String(localized: L10n.Receive.clearHistory), role: .destructive) {
					receiveModel.requestClearHistory()
					receiveModel.confirmHistoryDelete()
				}
				Button(String(localized: L10n.Button.cancel), role: .cancel) {}
			} message: {
				Text(String(localized: L10n.Receive.clearHistoryDescription))
			}
		}
	}

	private func link(_ section: SettingsSection, _ title: String.LocalizationValue, value: String?) -> some View {
		NavigationLink(value: section) {
			SettingsRow(title: String(localized: title), value: value, showsChevron: false)
		}
	}
}

private struct SettingsSectionContent: View {
	@ObservedObject var model: SettingsModel
	let section: SettingsSection

	var body: some View {
		switch section {
		case .overview, .bugReport:
			EmptyView()
		case .preferences:
			PreferencesSettings(model: model)
		case .appearance:
			AppearanceSettings(model: model)
		case .notifications:
			NotificationSettings(model: model)
			// iOS suspends the app in the background, so serving and receiving
			// stop there; saying so keeps the platform limit from reading as a bug.
			Section {
				Text(String(localized: L10n.Settings.iosBackgroundNoticeBody))
					.font(.footnote)
					.foregroundStyle(.secondary)
			} header: {
				Text(String(localized: L10n.Settings.iosBackgroundNoticeTitle))
			}
		case .network:
			NetworkSettings(model: model)
		case .storage:
			StorageSettings(model: model)
		case .about:
			AboutSettings(model: model)
		}
	}
}

/// A plain settings row: label, then its current value, as the canvas draws it.
/// `NavigationLink` supplies its own chevron; buttons that push a sheet ask for one.
private struct SettingsRow: View {
	let title: String
	let value: String?
	let showsChevron: Bool

	var body: some View {
		HStack(spacing: 12) {
			Text(title).foregroundStyle(.primary)
			Spacer(minLength: 8)
			if let value {
				Text(value).foregroundStyle(.secondary).lineLimit(1)
			}
			if showsChevron {
				Image(systemSymbol: .chevronForward)
					.font(.footnote.weight(.semibold))
					.foregroundStyle(.tertiary)
					.accessibilityHidden(true)
			}
		}
	}
}
#endif

func relayModeLabel(_ mode: RelayPreferenceMode) -> String {
	switch mode {
	case .automatic: return String(localized: L10n.Relay.modeAutomatic)
	case .strictCustom: return String(localized: L10n.Relay.modeCustom)
	case .customWithDirectFallback: return String(localized: L10n.Relay.modeCustomDirectFallback)
	case .localOnly: return String(localized: L10n.Relay.modeLocalOnly)
	}
}

func relayModeDescription(_ mode: RelayPreferenceMode) -> String.LocalizationValue {
	switch mode {
	case .automatic: return L10n.Relay.modeAutomaticDescription
	case .strictCustom: return L10n.Relay.modeCustomDescription
	case .customWithDirectFallback: return L10n.Relay.modeCustomDirectFallbackDescription
	case .localOnly: return L10n.Relay.modeLocalOnlyDescription
	}
}

func relayModeFooter(_ mode: RelayPreferenceMode) -> String {
	let description = String(localized: relayModeDescription(mode))
	switch mode {
	case .localOnly:
		return description
	case .automatic, .strictCustom, .customWithDirectFallback:
		return description + " " + String(localized: L10n.Relay.privacyFollowUp)
	}
}

func themeModeLabel(_ mode: ThemeMode) -> String {
	switch mode {
	case .system: return String(localized: L10n.Appearance.systemMode)
	case .light: return String(localized: L10n.Appearance.lightMode)
	case .dark: return String(localized: L10n.Appearance.darkMode)
	}
}
