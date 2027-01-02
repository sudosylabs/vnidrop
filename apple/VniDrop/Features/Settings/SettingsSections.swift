import SwiftUI
import SFSafeSymbols

/// Network settings, placed inside a parent `Form`, so it returns `Section`s directly.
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
		if model.state.showsRelayApply {
			macApply
		}
		#else
		// One line under Apply: why it cannot run yet in red, or otherwise what
		// applying does.
		if model.state.showsRelayApply {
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
