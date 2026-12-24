#if os(iOS)
import SwiftUI
import UIKit
import XCTest
@testable import VniDrop

/// Text the system can clip or recolor after our views lay it out, checked in rendered pixels.
@MainActor
final class PhoneLegibilityTests: XCTestCase {
	private var window: UIWindow?

	override func tearDown() async throws {
		window?.rootViewController?.dismiss(animated: false)
		window?.isHidden = true
		window = nil
	}

	func testReceivingHeadingKeepsItsWholeFirstLetter() async throws {
		let language = Bundle.main.preferredLocalizations.first ?? ""
		try XCTSkipUnless(language.hasPrefix("en"), "The check relies on the straight left stem of the R in \"Receiving\".")
		let gateway = FakeCoreGateway()
		gateway.setState(CoreState(isInitialized: true, transfers: [Fixtures.transfer(id: 1, direction: .receive, status: .receiving)]))
		let model = ReceiveModel(
			repository: gateway, fileSystemService: FakeFileSystemService(),
			preferences: Fixtures.preferences(), messages: UiMessageController()
		)
		await waitUntil { !model.coreState.transfers.isEmpty }

		let pixels = try await show(style: .light) {
			NavigationStack { PhoneReceivingView(model: model, savedDevices: [], transferId: 1) }
		}

		let top = pixels.height / 12
		// The heading is the first dark text below the navigation bar that starts near the leading edge.
		let rows = (top..<pixels.height / 2).map { y in (0..<pixels.width / 8).first { pixels.luminance($0, y) < 0.2 } }
		let start = try XCTUnwrap(rows.firstIndex { $0 != nil })
		let end = rows[start...].firstIndex { $0 == nil } ?? rows.endIndex
		// Round letters reach slightly above and below the R, so the outermost rows don't count.
		let trim = (end - start) / 6
		XCTAssertGreaterThan(trim, 2, "the heading's letters were found")
		let stem = rows[start + trim..<end - trim].compactMap { $0 }
		XCTAssertLessThanOrEqual(try XCTUnwrap(stem.max()) - XCTUnwrap(stem.min()), 3, "the R has a straight left stem")
	}

	func testApproveLabelIsReadableOnItsFill() async throws {
		let gateway = FakeCoreGateway()
		gateway.requests[1] = [Fixtures.request(id: "request", requestedAt: 10)]
		let approvals = ApprovalCoordinator(
			repository: gateway, notifications: LocalNotificationService(), visibility: AppVisibility(), messages: UiMessageController()
		)
		let send = SendModel(
			repository: gateway, fileSystemService: FakeFileSystemService(), preferences: Fixtures.preferences(),
			filePreviewRepository: FilePreviewRepository(appDataDir: NSTemporaryDirectory() + UUID().uuidString),
			messages: UiMessageController()
		)
		gateway.setState(CoreState(isInitialized: true, transfers: [Fixtures.transfer(id: 1, direction: .send, status: .sharing)]))
		gateway.emit(.approvalChanged(transferId: 1))
		await waitUntil { approvals.state.current != nil }

		for (style, colors) in [(UIUserInterfaceStyle.light, VniDropColors.light), (.dark, .dark)] {
			let pixels = try await show(style: style) {
				Color(.systemGroupedBackground).phoneApprovalAlert(approvals: approvals, sendModel: send)
			}
			let name = style == .dark ? "dark" : "light"
			let fill = UIColor(colors.accentFilled)
			let button = try XCTUnwrap(pixels.middle(ofShapeFilledWith: fill), "Approve has the prominent fill in \(name)")
			let ratios = button.map { x, y in pixels.contrast(x, y, with: fill) }
			XCTAssertGreaterThanOrEqual(try XCTUnwrap(ratios.max()), 4.5, "Approve's label in \(name)")
			window?.rootViewController?.dismiss(animated: false)
			window?.isHidden = true
		}
	}

	private func show<Content: View>(style: UIUserInterfaceStyle, @ViewBuilder content: () -> Content) async throws -> Pixels {
		let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
		let window = UIWindow(windowScene: scene)
		window.windowLevel = .alert + 1
		window.overrideUserInterfaceStyle = style
		window.rootViewController = UIHostingController(
			rootView: content().modifier(VniDropTheme(isDark: style == .dark)).preferredColorScheme(style == .dark ? .dark : .light)
		)
		window.makeKeyAndVisible()
		self.window = window
		try await Task.sleep(for: .milliseconds(1_200))
		let format = UIGraphicsImageRendererFormat()
		format.scale = 3
		let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
			window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
		}
		let shot = XCTAttachment(image: image)
		shot.name = style == .dark ? "dark" : "light"
		shot.lifetime = .keepAlways
		add(shot)
		return try Pixels(XCTUnwrap(image.cgImage))
	}
}

private struct Pixels {
	let width: Int
	let height: Int
	private var bytes: [UInt8]

	init(_ image: CGImage) throws {
		width = image.width
		height = image.height
		bytes = [UInt8](repeating: 0, count: width * height * 4)
		let context = try XCTUnwrap(CGContext(
			data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
			space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
		))
		context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
	}

	private func color(_ x: Int, _ y: Int) -> [Double] {
		let start = (y * width + x) * 4
		return bytes[start..<start + 3].map { Double($0) / 255 }
	}

	func luminance(_ x: Int, _ y: Int) -> Double { Self.luminance(color(x, y)) }

	/// WCAG contrast between a pixel and `fill`.
	func contrast(_ x: Int, _ y: Int, with fill: UIColor) -> Double {
		let pair = [luminance(x, y), Self.luminance(Self.components(fill))].sorted()
		return (pair[1] + 0.05) / (pair[0] + 0.05)
	}

	/// The middle half of the solid shape filled with `fill`. Text in the same color is
	/// ignored: no letter is as tall as `minimumHeight`.
	func middle(ofShapeFilledWith fill: UIColor, minimumHeight: Int = 80) -> [(Int, Int)]? {
		let target = Self.components(fill)
		var columns: [(x: Int, top: Int, bottom: Int)] = []
		for x in 0..<width {
			let ys = (0..<height).filter { y in zip(color(x, y), target).allSatisfy { abs($0 - $1) < 0.06 } }
			if ys.count >= minimumHeight, let top = ys.first, let bottom = ys.last { columns.append((x, top, bottom)) }
		}
		guard let left = columns.first?.x, let right = columns.last?.x,
			  let top = columns.map(\.top).min(), let bottom = columns.map(\.bottom).max() else { return nil }
		let dx = (right - left) / 4, dy = (bottom - top) / 4
		return (top + dy...bottom - dy).flatMap { y in (left + dx...right - dx).map { ($0, y) } }
	}

	private static func components(_ color: UIColor) -> [Double] {
		var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
		color.getRed(&red, green: &green, blue: &blue, alpha: nil)
		return [red, green, blue].map(Double.init)
	}

	private static func luminance(_ rgb: [Double]) -> Double {
		let linear = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
		return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
	}
}
#endif
