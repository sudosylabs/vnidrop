import SwiftUI
import UniformTypeIdentifiers

/// The receive-folder picker for the macOS Settings window. iOS asks for the
/// folder through `RootFilePicker`.
struct PlatformPickers: ViewModifier {
	@ObservedObject var settingsModel: SettingsModel

	func body(content: Content) -> some View {
		content
			.fileImporter(
				isPresented: Binding(get: { settingsModel.pendingReceiveFolderPick }, set: { settingsModel.pendingReceiveFolderPick = $0 }),
				allowedContentTypes: [.folder],
				allowsMultipleSelection: false
			) { result in
				switch result {
				case .success(let urls):
					guard let url = urls.first else { return }
					do {
						settingsModel.onReceiveFolderPicked(try PickerSupport.receiveFolder(from: url))
					} catch {
						settingsModel.onReceiveFolderPickFailed(error.technicalDetail)
					}
				case .failure(let error):
					if !error.isUserCancellation { settingsModel.onReceiveFolderPickFailed(error.technicalDetail) }
				}
			}
	}
}

/// What the iOS window root's one `.fileImporter` is asked for. iOS 26 lets an
/// ancestor's `.fileImporter` shadow a descendant's, so a new transfer's pick and
/// the Settings receive folder can't each have their own.
enum RootFileRequest: Equatable {
	case shareSource(ShareSourceKind)
	case receiveFolder

	/// A new transfer's pick wins: it is the one the person just asked for.
	init?(newTransfer: ShareSourceKind?, receiveFolder: Bool) {
		if let newTransfer {
			self = .shareSource(newTransfer)
		} else if receiveFolder {
			self = .receiveFolder
		} else {
			return nil
		}
	}

	var allowedContentTypes: [UTType] { self == .shareSource(.files) ? [.item] : [.folder] }
	var allowsMultipleSelection: Bool { self == .shareSource(.files) }
}

#if os(iOS)
/// The window root's only `.fileImporter` on iOS: a new transfer's files or
/// folder, or the receive folder Settings asked for.
private struct RootFilePicker: ViewModifier {
	@ObservedObject var sendModel: SendModel
	@ObservedObject var settingsModel: SettingsModel
	@State private var selectionTask: Task<Void, Never>?

	private var request: RootFileRequest? {
		// The receive folder is asked for from the sheet that wants it (the
		// receive review or Settings): a picker can't present from under a sheet.
		RootFileRequest(newTransfer: sendModel.pendingNewTransferPick, receiveFolder: false)
	}

	func body(content: Content) -> some View {
		let request = request
		content
			.fileImporter(
				isPresented: Binding(get: { request != nil }, set: { if !$0 { clear() } }),
				allowedContentTypes: request?.allowedContentTypes ?? [.item],
				allowsMultipleSelection: request?.allowsMultipleSelection ?? false
			) { result in
				clear()
				switch request {
				case .shareSource(let kind): handleShareSource(result, isDirectory: kind == .folder)
				case .receiveFolder: handleReceiveFolder(result)
				case nil: break
				}
			}
			.onDisappear { selectionTask?.cancel() }
	}

	private func clear() {
		sendModel.pendingNewTransferPick = nil
	}

	private func handleShareSource(_ result: Result<[URL], Error>, isDirectory: Bool) {
		switch result {
		case .success(let urls):
			selectionTask?.cancel()
			selectionTask = PickerSupport.loadShareSelection(urls, isDirectory: isDirectory) { files in
				if files.isEmpty {
					sendModel.onFilePickFailed("The selected document could not be opened")
					return false
				}
				guard sendModel.canAcceptNewTransferFiles else { return false }
				sendModel.onFilesPicked(files)
				return true
			}
		case .failure(let error):
			if !error.isUserCancellation { sendModel.onFilePickFailed(error.technicalDetail) }
		}
	}

	private func handleReceiveFolder(_ result: Result<[URL], Error>) {
		switch result {
		case .success(let urls):
			guard let url = urls.first else { return }
			do {
				settingsModel.onReceiveFolderPicked(try PickerSupport.receiveFolder(from: url))
			} catch {
				settingsModel.onReceiveFolderPickFailed(error.technicalDetail)
			}
		case .failure(let error):
			if !error.isUserCancellation { settingsModel.onReceiveFolderPickFailed(error.technicalDetail) }
		}
	}
}
#endif

/// One `.fileImporter` for share sources, switched between files and a folder.
/// Stacking two `.fileImporter` modifiers on one view silently breaks on
/// iOS/macOS < 27: the second shadows the first.
struct ShareSourcePicker: ViewModifier {
	var addingFiles = false
	let request: Binding<ShareSourceKind?>
	/// Takes the staged files; false means they arrived too late and are discarded.
	let accept: ([PickedShareFile]) -> Bool
	let onFailure: (String) -> Void
	@State private var selectionTask: Task<Void, Never>?

