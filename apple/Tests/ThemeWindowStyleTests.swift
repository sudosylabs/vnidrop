#if os(iOS)
import UIKit
import XCTest
@testable import VniDrop

/// Regression: switching Appearance while a sheet was open left the sheet in the old
/// style, because `preferredColorScheme` does not reach an already-presented sheet.
/// The theme now sets the window's override, which UIKit applies to presented sheets.
@MainActor
final class ThemeWindowStyleTests: XCTestCase {
	func testThemeModeMapsToWindowStyle() {
		XCTAssertEqual(ThemeMode.system.userInterfaceStyle, .unspecified)
		XCTAssertEqual(ThemeMode.light.userInterfaceStyle, .light)
		XCTAssertEqual(ThemeMode.dark.userInterfaceStyle, .dark)
	}

	func testChangingStyleUpdatesWindowAndPresentedSheet() throws {
		let scene = try XCTUnwrap(
			UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
		)
		let window = UIWindow(windowScene: scene)
		defer { window.isHidden = true }
		let root = UIViewController()
		window.rootViewController = root
		window.makeKeyAndVisible()
		let sheet = UIViewController()
		root.present(sheet, animated: false)
		settle()
		XCTAssertTrue(sheet.view.window === window)

		let view = WindowInterfaceStyle.StyleApplyingView()
		view.style = .light
		root.view.addSubview(view)
		XCTAssertEqual(window.overrideUserInterfaceStyle, .light)

		view.style = .dark
		XCTAssertEqual(window.overrideUserInterfaceStyle, .dark)
		settle()
		XCTAssertEqual(sheet.traitCollection.userInterfaceStyle, .dark)

		view.style = .light
		settle()
		XCTAssertEqual(sheet.traitCollection.userInterfaceStyle, .light)
	}

	/// Lets UIKit run its deferred trait propagation pass.
	private func settle() {
		RunLoop.main.run(until: Date().addingTimeInterval(0.1))
	}
}
#endif
