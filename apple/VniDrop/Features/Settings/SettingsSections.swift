import SwiftUI
import SFSafeSymbols

/// Settings section detail views, rebuilt as native `Form` content. Each view is
/// placed inside a parent `Form`, so it returns `Section`s / rows directly.

struct PreferencesSettings: View {
	@ObservedObject var model: SettingsModel

	var body: some View {
		#if os(macOS)
		macBody
		#else
		Section {
			TextField(String(localized: L10n.Device.nameTitle),
					  text: Binding(get: { model.state.username }, set: { model.setUsername($0) }))
		} footer: {
			Text(String(localized: L10n.Settings.deviceNameFooter))
		}
		if model.state.supportsCustomReceiveFolders {
			Section(String(localized: L10n.Preferences.receiveFolderTitle)) {
				LabeledContent {
					Button(String(localized: L10n.Button.chooseFolder), action: model.chooseReceiveFolder)
				} label: {
					Label {
						Text(model.state.receiveFolder?.displayName ?? String(localized: L10n.Value.unavailable))
							.lineLimit(1)
							.truncationMode(.middle)
					} icon: {
						Image(systemSymbol: .folder)
					}
				}
				if !model.isUsingDefaultReceiveFolder {
					Button(String(localized: L10n.Button.resetDefault), role: .cancel, action: model.resetReceiveFolder)
				}
			}
		}
		#endif
	}

	#if os(macOS)
	/// The name with the note about who sees it, then the save folder in its
	/// own group, as label–value rows.
	@ViewBuilder
	private var macBody: some View {
		Section {
			TextField(String(localized: L10n.Device.nameTitle),
					  text: Binding(get: { model.state.username }, set: { model.setUsername($0) }))
				.multilineTextAlignment(.trailing)
		} footer: {
			Text(String(localized: L10n.Settings.deviceNameFooter))
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.frame(maxWidth: .infinity, alignment: .leading)
		}
		if model.state.supportsCustomReceiveFolders {
			Section {
				LabeledContent(String(localized: L10n.Preferences.receiveFolderTitle)) {
					HStack(spacing: 6) {
						Image(systemSymbol: .folderFill).foregroundStyle(Color(red: 0.24, green: 0.62, blue: 0.9))
						Text(model.state.receiveFolder?.displayName ?? String(localized: L10n.Value.unavailable))
							.foregroundStyle(.primary)
							.lineLimit(1)
							.truncationMode(.middle)
						Button(String(localized: L10n.Button.chooseEllipsis), action: model.chooseReceiveFolder)
							.padding(.leading, 6)
					}
				}
				if !model.isUsingDefaultReceiveFolder {
					LabeledContent {
						Button(String(localized: L10n.Button.resetDefault), action: model.resetReceiveFolder)
					} label: {
						EmptyView()
					}
				}
			}
		}
	}
	#endif
}

struct AppearanceSettings: View {
	@ObservedObject var model: SettingsModel

	var body: some View {
		Section {
			Picker(String(localized: L10n.Appearance.title),
				   selection: Binding(get: { model.state.themeMode }, set: { model.setThemeMode($0) })) {
				ForEach(ThemeMode.allCases, id: \.self) { mode in
					Text(themeModeLabel(mode)).tag(mode)
				}
			}
			#if os(macOS)
			.pickerStyle(.segmented)
			#else
			.pickerStyle(.inline)
			.labelsHidden()
			#endif
		}
	}
}

struct NotificationSettings: View {
	@ObservedObject var model: SettingsModel

