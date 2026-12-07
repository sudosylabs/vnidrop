import Foundation
import VnidropCore

#if os(iOS)
final class SecurityScopedFolderAccess: Sendable, Equatable {
	private let release: @Sendable () -> Void

	init(release: @escaping @Sendable () -> Void) {
		self.release = release
	}

	static func == (lhs: SecurityScopedFolderAccess, rhs: SecurityScopedFolderAccess) -> Bool {
		lhs === rhs
	}

	deinit {
		release()
	}
}
#endif

/// A file/folder selected for sharing, ported from `PickedShareFile` in
/// `core/FilePicker.kt`.
struct PickedShareFile: Equatable, Identifiable, Sendable {
	let value: String
	let displayName: String
	var sizeBytes: UInt64? = nil
	var thumbnailData: Data? = nil
	/// App-owned picker copy that may be deleted after import or abandonment.
	var isTemporaryCopy: Bool = false
	/// When true, `value` is a directory (path or security-scoped folder URL).
	var isDirectory: Bool = false
	/// macOS sandbox: a security-scoped bookmark captured at pick time so access to
	/// `value` can be re-acquired when the core imports the file (the picker's own
	/// scope ends immediately).
	var securityScopeBookmark: Data? = nil
	#if os(iOS)
	var folderAccess: SecurityScopedFolderAccess? = nil
	#endif

	var id: String { value }
}

/// Receive-destination and share-source platform bridge, ported from
/// `core/FileSystemService.kt` and its iOS/desktop actuals.
@MainActor
protocol FileSystemService {
	var supportsCustomReceiveFolders: Bool { get }
	/// Whether the user can see and restore what the system moved to `.Trash`
	/// inside app-owned directories. False on iOS/iPadOS, where the Files app
	/// hides the container's `.Trash` with no way back — the bytes are lost
	/// already, so the app reclaims them on its own.
	var userCanReachTrash: Bool { get }

	func defaultReceiveFolder() -> ReceiveFolder
	func effectiveReceiveFolder(_ configured: ReceiveFolder) -> ReceiveFolder
	func validateReceiveFolder(_ folder: ReceiveFolder) async -> FolderAccessStatus
	func withReceiveFolderAccess<Output>(
		_ folder: ReceiveFolder,
		operation: (ReceiveFolder) async -> Result<Output, Error>
	) async -> Result<Output, Error>
	func canRevealReceiveFolder(_ folder: ReceiveFolder) -> Bool
	/// Shows a transfer's received items selected in their folder, where the
	/// platform can; otherwise opens the folder itself.
	func revealReceivedItems(_ paths: [String], in folder: ReceiveFolder) async -> Result<Void, Error>
	/// Opens one received file in its default app.
	func openReceivedItem(_ path: String, in folder: ReceiveFolder) async -> Result<Void, Error>
	func revealReceiveFolder(_ folder: ReceiveFolder) async -> Result<Void, Error>
	/// Releases only app-owned picker copies; never deletes original user sources.
	func discardPickedFiles(_ files: [PickedShareFile]) async
	/// Imports a picked selection, either as an invitation or straight to a
	/// remembered device. One entry point so the platform's security-scoped
	/// access handling covers both.
	func sharePickedFiles(
		repository: CoreGateway,
		files: [PickedShareFile],
		transferName: String,
		senderName: String,
		destination: ShareDestination
	) async -> Result<Share, Error>
	/// Sends a picked selection straight to one saved device. Separate from
	/// `sharePickedFiles` because a targeted transfer is its own domain with its
	/// own result type — it is not an access mode on an invitation share.
	func sendPickedFilesToSavedDevice(
		preparation: any TargetedTransferPreparationGateway,
		files: [PickedShareFile],
		transferName: String
	) async -> Result<TargetedTransferModel, Error>
}

extension FileSystemService {
	var supportsCustomReceiveFolders: Bool { true }
	var userCanReachTrash: Bool { true }

	func effectiveReceiveFolder(_ configured: ReceiveFolder) -> ReceiveFolder {
		supportsCustomReceiveFolders ? configured : defaultReceiveFolder()
	}

	func withReceiveFolderAccess<Output>(
		_ folder: ReceiveFolder,
		operation: (ReceiveFolder) async -> Result<Output, Error>
	) async -> Result<Output, Error> {
		await operation(folder)
	}

	func canRevealReceiveFolder(_ folder: ReceiveFolder) -> Bool { false }

	func revealReceiveFolder(_ folder: ReceiveFolder) async -> Result<Void, Error> {
		.failure(InvitationError.unsupportedOperation)
	}

	func discardPickedFiles(_ files: [PickedShareFile]) async {}

	func revealReceivedItems(_ paths: [String], in folder: ReceiveFolder) async -> Result<Void, Error> {
		await revealReceiveFolder(folder)
	}

	func openReceivedItem(_ path: String, in folder: ReceiveFolder) async -> Result<Void, Error> {
		.failure(InvitationError.unsupportedOperation)
	}
}

/// The items to select for a transfer's received files: each file saved at
/// the folder's top level, and a shared folder once rather than every file in
/// it, so Finder opens one window instead of one per subfolder.
func receivedRevealTargets(locators: [String], folder: String) -> [String] {
	let root = URL(fileURLWithPath: folder).standardizedFileURL.pathComponents
	var targets: [String] = []
	for locator in locators {
		let parts = URL(fileURLWithPath: locator).standardizedFileURL.pathComponents
		let target = parts.count > root.count && Array(parts.prefix(root.count)) == root
			? NSString.path(withComponents: Array(parts.prefix(root.count + 1)))
			: locator
		if !targets.contains(target) { targets.append(target) }
	}
	return targets
}

extension ReceiveFolder {
	var isFileSystemPath: Bool { kind == .fileSystemPath }
}
