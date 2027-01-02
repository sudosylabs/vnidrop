import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import VniDrop

final class ThumbnailMakerTests: XCTestCase {
	private func writePNG(to url: URL) throws {
		let context = try XCTUnwrap(CGContext(
			data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
			space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
		))
		context.setFillColor(CGColor(red: 0.6, green: 0.3, blue: 0.9, alpha: 1))
		context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
		let image = try XCTUnwrap(context.makeImage())
		let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
		CGImageDestinationAddImage(destination, image, nil)
		XCTAssertTrue(CGImageDestinationFinalize(destination))
	}

	func testImageFileBecomesASmallJpegPreview() async throws {
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("thumb-\(UUID().uuidString).png")
		try writePNG(to: url)
		defer { try? FileManager.default.removeItem(at: url) }
		let preview = await QuickLookThumbnailMaker().thumbnail(at: url)
		let data = try XCTUnwrap(preview)
		XCTAssertEqual(Array(data.prefix(3)), [0xFF, 0xD8, 0xFF])
		XCTAssertLessThanOrEqual(data.count, PreviewStoragePolicy().maxEntryBytes)
	}

	func testMissingFileHasNoPreview() async {
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID().uuidString).png")
		let data = await QuickLookThumbnailMaker().thumbnail(at: url)
		XCTAssertNil(data)
	}
}