	var body: some View {
		#if os(macOS)
		// One row on the Mac: what it is and where it stands, then the one action.
		Section {
			LabeledContent {
				switch model.state.notificationPermission {
				case .notDetermined:
					Button(String(localized: L10n.Notifications.localTitle), action: model.requestNotifications)
				case .granted, .denied:
					Button(String(localized: L10n.Button.openSettings), action: model.openNotificationSettings)
				case .unsupported:
					EmptyView()
				}
			} label: {
				Text(String(localized: L10n.Notifications.title))
				Text(String(localized: macStatus))
			}
		}
		.onAppear { model.refreshNotificationPermission() }
		#else
		// The rows are the state and its one action; what it means sits in the footer.
		Section {
			switch model.state.notificationPermission {
			case .notDetermined:
				Button(String(localized: L10n.Notifications.localTitle), action: model.requestNotifications)
			case .granted, .denied:
				LabeledContent(String(localized: L10n.Notifications.title),
					value: String(localized: model.state.notificationPermission == .granted ? L10n.Windows.on : L10n.Windows.off))
				Button(String(localized: L10n.Button.openSettings), action: model.openNotificationSettings)
			case .unsupported:
				Text(String(localized: L10n.Notifications.unsupported)).foregroundStyle(.secondary)
			}
		} footer: {
			VStack(alignment: .leading, spacing: 12) {
				if let message = iosFooter {
					Text(String(localized: message))
				}
				// iOS suspends the app in the background, so serving and receiving
				// stop there; saying so keeps the platform limit from reading as a bug.
				Text(String(localized: L10n.Settings.iosBackgroundNoticeBody))
			}
		}
		.onAppear { model.refreshNotificationPermission() }
		#endif
	}

	#if os(iOS)
	private var iosFooter: String.LocalizationValue? {
		switch model.state.notificationPermission {
		case .notDetermined: return L10n.Notifications.description
		case .granted: return nil
		case .denied: return L10n.Notifications.permissionDenied
		case .unsupported: return nil
		}
	}
	#endif

	#if os(macOS)
	private var macStatus: String.LocalizationValue {
		switch model.state.notificationPermission {
		case .notDetermined: return L10n.Notifications.description
		case .granted: return L10n.Notifications.enabledMessage
		case .denied: return L10n.Notifications.permissionDenied
		case .unsupported: return L10n.Notifications.unsupported
		}
	}
	#endif
}

struct NetworkSettings: View {
	@ObservedObject var model: SettingsModel

	var body: some View {
		#if os(macOS)
		// One label–menu row, as Mac settings show a choice; the footer explains it.
		Section {
			Picker(
				String(localized: L10n.Relay.customUrlsLabel),
				selection: Binding(get: { model.state.relayMode }, set: { model.setRelayMode($0) })
			) {
				ForEach(RelayPreferenceMode.allCases, id: \.self) { mode in
					Text(relayModeLabel(mode)).tag(mode)
				}
			}
			.pickerStyle(.menu)
			.disabled(model.state.isApplyingRelayConfiguration)
		} footer: {
			Text(relayModeFooter(model.state.relayMode))
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)
				.frame(maxWidth: .infinity, alignment: .leading)
		}

		if let endpointId = model.state.endpointId, !endpointId.isEmpty {
			Section {
				MacCopyableId(label: String(localized: L10n.Device.idLabel), value: endpointId, boxed: false)
			}
		}
		#else
		Section {
			Picker(
				"",
				selection: Binding(get: { model.state.relayMode }, set: { model.setRelayMode($0) })
			) {
				ForEach(RelayPreferenceMode.allCases, id: \.self) { mode in
					Text(relayModeLabel(mode)).tag(mode)
				}
			}
			.pickerStyle(.inline)
			.labelsHidden()
			.disabled(model.state.isApplyingRelayConfiguration)
		} footer: {
			Text(relayModeFooter(model.state.relayMode))
		}

		if let endpointId = model.state.endpointId, !endpointId.isEmpty {
			Section {
				TechnicalDetails(endpointId: endpointId)
			}
		}
		#endif

