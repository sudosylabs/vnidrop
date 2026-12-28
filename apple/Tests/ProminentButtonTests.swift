#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import VniDrop

@MainActor
final class ProminentButtonTests: XCTestCase {
	/// macOS drops the accent fill while a window is inactive, so a label that stays white disappears.
	func testLabelIsReadableWhileTheWindowIsInactive() throws {
		for (name, colors, appearance) in [
			("light", VniDropColors.light, NSAppearance.Name.aqua), ("dark", .dark, .darkAqua)
		] {
			let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
			window.isReleasedWhenClosed = false
			window.appearance = NSAppearance(named: appearance)
			let view = NSHostingView(
				rootView: Button {} label: { Text(verbatim: "Approve") }.prominentButtonStyle().controlSize(.large).padding(20)
					.background(Color(nsColor: .windowBackgroundColor)).environment(\.vniColors, colors)
			)
			window.contentView = view
			window.orderBack(nil)
			defer { window.close() }
			RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
			XCTAssertFalse(window.isKeyWindow, "the check is about an inactive window")

			let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
			view.cacheDisplay(in: view.bounds, to: image)
			// The middle of the button holds only the label and its fill.
			let luminances = (image.pixelsWide / 3..<image.pixelsWide * 2 / 3).flatMap { x in
				(image.pixelsHigh * 2 / 5..<image.pixelsHigh * 3 / 5).compactMap { y in luminance(image.colorAt(x: x, y: y)) }
			}
			let contrast = try (XCTUnwrap(luminances.max()) + 0.05) / (XCTUnwrap(luminances.min()) + 0.05)
			XCTAssertGreaterThanOrEqual(contrast, 4.5, "label on its fill in \(name)")
		}
	}

	private func luminance(_ color: NSColor?) -> CGFloat? {
		guard let color = color?.usingColorSpace(.sRGB) else { return nil }
		let linear = [color.redComponent, color.greenComponent, color.blueComponent].map {
			$0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4)
		}
		return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
	}
}
#endif