	func body(content: Content) -> some View {
		#if os(macOS)
		content.onChange(of: request.wrappedValue, initial: true) { _, kind in
			guard let kind else { return }
			let panel = NSOpenPanel()
			panel.canChooseFiles = kind == .files
			panel.canChooseDirectories = !addingFiles
			panel.allowsMultipleSelection = kind == .files
			if !addingFiles { panel.message = String(localized: L10n.Send.chooseFileBody) }
			panel.begin { response in
				request.wrappedValue = nil
				if response == .OK { handle(.success(panel.urls), isDirectory: kind == .folder) }
			}
		}
		.onDisappear { selectionTask?.cancel() }
		#else
		let isDirectory = request.wrappedValue == .folder
		content
			.fileImporter(
				isPresented: Binding(
					get: { request.wrappedValue != nil },
					set: { if !$0 { request.wrappedValue = nil } }
				),
				allowedContentTypes: isDirectory ? [.folder] : [.item],
				allowsMultipleSelection: !isDirectory
			) { result in
				request.wrappedValue = nil
				handle(result, isDirectory: isDirectory)
			}
			.onDisappear { selectionTask?.cancel() }
		#endif
	}

	private func handle(_ result: Result<[URL], Error>, isDirectory: Bool) {
		switch result {
		case .success(let urls):
			selectionTask?.cancel()
			#if os(macOS)
			guard let kind = PickerSupport.selectionKind(urls) else {
				PickerSupport.showInvalidSelection()
				return
			}
			let isDirectory = kind == .folder
			#endif
			selectionTask = PickerSupport.loadShareSelection(urls, isDirectory: isDirectory) { files in
				if files.isEmpty {
					onFailure("")
					return false
				}
				return accept(files)
			}
		case .failure(let error):
			if !error.isUserCancellation { onFailure(error.technicalDetail) }
		}
	}
}

/// "Change files" inside the review sheet. Must be attached to the composer view
/// so the picker presents from the composer's sheet, not the presenting window.
private struct SendPickers: ViewModifier {
	@ObservedObject var model: SendModel

	func body(content: Content) -> some View {
		content.modifier(ShareSourcePicker(
			addingFiles: true,
			request: Binding(
				get: { model.pendingFolderPick ? .folder : (model.pendingFilePick ? .files : nil) },
				set: { kind in
					model.pendingFilePick = kind == .files
					model.pendingFolderPick = kind == .folder
				}
			),
			accept: { files in
				guard model.state.isComposerOpen, !model.state.isSharing else { return false }
				model.addPickedFiles(files)
				return true
			},
			onFailure: model.onFilePickFailed
		))
	}
}

/// The first pick of a new transfer on macOS, attached to the window root (no
/// sheet is up yet). Picked files open the review sheet.
private struct NewTransferPicker: ViewModifier {
	@ObservedObject var model: SendModel

	func body(content: Content) -> some View {
		content.modifier(ShareSourcePicker(
			request: $model.pendingNewTransferPick,
			accept: { files in
				guard model.canAcceptNewTransferFiles else { return false }
				model.onFilesPicked(files)
				return true
			},
			onFailure: model.onFilePickFailed
		))
	}
}

/// File picker for "send to this device", reusing the share picker's selection
/// handling so security-scoped bookmarks are captured the same way.

enum PickerSupport {
	#if os(macOS)
	static func selectionKind(_ urls: [URL]) -> ShareSourceKind? {
		guard !urls.isEmpty else { return nil }
		let hasFolder = urls.contains { url in
			let release = acquireShareAccess(url)
			defer { release?() }
			return (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? url.hasDirectoryPath
		}
		if !hasFolder { return .files }
		return urls.count == 1 ? .folder : nil
	}

	@MainActor
	static func showInvalidSelection() {
		let alert = NSAlert()
		alert.messageText = String(localized: L10n.Send.invalidSelection)
		alert.runModal()
	}
	#endif

	static func acquireShareAccess(_ url: URL) -> (@Sendable () -> Void)? {
		guard url.startAccessingSecurityScopedResource() else { return nil }
		return { url.stopAccessingSecurityScopedResource() }
	}

	@MainActor
	static func loadShareSelection(
		_ urls: [URL], isDirectory: Bool, onResult: @escaping ([PickedShareFile]) -> Bool
	) -> Task<Void, Never> {
		let worker = stageShareSelection(urls, isDirectory: isDirectory)
		return Task {
			let files = await withTaskCancellationHandler {
				await worker.value
			} onCancel: {
				worker.cancel()
			}
			if Task.isCancelled || !onResult(files) {
				#if os(iOS)
				await IosFileSystemService().discardPickedFiles(files)
				#endif
			}
		}
	}

	@MainActor
	static func stageShareSelection(
		_ urls: [URL],
		isDirectory: Bool,
		acquireAccess: (URL) -> (@Sendable () -> Void)? = acquireShareAccess,
		copyFile: @escaping @Sendable (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) }
	) -> Task<[PickedShareFile], Never> {
		#if os(iOS)
		// Acquire access in the picker callback before sending URLs to the worker.
		let selections = urls.map { url in
			(url, acquireAccess(url).map { SecurityScopedFolderAccess(release: $0) })
		}
		return Task.detached(priority: .userInitiated) {
			var files: [PickedShareFile] = []
			for (url, access) in selections {
				guard !Task.isCancelled, let file = stageIosFile(from: url, isDirectory: isDirectory, access: access, copyFile: copyFile) else {
					await IosFileSystemService().discardPickedFiles(files)
					return []
				}
				files.append(file)
			}
			return files
		}
		#else
		let files = urls.compactMap { pickedFile(from: $0, isDirectory: isDirectory, acquireAccess: acquireAccess) }
		return Task { files.count == urls.count ? files : [] }
		#endif
	}