		if model.state.relayMode.usesCustomRelayURLs {
			Section {
				if model.state.relayMode == .strictCustom {
					Label {
						Text(String(localized: L10n.Relay.strictWarning))
							.fixedSize(horizontal: false, vertical: true)
					} icon: {
						Image(systemSymbol: .exclamationmarkShieldFill)
					}
					.foregroundStyle(.orange)
				}

				ForEach(Array(model.state.relayURLs.indices), id: \.self) { index in
					VStack(alignment: .leading, spacing: 6) {
						HStack {
							TextField(
								"",
								text: Binding(
									get: {
										model.state.relayURLs.indices.contains(index)
											? model.state.relayURLs[index]
											: ""
									},
									set: { model.setRelayURL($0, at: index) }
								),
								// `Text(verbatim:)` avoids macOS markdown-linkifying the
								// URL-shaped placeholder into a purple link.
								prompt: Text(verbatim: "https://relay.example.com")
							)
							.labelsHidden()
							#if os(iOS)
							.keyboardType(.URL)
							.textInputAutocapitalization(.never)
							#endif
							.autocorrectionDisabled()
							.disabled(model.state.isApplyingRelayConfiguration)

							Button(role: .destructive) {
								model.removeRelayURL(at: index)
							} label: {
								Image(systemSymbol: .minusCircleFill)
							}
							.buttonStyle(.borderless)
							.accessibilityLabel(Text(String(localized: L10n.Relay.removeUrl)))
							.disabled(model.state.isApplyingRelayConfiguration)
						}

						if let error = model.state.relayValidationError, error.urlIndex == index {
							Text(relayValidationMessage(error))
								.font(.caption)
								.foregroundStyle(.red)
						}
					}
				}

				Button(action: model.addRelayURL) {
					Label(String(localized: L10n.Relay.addUrl), systemSymbol: .plusCircle)
				}
				.disabled(
					model.state.relayURLs.count >= RelayConfigurationValidator.maximumRelayCount
						|| model.state.isApplyingRelayConfiguration
				)
			} header: {
				Text(String(localized: L10n.Relay.customUrlsLabel))
			} footer: {
				Text(String(localized: L10n.Relay.customUrlsHelp))
			}
		}

		if let error = model.state.relayValidationError, error.urlIndex == nil {
			Section {
				Label {
					Text(relayValidationMessage(error))
				} icon: {
					Image(systemSymbol: .exclamationmarkTriangleFill)
				}
				.foregroundStyle(.red)
			}
		}

		#if os(macOS)
		macApply
		#else
		// Apply only once there is a change to apply, with one line under it:
		// why it cannot run yet in red, or otherwise what applying does.
		if model.state.relayConfigurationIsDirty || model.state.isApplyingRelayConfiguration
			|| model.state.relayApplyErrorKey != nil {
			Section {
				Button(action: model.applyRelayConfiguration) {
					HStack {
						Text(String(localized: model.state.isApplyingRelayConfiguration ? L10n.Relay.applying : L10n.Relay.apply))
						if model.state.isApplyingRelayConfiguration {
							Spacer()
							ProgressView()
						}
					}
				}
				.disabled(
					!model.state.relayConfigurationIsDirty
						|| model.state.isApplyingRelayConfiguration
						|| model.state.hasActiveNetworkWork
				)
			} footer: {
				if let problem = applyProblem {
					Label {
						Text(String(localized: problem))
					} icon: {
						Image(systemSymbol: .exclamationmarkTriangleFill)
					}
					.foregroundStyle(.red)
				} else {
					Text(String(localized: L10n.Relay.applyRestartDescription))
				}
			}
		}
		#endif
	}

	#if os(macOS)
	/// Apply with one line beside it: why it cannot run (transfers still
	/// active, or the last attempt failed) in red, or otherwise what applying
	/// does. One message at a time instead of a warning and a footer that
	/// repeat each other.
	private var macApply: some View {
		Section {
			HStack(alignment: .center, spacing: 12) {
				if let problem = applyProblem {
					Label {
						Text(String(localized: problem)).fixedSize(horizontal: false, vertical: true)
					} icon: {
						Image(systemSymbol: .exclamationmarkTriangleFill)
					}
					.foregroundStyle(.red)
				} else {
					Text(String(localized: L10n.Relay.applyRestartDescription))
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
				Spacer(minLength: 8)
				if model.state.isApplyingRelayConfiguration {
					ProgressView().controlSize(.small)
				}
				Button(String(localized: model.state.isApplyingRelayConfiguration ? L10n.Relay.applying : L10n.Relay.apply),
					   action: model.applyRelayConfiguration)
					.disabled(
						!model.state.relayConfigurationIsDirty
							|| model.state.isApplyingRelayConfiguration
							|| model.state.hasActiveNetworkWork
					)
			}
			.font(.subheadline)
		}
	}

	#endif

	private var applyProblem: String.LocalizationValue? {
		if model.state.hasActiveNetworkWork { return L10n.Relay.applyActiveTransfers }
		return model.state.relayApplyErrorKey
	}
}

