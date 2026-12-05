import SwiftUI
import SFSafeSymbols

/// Settings: toolbar tabs in the macOS Settings window, a pushed grouped list
/// elsewhere. The model's `selectedSection` stays the source of truth.
struct SettingsScreen: View {
	@ObservedObject var model: SettingsModel
	let windowClass: WindowClass

	var body: some View {
		#if os(macOS)
		SettingsTabs(model: model)
		#else
		SettingsList(model: model)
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
					NotificationSettings(model: model, showsTitle: true)
				}
				.formStyle(.grouped)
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
	@State private var showBugReport = false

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

	private var notificationsValue: String? {
		model.state.notificationPermission == .granted ? String(localized: L10n.Notifications.allowed) : nil
	}

	var body: some View {
		NavigationStack(path: path) {
			Form {
				// iOS suspends the app in the background, so serving/receiving
				// can't run indefinitely there (unlike macOS). Tell users up
				// front so the platform limit doesn't read as a bug.
				Section {
					Label {
						VStack(alignment: .leading, spacing: 4) {
							Text(String(localized: L10n.Settings.iosBackgroundNoticeTitle))
								.font(.subheadline.weight(.semibold))
							Text(String(localized: L10n.Settings.iosBackgroundNoticeBody))
								.font(.footnote)
								.foregroundStyle(.secondary)
						}
					} icon: {
						Image(systemSymbol: .moonZzzFill).foregroundStyle(.indigo)
					}
					.padding(.vertical, 2)
				}
				Section {
					NavigationLink(value: SettingsSection.preferences) {
						SettingsRow(icon: .personFill, tint: .blue, title: String(localized: L10n.Preferences.title), value: model.state.username)
					}
				}
				Section {
					NavigationLink(value: SettingsSection.appearance) {
						SettingsRow(icon: .sunMaxFill, tint: .indigo, title: String(localized: L10n.Appearance.title), value: themeModeLabel(model.state.themeMode))
					}
					NavigationLink(value: SettingsSection.notifications) {
						SettingsRow(icon: .bellBadgeFill, tint: .red, title: String(localized: L10n.Notifications.title), value: notificationsValue)
					}
				}
				Section(String(localized: L10n.Settings.advancedTitle)) {
					NavigationLink(value: SettingsSection.network) {
						SettingsRow(icon: .network, tint: .green, title: String(localized: L10n.Settings.networkTitle), value: relayModeLabel(model.state.relayMode))
					}
					NavigationLink(value: SettingsSection.storage) {
						SettingsRow(icon: .internaldrive, tint: .gray, title: String(localized: L10n.Storage.title), value: nil)
					}
					Button { showBugReport = true } label: {
						SettingsRow(icon: .ladybugFill, tint: .orange, title: String(localized: L10n.About.bugReport), value: nil)
					}
				}
				Section {
					NavigationLink(value: SettingsSection.about) {
						SettingsRow(icon: .infoCircleFill, tint: .gray, title: String(localized: L10n.About.title), value: nil)
					}
				}
			}
			.formStyle(.grouped)
			.navigationTitle(Text(String(localized: L10n.Settings.title)))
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
		case .network:
			NetworkSettings(model: model)
		case .storage:
			StorageSettings(model: model)
		case .about:
			AboutSettings(model: model)
		}
	}
}

/// A settings row with a coloured icon tile, as in the system Settings app.
private struct SettingsRow: View {
	let icon: SFSymbol
	let tint: Color
	let title: String
	let value: String?

	var body: some View {
		HStack(spacing: 12) {
			Image(systemSymbol: icon)
				.font(.system(size: 15, weight: .semibold))
				.foregroundStyle(.white)
				.frame(width: 29, height: 29)
				.background(tint.gradient, in: .rect(cornerRadius: 7))
				.accessibilityHidden(true)
			Text(title).foregroundStyle(.primary)
			Spacer()
			if let value {
				Text(value).foregroundStyle(.secondary).lineLimit(1)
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

func themeModeLabel(_ mode: ThemeMode) -> String {
	switch mode {
	case .system: return String(localized: L10n.Appearance.systemMode)
	case .light: return String(localized: L10n.Appearance.lightMode)
	case .dark: return String(localized: L10n.Appearance.darkMode)
	}
}
