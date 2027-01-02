import CoreGraphics
import Foundation
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Makes the small preview a transfer shows in place of its file-type glyph.
protocol ThumbnailMaking: Sendable {
	/// A JPEG preview of the file at `url`, or nil when the system can only draw
	/// a generic icon for it. Callers hold any security-scoped access it needs.
	func thumbnail(at url: URL) async -> Data?
}

struct QuickLookThumbnailMaker: ThumbnailMaking {
	var side: CGFloat = 160
	var scale: CGFloat = 2

	func thumbnail(at url: URL) async -> Data? {
		// `.thumbnail` only: a generic file icon would just repeat the glyph.
		let request = QLThumbnailGenerator.Request(
			fileAt: url, size: CGSize(width: side, height: side), scale: scale, representationTypes: .thumbnail
		)
		guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
		else { return nil }
		return Self.jpeg(representation.cgImage)
	}

	/// Flattens onto white first: JPEG has no alpha, and transparent pixels
	/// would otherwise come out black.
	static func jpeg(_ image: CGImage, quality: Double = 0.8) -> Data? {
		let width = image.width, height = image.height
		guard width > 0, height > 0,
			let context = CGContext(
				data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
				space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
			)
		else { return nil }
		let rect = CGRect(x: 0, y: 0, width: width, height: height)
		context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
		context.fill(rect)
		context.draw(image, in: rect)
		guard let flattened = context.makeImage() else { return nil }
		let data = NSMutableData()
		guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
		else { return nil }
		CGImageDestinationAddImage(
			destination, flattened, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
		)
		return CGImageDestinationFinalize(destination) ? data as Data : nil
	}
}

extension PickedShareFile {
	/// Runs `body` with read access to the picked file. The macOS sandbox drops
	/// the picker's scope at once, so the pick-time bookmark is resolved and its
	/// scope held for as long as `body` reads.
	func withReadAccess<Output: Sendable>(_ body: @Sendable (URL) async -> Output?) async -> Output? {
		#if os(macOS)
		if let bookmark = securityScopeBookmark {
			var stale = false
			guard let url = try? URL(
				resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
				relativeTo: nil, bookmarkDataIsStale: &stale
			) else { return nil }
			let accessing = url.startAccessingSecurityScopedResource()
			defer { if accessing { url.stopAccessingSecurityScopedResource() } }
			return await body(url)
		}
		#endif
		return await body(URL(fileURLWithPath: value))
	}
}