private func relayValidationMessage(_ error: RelayConfigurationValidationError) -> String {
	switch error {
	case .missingURL:
		return String(localized: L10n.Relay.validationMissingUrl)
	case .tooManyURLs:
		return L10n.Relay.validationTooManyUrls(maximum: RelayConfigurationValidator.maximumRelayCount)
	case .httpsRequired(let index):
		return L10n.Relay.validationHttpsRequired(line: index + 1)
	case .invalidURL(let index):
		return L10n.Relay.validationInvalidUrl(line: index + 1)
	case .duplicateURL(let index):
		return L10n.Relay.validationDuplicateUrl(line: index + 1)
	}
}

struct StorageSettings: View {
	@ObservedObject var model: SettingsModel
	@State private var showDeleteConfirmation = false

	private var isBusy: Bool {
		model.state.isCalculatingStorage || model.state.isCleaningStorage || model.state.isDeletingTransfers
	}

	var body: some View {
		Group { sections }
			.task { model.loadStorageUsage() }
			.confirmationDialog(
				Text(String(localized: L10n.Storage.deleteTransfers)),
				isPresented: $showDeleteConfirmation,
				titleVisibility: .visible
			) {
				Button(String(localized: L10n.Storage.deleteTransfers), role: .destructive) {
					model.deleteAllTransfers()
				}
				Button(String(localized: L10n.Button.cancel), role: .cancel) {}
			} message: {
				Text(String(localized: L10n.Storage.deleteTransfersDescription))
			}
	}

	@ViewBuilder
	private var sections: some View {
		Section {
			usageContent
		} header: {
			HStack {
				Text(String(localized: L10n.Storage.usageHeader))
				Spacer()
				if model.state.isCalculatingStorage {
					ProgressView().controlSize(.small)
				} else {
					Button(action: model.loadStorageUsage) {
						Label(String(localized: L10n.Storage.refresh), systemSymbol: .arrowClockwise)
							.labelStyle(.iconOnly)
					}
					.buttonStyle(.borderless)
					.disabled(isBusy)
					.help(String(localized: L10n.Storage.refresh))
				}
			}
		} footer: {
			// On the Mac the action rows below say what each kind holds.
			#if os(iOS)
			Text(String(localized: L10n.Storage.footer))
			#endif
		}

		#if os(macOS)
		macActions
		#else
		// Reclaim reversible junk (temp + trash) — non-destructive to history.
		Section {
			Button(action: model.freeUpSpace) {
				actionLabel(
					title: L10n.Storage.freeUpSpace,
					busyTitle: L10n.Storage.cleaning,
					isBusy: model.state.isCleaningStorage,
					symbol: .sparkles,
					tint: .accentColor
				)
			}
			// `.plain` so pressing the row dims the label instead of flipping it to
			// the white selection-highlight that the default form button style uses.
			.buttonStyle(.plain)
			.disabled(isBusy)
		} footer: {
			Text(String(localized: L10n.Storage.freeUpSpaceCaption))
		}

		// Destructive: clears transfer history + cached share content.
		Section {
			Button {
				showDeleteConfirmation = true
			} label: {
				actionLabel(
					title: L10n.Storage.deleteTransfers,
					busyTitle: L10n.Storage.deleting,
					isBusy: model.state.isDeletingTransfers,
					symbol: .trash,
					tint: .red
				)
			}
			.buttonStyle(.plain)
			.disabled(isBusy)
		} footer: {
			Text(String(localized: L10n.Storage.deleteTransfersCaption))
		}
		#endif
	}

	#if os(macOS)
	/// Both clean-ups in one group, as Mac settings rows: what each removes on
	/// the left, its button on the right, so they fit without scrolling.
	private var macActions: some View {
		Section {
			LabeledContent {
				HStack(spacing: 8) {
					if model.state.isCleaningStorage { ProgressView().controlSize(.small) }
					Button(String(localized: model.state.isCleaningStorage ? L10n.Storage.cleaning : L10n.Storage.freeUpSpace),
						   action: model.freeUpSpace)
						.disabled(isBusy)
				}
			} label: {
				Text(String(localized: L10n.Storage.temporary))
				Text(String(localized: L10n.Storage.freeUpSpaceCaption))
			}
			LabeledContent {
				HStack(spacing: 8) {
					if model.state.isDeletingTransfers { ProgressView().controlSize(.small) }
					Button(String(localized: model.state.isDeletingTransfers ? L10n.Storage.deleting : L10n.Storage.deleteTransfers),
						   role: .destructive) {
						showDeleteConfirmation = true
					}
					.disabled(isBusy)
				}
			} label: {
				Text(String(localized: L10n.Storage.transferData))
				Text(String(localized: L10n.Storage.deleteTransfersCaption))
			}
		}
	}
	#endif

