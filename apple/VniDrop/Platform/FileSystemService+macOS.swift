#if os(macOS)
import Foundation
import AppKit
import VnidropCore

/// macOS file system service. Mirrors the desktop JVM behavior: default Downloads
/// receive folder, custom folders enabled via security-scoped bookmarks, reveal in
/// Finder. The Rust core streams bytes; Swift passes filesystem paths.
struct MacFileSystemService: FileSystemService {
	var supportsCustomReceiveFolders: Bool { true }

	func defaultReceiveFolder() -> ReceiveFolder {
		let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
			?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
		return ReceiveFolder(kind: .fileSystemPath, value: url.path, displayName: url.lastPathComponent)
	}

	func validateReceiveFolder(_ folder: ReceiveFolder) async -> FolderAccessStatus {
		let result: Result<FolderAccessStatus, Error> = await withReceiveFolderAccess(folder) { resolved in
			.success(FileManager.default.isWritableFile(atPath: resolved.value) ? .writable : .unavailable)
		}
		switch result {
		case .success(let status): return status
		case .failure: return .permissionRequired
		}
	}

	func withReceiveFolderAccess<Output>(
		_ folder: ReceiveFolder,
		operation: (ReceiveFolder) async -> Result<Output, Error>
	) async -> Result<Output, Error> {
		guard let bookmark = folder.securityScopeBookmark else { return await operation(folder) }
		var stale = false
		guard let url = try? URL(
			resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
			relativeTo: nil, bookmarkDataIsStale: &stale
		), url.startAccessingSecurityScopedResource() else {
			return .failure(InvitationError.filesystemUnavailable)
		}
		defer { url.stopAccessingSecurityScopedResource() }
		let resolved = ReceiveFolder(kind: .fileSystemPath, value: url.path, displayName: url.lastPathComponent)
		return await operation(resolved)
	}

	func canRevealReceiveFolder(_ folder: ReceiveFolder) -> Bool { true }

	func revealReceiveFolder(_ folder: ReceiveFolder) async -> Result<Void, Error> {
		await withReceiveFolderAccess(folder) { resolved in
			let url = URL(fileURLWithPath: resolved.value, isDirectory: true)
			NSWorkspace.shared.activateFileViewerSelecting([url])
			return .success(())
		}
	}

	func revealReceivedItems(_ paths: [String], in folder: ReceiveFolder) async -> Result<Void, Error> {
		await withReceiveFolderAccess(folder) { resolved in
			// Files moved or deleted since the receive drop out; with none left
			// the folder opens instead, as before.
			let urls = paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
			if urls.isEmpty {
				NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: resolved.value, isDirectory: true)])
			} else {
				NSWorkspace.shared.activateFileViewerSelecting(urls)
			}
			return .success(())
		}
	}

	func openReceivedItem(_ path: String, in folder: ReceiveFolder) async -> Result<Void, Error> {
		await withReceiveFolderAccess(folder) { _ in
			guard FileManager.default.fileExists(atPath: path),
				NSWorkspace.shared.open(URL(fileURLWithPath: path))
			else { return .failure(InvitationError.filesystemUnavailable) }
			return .success(())
		}
	}

	func discardPickedFiles(_ files: [PickedShareFile]) async {
		let paths = Set(files.filter { $0.isTemporaryCopy }.map { $0.value })
		for path in paths {
			try? FileManager.default.removeItem(atPath: path)
		}
	}

	func sharePickedFiles(
		repository: CoreGateway,
		files: [PickedShareFile],
		transferName: String,
		senderName: String,
		destination: ShareDestination
	) async -> Result<Share, Error> {
		guard !files.isEmpty else {
			return .failure(InvitationError.shareEmpty)
		}
		guard case .invitation(let accessPolicy) = destination else {
			return .failure(InvitationError.unsupportedOperation)
		}
		return await withScopedSources(files) { sources in
			await repository.shareSources(
				sources, transferName: transferName, senderName: senderName, accessPolicy: accessPolicy
			)
		}
	}

	func sendPickedFilesToSavedDevice(
		preparation: any TargetedTransferPreparationGateway,
		files: [PickedShareFile],
		transferName: String
	) async -> Result<TargetedTransferModel, Error> {
		guard !files.isEmpty else {
			return .failure(InvitationError.shareEmpty)
		}
		return await withScopedSources(files) { sources in
			await preparation.send(
				sources: sources,
				transferName: transferName.isEmpty ? nil : transferName
			)
		}
	}

	/// Re-acquires security-scoped access to every picked source (from the bookmark
	/// captured at pick time) and holds it across `body`. The core imports the bytes
	/// during that call, so access only needs to survive it; without this the import
	/// fails with EPERM under the App Store sandbox.
	func withScopedSources<T>(
		_ files: [PickedShareFile],
		_ body: ([ShareSource]) async -> Result<T, Error>
	) async -> Result<T, Error> {
		var scopedURLs: [URL] = []
		defer { scopedURLs.forEach { $0.stopAccessingSecurityScopedResource() } }
		var sources: [ShareSource] = []
		for file in files {
			var path = file.value
			if let bookmark = file.securityScopeBookmark {
				var stale = false
				guard let url = try? URL(
					resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
					relativeTo: nil, bookmarkDataIsStale: &stale
				), url.startAccessingSecurityScopedResource() else {
					return .failure(InvitationError.filesystemUnavailable)
				}
				scopedURLs.append(url)
				// Foundation may resolve a stale bookmark to a replacement at its former path.
				let captured = NSURL.resourceValues(forKeys: [.fileResourceIdentifierKey], fromBookmarkData: bookmark)?[.fileResourceIdentifierKey] as? NSObject
				if let captured {
					let current = try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
					guard captured.isEqual(current) else { return .failure(InvitationError.filesystemUnavailable) }
				} else if stale {
					return .failure(InvitationError.filesystemUnavailable)
				}
				path = url.path
			}
			sources.append(ShareSource(kind: .path, value: path, displayName: file.displayName, isDirectory: file.isDirectory))
		}
		return await body(sources)
	}
}
#endif