	static func receiveFolder(from url: URL) throws -> ReceiveFolder {
		#if os(iOS)
		// External receive folders on iOS use security-scoped URLs; the core holds
		// access while streaming. Store the URL string.
		return ReceiveFolder(kind: .iosSecurityScopedUrl, value: url.absoluteString, displayName: url.lastPathComponent)
		#elseif DIRECT_DISTRIBUTION
		return ReceiveFolder(kind: .fileSystemPath, value: url.path, displayName: url.lastPathComponent)
		#else
		let accessing = url.startAccessingSecurityScopedResource()
		defer { if accessing { url.stopAccessingSecurityScopedResource() } }
		let bookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
		return ReceiveFolder(
			kind: .fileSystemPath, value: url.path, displayName: url.lastPathComponent,
			securityScopeBookmark: bookmark
		)
		#endif
	}

	#if os(macOS)
	private static func pickedFile(
		from url: URL,
		isDirectory: Bool,
		acquireAccess: (URL) -> (@Sendable () -> Void)? = acquireShareAccess
	) -> PickedShareFile? {
		let releaseAccess = acquireAccess(url)
		defer { releaseAccess?() }
		let size = isDirectory ? nil : (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map { UInt64($0) }
		// The App Store sandbox needs the bookmark when Rust opens the selected path.
		guard let bookmark = try? url.bookmarkData(
			options: .withSecurityScope, includingResourceValuesForKeys: [.fileResourceIdentifierKey], relativeTo: nil
		) else { return nil }
		return PickedShareFile(
			value: url.path, displayName: url.lastPathComponent, sizeBytes: size,
			isTemporaryCopy: false, isDirectory: isDirectory, securityScopeBookmark: bookmark
		)
	}
	#else
	private static func stageIosFile(
		from url: URL, isDirectory: Bool, access: SecurityScopedFolderAccess?,
		copyFile: (URL, URL) throws -> Void
	) -> PickedShareFile? {
		defer { withExtendedLifetime(access) {} }
		if isDirectory || (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
			return PickedShareFile(
				value: url.path,
				displayName: url.lastPathComponent,
				isDirectory: true,
				folderAccess: access
			)
		}
		// A staged file remains available after the picker scope closes.
		guard let appTemp = try? AppTemporaryDirectory.prepare() else { return nil }
		let tempDir = appTemp
			.appendingPathComponent("share-\(UUID().uuidString)", isDirectory: true)
		try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
		let dest = tempDir.appendingPathComponent(url.lastPathComponent)
		do {
			try copyFile(url, dest)
		} catch {
			try? FileManager.default.removeItem(at: tempDir)
			return nil
		}
		let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map { UInt64($0) }
		return PickedShareFile(
			value: dest.path, displayName: url.lastPathComponent, sizeBytes: size,
			isTemporaryCopy: true, isDirectory: false
		)
	}
	#endif
}

extension View {
	func platformPickers(settingsModel: SettingsModel) -> some View {
		modifier(PlatformPickers(settingsModel: settingsModel))
	}

	func sendPickers(model: SendModel) -> some View {
		modifier(SendPickers(model: model))
	}

	func newTransferPicker(model: SendModel) -> some View {
		modifier(NewTransferPicker(model: model))
	}

	#if os(iOS)
	func rootFilePicker(sendModel: SendModel, settingsModel: SettingsModel) -> some View {
		modifier(RootFilePicker(sendModel: sendModel, settingsModel: settingsModel))
	}
	#endif

}