	@ViewBuilder
	private var usageContent: some View {
		if let storage = model.state.storage {
			LabeledContent(String(localized: L10n.Storage.receivedFiles), value: formatBytes(storage.receivedFiles))
			LabeledContent(String(localized: L10n.Storage.transferData), value: formatBytes(storage.transferCache))
			LabeledContent(String(localized: L10n.Storage.appData), value: formatBytes(storage.appData))
			LabeledContent(String(localized: L10n.Storage.temporary), value: formatBytes(storage.temporary))
			LabeledContent(String(localized: L10n.Storage.total)) {
				Text(formatBytes(storage.total)).fontWeight(.semibold)
			}
		} else if model.state.storageLoadFailed {
			// Genuine failure (core reported an error) — offer a retry.
			Button(action: model.loadStorageUsage) {
				Label(String(localized: L10n.Storage.unavailable), systemSymbol: .arrowClockwise)
					.foregroundStyle(.secondary)
			}
			.buttonStyle(.plain)
		} else {
			// Loading, or waiting for the core to finish starting.
			HStack {
				Text(String(localized: L10n.Storage.calculating)).foregroundStyle(.secondary)
				Spacer()
				ProgressView().controlSize(.small)
			}
		}
	}

	/// A tinted, full-width button label with a leading symbol and a trailing
	/// spinner while busy. `.contentShape` keeps the whole row tappable.
	private func actionLabel(
		title: String.LocalizationValue,
		busyTitle: String.LocalizationValue,
		isBusy: Bool,
		symbol: SFSymbol,
		tint: Color
	) -> some View {
		HStack {
			Label(String(localized: isBusy ? busyTitle : title), systemSymbol: symbol)
			Spacer()
			if isBusy {
				ProgressView().controlSize(.small)
			}
		}
		.foregroundStyle(tint)
		.contentShape(Rectangle())
	}
}

struct AboutSettings: View {
	@ObservedObject var model: SettingsModel

	private static let privacyPolicyURL = AppConfig.privacyPolicyURL

	var body: some View {
		Section {
			// The app's own name heads the page, as in Apple's About panels.
			VStack(alignment: .leading, spacing: 4) {
				Text(verbatim: "VniDrop").font(.title2.weight(.bold))
				Text(String(localized: L10n.About.tagline))
			}
			Text(String(localized: L10n.About.description)).foregroundStyle(.secondary)
		}

		Section(String(localized: L10n.About.isTitle)) {
			AboutPoint(L10n.About.isDirect, .paperplane)
			AboutPoint(L10n.About.isNoAccount, .personSlash)
			AboutPoint(L10n.About.isInControl, .checkmarkShield)
			AboutPoint(L10n.About.isEncrypted, .lock)
			AboutPoint(L10n.About.isOpen, .chevronLeftForwardslashChevronRight)
		}

		Section(String(localized: L10n.About.isntTitle)) {
			AboutPoint(L10n.About.isntCloud, .icloudSlash)
			AboutPoint(L10n.About.isntSync, .arrowTriangle2Circlepath)
			AboutPoint(L10n.About.isntPublic, .megaphone)
		}

		Section(String(localized: L10n.About.privacyTitle)) {
			AboutPoint(L10n.About.privacyCapability, .qrcode)
			AboutPoint(L10n.About.privacyDeny, .handRaised)
			AboutPoint(L10n.About.privacyRelay, .antennaRadiowavesLeftAndRight)
			AboutPoint(L10n.About.privacyLocal, .internaldrive)
		}

		Section {
			LabeledContent(String(localized: L10n.Version.title), value: model.state.appVersion)
			if let device = model.state.deviceInfo {
				LabeledContent(String(localized: L10n.Device.modelTitle), value: device.deviceModel ?? "—")
				LabeledContent(String(localized: L10n.Os.versionTitle), value: device.operatingSystem)
			}
			LabeledContent(String(localized: L10n.About.licenseLabel), value: "Apache 2.0")
			Link(destination: Self.privacyPolicyURL) {
				Label(String(localized: L10n.About.privacyPolicyLabel), systemSymbol: .docText)
			}
		}
	}
}

