import Combine
import Foundation

/// Gives finished receives the same preview a send gets, drawn from the first
/// saved file QuickLook can render.
@MainActor
final class ReceivedPreviewLoader {
	private let repository: CoreGateway
	private let fileSystemService: FileSystemService
	private let preferences: AppPreferencesRepository
	private let previews: FilePreviewRepository
	private let thumbnailMaker: ThumbnailMaking
	/// Each transfer is tried once per launch, so files that have no preview
	/// (or were moved away) are not re-read on every state change.
	private var attempted = Set<UInt64>()
	private var cancellables = Set<AnyCancellable>()

	/// How many of a transfer's files are tried before falling back to the glyph.
	private let maxCandidates = 3

	init(
		repository: CoreGateway,
		fileSystemService: FileSystemService,
		preferences: AppPreferencesRepository,
		previews: FilePreviewRepository,
		thumbnailMaker: ThumbnailMaking = QuickLookThumbnailMaker()
	) {
		self.repository = repository
		self.fileSystemService = fileSystemService
		self.preferences = preferences
		self.previews = previews
		self.thumbnailMaker = thumbnailMaker

		repository.statePublisher
			.map { core in
				core.isInitialized ? core.transfers.filter { $0.direction == .receive && $0.status == .done } : []
			}
			.sink { [weak self] in self?.load($0) }
			.store(in: &cancellables)
	}

	private func load(_ transfers: [Transfer]) {
		let pending = transfers.filter {
			!attempted.contains($0.transferId) && !previews.hasPreview(transferId: $0.transferId)
		}
		guard !pending.isEmpty else { return }
		pending.forEach { attempted.insert($0.transferId) }
		Task { await makePreviews(for: pending) }
	}

	private func makePreviews(for transfers: [Transfer]) async {
		guard case .success(let artifacts) = await repository.receivedArtifacts() else { return }
		let folder = fileSystemService.effectiveReceiveFolder(preferences.preferences.receiveFolder)
		for transfer in transfers {
			let paths = artifacts.filter { $0.transferLocalId == transfer.localId }.map(\.locator).prefix(maxCandidates)
			guard !paths.isEmpty else { continue }
			// Custom macOS folders are sandboxed; reading needs the folder's scope.
			let result: Result<Data?, Error> = await fileSystemService.withReceiveFolderAccess(folder) { _ in
				for path in paths {
					if let data = await thumbnailMaker.thumbnail(at: URL(fileURLWithPath: path)) {
						return .success(data)
					}
				}
				return .success(nil)
			}
			if case .success(let data?) = result {
				previews.save(transferId: transfer.transferId, bytes: data)
			}
		}
	}
}
