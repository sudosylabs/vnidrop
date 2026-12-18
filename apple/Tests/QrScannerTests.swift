#if os(iOS)
import XCTest
import UIKit
@testable import VniDrop

@MainActor
final class QrScannerTests: XCTestCase {

	/// Regression: with no camera the scanner finished while it was still being
	/// presented, could not dismiss, and stayed on screen with dead buttons.
	func testMissingCameraFinishesOnlyOnceShownAndDismisses() throws {
		var results: [Result<String, Error>] = []
		let scanner = QrScannerViewController(onOpenFile: {}, captureDevice: { nil }) { results.append($0) }

		let window = UIWindow(frame: UIScreen.main.bounds)
		let root = UIViewController()
		window.rootViewController = root
		window.makeKeyAndVisible()
		defer { window.isHidden = true }

		scanner.loadViewIfNeeded()
		XCTAssertTrue(results.isEmpty, "Loading the view must not finish the scan before it is on screen")

		root.present(scanner, animated: false)
		let dismissed = expectation(description: "scanner dismissed with the camera error")
		Task { @MainActor in
			while root.presentedViewController != nil || results.isEmpty {
				try? await Task.sleep(for: .milliseconds(20))
			}
			dismissed.fulfill()
		}
		wait(for: [dismissed], timeout: 5)

		XCTAssertEqual(results.count, 1)
		guard case .failure(let error) = try XCTUnwrap(results.first) else {
			return XCTFail("Expected the camera error, got a scanned value")
		}
		guard case .cameraUnavailable = error as? InvitationError else {
			return XCTFail("Expected cameraUnavailable, got \(error)")
		}
	}

	/// Regression: cancelling the invitation file picker reported nothing, so the
	/// receive flow stayed open and Send > Files and Folder were refused.
	func testCancellingTheInvitationPickerReportsACancellation() {
		let actions = IosReceiveInvitationActions()
		var results: [Result<String, Error>] = []
		actions.documentResult = { results.append($0) }

		actions.documentPickerWasCancelled(UIDocumentPickerViewController(forOpeningContentTypes: [.data]))

		XCTAssertEqual(results.count, 1)
		guard case .failure(let error) = results.first else {
			return XCTFail("Expected a cancellation, got \(String(describing: results.first))")
		}
		XCTAssertTrue(error.isUserCancellation)
	}
}
#endif