#if os(iOS)
/// Bug report presented as a sheet from the iOS settings list. Can be dismissed by swipe only
/// when empty; otherwise the Cancel button is required.
struct BugReportSheet: View {
	@ObservedObject var model: SettingsModel
	@Environment(\.dismiss) private var dismiss

	private var isEmpty: Bool {
		model.state.bugWhatHappened.isEmpty && model.state.bugExpected.isEmpty
			&& model.state.bugSteps.isEmpty && model.state.bugContact.isEmpty
	}

	var body: some View {
		NavigationStack {
			Form {
				BugReportSettings(model: model, onSubmitted: { dismiss() })
			}
			.formStyle(.grouped)
			.navigationTitle(Text(String(localized: L10n.About.bugReport)))
			#if os(iOS)
			.navigationBarTitleDisplayMode(.inline)
			#endif
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button(role: .cancel) {
						model.cancelBugReport()
						dismiss()
					} label: {
						Label(String(localized: L10n.Button.cancel), systemSymbol: .xmark)
					}
				}
				ToolbarItem(placement: .confirmationAction) {
					Button {
						model.submitBugReport(onSuccess: { dismiss() })
					} label: {
						if model.state.isSubmittingBugReport {
							ProgressView()
						} else {
							Label(String(localized: L10n.Bug.reportSubmit), systemSymbol: .checkmark)
						}
					}
					.glassProminentButtonStyle()
					.disabled(model.state.isSubmittingBugReport || !model.state.hasRequiredBugAnswers)
				}
			}
		}
		.interactiveDismissDisabled(!isEmpty)
		.onAppear(perform: model.prepareBugReport)
		.onDisappear { model.cancelBugReport() }
	}
}
#endif

/// A bullet-style informational row with an SF Symbol and wrapping localized text.
private struct AboutPoint: View {
	let key: String.LocalizationValue
	let symbol: SFSymbol

	init(_ key: String.LocalizationValue, _ symbol: SFSymbol) {
		self.key = key
		self.symbol = symbol
	}

	var body: some View {
		Label {
			Text(String(localized: key))
				.font(.subheadline)
				.fixedSize(horizontal: false, vertical: true)
		} icon: {
			Image(systemSymbol: symbol).foregroundStyle(.tint)
		}
	}
}

struct BugReportSettings: View {
	@ObservedObject var model: SettingsModel
	var onSubmitted: () -> Void = {}

	var body: some View {
		#if os(macOS)
		macBody
		#else
		Group {
			Section {
				TextField("", text: Binding(get: { model.state.bugWhatHappened }, set: { model.setBugWhatHappened($0) }),
						  prompt: Text(String(localized: L10n.Bug.reportWhatHint)), axis: .vertical)
					.lineLimit(3, reservesSpace: true)
					.labelsHidden()
			} header: {
				Text(String(localized: L10n.Bug.reportWhatLabel))
			} footer: {
				Text(String(localized: L10n.Bug.reportDescription))
			}
			Section(String(localized: L10n.Bug.reportExpectedLabel)) {
				TextField("", text: Binding(get: { model.state.bugExpected }, set: { model.setBugExpected($0) }),
						  prompt: Text(String(localized: L10n.Bug.reportExpectedHint)), axis: .vertical)
					.lineLimit(3, reservesSpace: true)
					.labelsHidden()
			}
			Section(String(localized: L10n.Bug.reportStepsLabel)) {
				TextField("", text: Binding(get: { model.state.bugSteps }, set: { model.setBugSteps($0) }),
						  prompt: Text(String(localized: L10n.Bug.reportStepsHint)), axis: .vertical)
					.lineLimit(3, reservesSpace: true)
					.labelsHidden()
			}
			Section(String(localized: L10n.Bug.reportContactLabel)) {
				TextField("", text: Binding(get: { model.state.bugContact }, set: { model.setBugContact($0) }),
						  prompt: Text(String(localized: L10n.Bug.reportContactHint)))
					.labelsHidden()
			}
			Section {
				Toggle(isOn: Binding(get: { model.state.bugIncludeLogs }, set: { model.setBugIncludeLogs($0) })) {
					Text(String(localized: L10n.Bug.reportIncludeLogs))
				}
				if model.state.bugIncludeLogs {
					LabeledContent(String(localized: L10n.Bug.reportLogsSize)) {
						Text(verbatim: ByteCountFormatter.string(fromByteCount: Int64(model.state.bugLogPreviewBytes), countStyle: .file))
					}
				}
				if let error = model.state.bugReportError {
					Text(error.resolved()).foregroundStyle(.red)
				}
			}
		}
		.disabled(model.state.isSubmittingBugReport)
		#endif
	}

	#if os(macOS)
	/// One group of questions, each beside its own box, then what is attached
	/// and Send, all in the window's height without scrolling.
	@ViewBuilder private var macBody: some View {
		let busy = model.state.isSubmittingBugReport
		Section {
			MacReportField(
				label: L10n.Bug.reportWhatLabel, lines: 3,
				text: Binding(get: { model.state.bugWhatHappened }, set: { model.setBugWhatHappened($0) }))
			MacReportField(
				label: L10n.Bug.reportExpectedLabel, lines: 2,
				text: Binding(get: { model.state.bugExpected }, set: { model.setBugExpected($0) }))
			MacReportField(
				label: L10n.Bug.reportStepsLabel, lines: 2,
				text: Binding(get: { model.state.bugSteps }, set: { model.setBugSteps($0) }))
			MacReportField(
				label: L10n.Bug.reportContactLabel, prompt: L10n.Bug.reportContactHint,
				text: Binding(get: { model.state.bugContact }, set: { model.setBugContact($0) }))
		}
		.disabled(busy)

		Section {
			Toggle(isOn: Binding(get: { model.state.bugIncludeLogs }, set: { model.setBugIncludeLogs($0) })) {
				Text(String(localized: L10n.Bug.reportIncludeLogs))
				Text(macLogsCaption)
			}
			.disabled(busy)

			HStack(spacing: 12) {
				if let error = model.state.bugReportError {
					Label {
						Text(error.resolved()).fixedSize(horizontal: false, vertical: true)
					} icon: {
						Image(systemSymbol: .exclamationmarkTriangleFill)
					}
					.font(.subheadline)
					.foregroundStyle(.red)
				}
				Spacer(minLength: 8)
				if busy {
					ProgressView().controlSize(.small)
				}
				Button(String(localized: busy ? L10n.Bug.reportSubmitting : L10n.Bug.reportSubmit)) {
					model.submitBugReport(onSuccess: onSubmitted)
				}
				.prominentButtonStyle()
				.keyboardShortcut(.return, modifiers: .command)
				.disabled(busy || !model.state.hasRequiredBugAnswers)
			}
		}
	}

	/// What gets sent besides the answers, said once, next to the only choice
	/// about it; with the switch on, how much the logs add.
	private var macLogsCaption: String {
		let why = String(localized: L10n.Macos.bugLogsCaption)
		guard model.state.bugIncludeLogs, model.state.bugLogPreviewBytes > 0 else { return why }
		let size = ByteCountFormatter.string(fromByteCount: Int64(model.state.bugLogPreviewBytes), countStyle: .file)
		return why + " " + String(localized: L10n.Bug.reportLogsSize) + ": " + size
	}
	#endif
}

#if os(macOS)
/// A question beside its answer box, the labels in one column so every box
/// starts at the same edge. A grouped form's own text field right-aligns what
/// is typed, which suits a value, not a paragraph.
private struct MacReportField: View {
	let label: String.LocalizationValue
	var prompt: String.LocalizationValue?
	var lines = 1
	@Binding var text: String

	var body: some View {
		HStack(alignment: .firstTextBaseline, spacing: 12) {
			Text(String(localized: label))
				.fixedSize(horizontal: false, vertical: true)
				.frame(width: 140, alignment: .leading)
			box
		}
	}

	private var box: some View {
		TextField("", text: $text, prompt: prompt.map { Text(String(localized: $0)) }, axis: .vertical)
			.labelsHidden()
			.textFieldStyle(.plain)
			.lineLimit(lines, reservesSpace: true)
			.padding(.horizontal, 8)
			.padding(.vertical, 5)
			.background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
			.overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.separator))
			.accessibilityLabel(String(localized: label))
	}
}
#endif
