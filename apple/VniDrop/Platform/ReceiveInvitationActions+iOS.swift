#if os(iOS)
import UIKit
import SwiftUI
import SFSafeSymbols
@preconcurrency import AVFoundation
import UniformTypeIdentifiers

@MainActor
func makeReceiveInvitationActions() -> ReceiveInvitationActions { IosReceiveInvitationActions() }

/// iOS invitation acquisition:
/// document picker and camera QR scanner.
final class IosReceiveInvitationActions: NSObject, ReceiveInvitationActions, UIDocumentPickerDelegate {
	// Internal, not private, so tests can stand in for a presented picker.
	var documentResult: ((Result<String, Error>) -> Void)?
	private var qrController: QrScannerViewController?

	var fileAvailability: ReceiveMethodAvailability { .available }
	var qrAvailability: ReceiveMethodAvailability {
		AVCaptureDevice.default(for: .video) != nil ? .available : .unavailable
	}

	func pickInvitation(onResult: @escaping (Result<String, Error>) -> Void) {
		cancel()
		documentResult = onResult
		let picker = UIDocumentPickerViewController(forOpeningContentTypes: [vniDropInvitationType], asCopy: true)
		picker.delegate = self
		picker.modalPresentationStyle = .formSheet
		guard let presenter = topPresenter() else {
			documentResult = nil
			return onResult(.failure(InvitationError.viewControllerUnavailable))
		}
		presenter.present(picker, animated: true)
	}

	func scanQrCode(onOpenFile: @escaping () -> Void, onResult: @escaping (Result<String, Error>) -> Void) {
		cancel()
		guard let presenter = topPresenter() else {
			return onResult(.failure(InvitationError.viewControllerUnavailable))
		}
		ensureCameraAccess { [weak self] granted in
			guard let self else { return }
			// "Open a .vnd invitation instead" ends the scan, then opens the picker.
			let openFile: () -> Void = { [weak self] in
				self?.qrController = nil
				onOpenFile()
			}
			guard granted else {
				let denied = UIHostingController(rootView: CameraDeniedView(
					onOpenFile: { presenter.dismiss(animated: true, completion: openFile) },
					onCancel: { presenter.dismiss(animated: true) { onResult(.failure(InvitationError.cancelled)) } }
				))
				return presenter.present(denied, animated: true)
			}
			let scanner = QrScannerViewController(onOpenFile: openFile) { result in
				self.qrController = nil
				onResult(result)
			}
			self.qrController = scanner
			scanner.modalPresentationStyle = .fullScreen
			presenter.present(scanner, animated: true)
		}
	}

	func cancel() {
		qrController?.cancelScan()
		qrController = nil
		documentResult = nil
	}

	// UIDocumentPickerDelegate
	func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		let result = documentResult
		documentResult = nil
		guard let result else { return }
		guard let url = urls.first else {
			result(.failure(InvitationError.invalidInvitationURL))
			return
		}
		Task {
			result(await Task.detached { Result { try readInvitationFile(url) } }.value)
		}
	}

	// Report the cancel: the caller opened a receive flow for this pick, and
	// silence left it open, which then blocked Send > Files and Folder.
	func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
		let result = documentResult
		documentResult = nil
		result?(.failure(InvitationError.cancelled))
	}

	private func ensureCameraAccess(_ completion: @escaping (Bool) -> Void) {
		switch AVCaptureDevice.authorizationStatus(for: .video) {
		case .authorized:
			completion(true)
		case .notDetermined:
			// The permission callback is delivered back on the main queue.
			nonisolated(unsafe) let completion = completion
			AVCaptureDevice.requestAccess(for: .video) { granted in
				DispatchQueue.main.async { completion(granted) }
			}
		default:
			completion(false)
		}
	}
}

/// Full-screen camera QR scanner, ported from `QrScannerViewController`.
final class QrScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
	private let onResult: (Result<String, Error>) -> Void
	private let onOpenFile: () -> Void
	private let captureDevice: () -> AVCaptureDevice?
	private let session = AVCaptureSession()
	private var previewLayer: AVCaptureVideoPreviewLayer?
	private var finished = false
	private var sessionConfigured = false

	init(
		onOpenFile: @escaping () -> Void,
		captureDevice: @escaping () -> AVCaptureDevice? = { AVCaptureDevice.default(for: .video) },
		onResult: @escaping (Result<String, Error>) -> Void
	) {
		self.onOpenFile = onOpenFile
		self.captureDevice = captureDevice
		self.onResult = onResult
		super.init(nibName: nil, bundle: nil)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	override func viewDidLoad() {
		super.viewDidLoad()
		view.backgroundColor = .black

		let overlay = UIHostingController(rootView: ScannerOverlay(
			onCancel: { [weak self] in self?.cancelScan() },
			onOpenFile: { [weak self] in self?.openFileInstead() }
		))
		overlay.view.backgroundColor = .clear
		overlay.view.frame = view.bounds
		overlay.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		addChild(overlay)
		view.addSubview(overlay.view)
		overlay.didMove(toParent: self)
	}

	// Not in viewDidLoad: a missing camera finishes at once, and a finish that
	// runs before the presentation completes cannot dismiss, which left the
	// scanner on screen with every button ignored.
	override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)
		guard !sessionConfigured else { return }
		sessionConfigured = true
		configureSession()
	}

	override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		previewLayer?.frame = view.bounds
	}

	override func viewWillDisappear(_ animated: Bool) {
		super.viewWillDisappear(animated)
		if session.isRunning { session.stopRunning() }
	}

	func cancelScan() {
		finish(.failure(InvitationError.cancelled))
	}

	private func openFileInstead() {
		if finished { return }
		finished = true
		if session.isRunning { session.stopRunning() }
		dismiss(animated: true, completion: onOpenFile)
	}

	private func configureSession() {
		guard let device = captureDevice(),
			  let input = try? AVCaptureDeviceInput(device: device),
			  session.canAddInput(input) else {
			return finish(.failure(InvitationError.cameraUnavailable))
		}
		session.addInput(input)
		let output = AVCaptureMetadataOutput()
		guard session.canAddOutput(output) else {
			return finish(.failure(InvitationError.cameraUnavailable))
		}
		session.addOutput(output)
		output.setMetadataObjectsDelegate(self, queue: .main)
		output.metadataObjectTypes = [.qr]

		let layer = AVCaptureVideoPreviewLayer(session: session)
		layer.videoGravity = .resizeAspectFill
		layer.frame = view.bounds
		view.layer.insertSublayer(layer, at: 0)
		previewLayer = layer
		session.sessionPreset = .high

		DispatchQueue.global(qos: .userInitiated).async { [session] in session.startRunning() }
	}

	// The metadata output delegate queue is `.main`, so hop back onto the main
	// actor to touch view-controller state.
	nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
		let value = metadataObjects
			.compactMap { $0 as? AVMetadataMachineReadableCodeObject }
			.first { $0.type == .qr }?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		guard !value.isEmpty else { return }
		MainActor.assumeIsolated { finish(.success(value)) }
	}

	private func finish(_ result: Result<String, Error>) {
		if finished { return }
		finished = true
		if session.isRunning { session.stopRunning() }
		if presentingViewController != nil {
			dismiss(animated: true) { self.onResult(result) }
		} else {
			onResult(result)
		}
	}
}

/// Close, the viewfinder corners, the hint and the file route over the live
/// camera preview.
private struct ScannerOverlay: View {
	let onCancel: () -> Void
	let onOpenFile: () -> Void

	var body: some View {
		VStack(spacing: 0) {
			HStack {
				Button(action: onCancel) {
					Image(systemSymbol: .xmark)
						.font(.system(size: 17, weight: .semibold))
						.frame(width: 30, height: 30)
				}
				.buttonStyle(.glass)
				.buttonBorderShape(.circle)
				.controlSize(.large)
				.accessibilityLabel(String(localized: L10n.Button.close))
				Spacer()
			}
			Spacer()
			ViewfinderCorners()
				.stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
				.frame(width: 250, height: 250)
				.accessibilityHidden(true)
			Text(String(localized: L10n.Ios.scanPoint))
				.font(.headline)
				.multilineTextAlignment(.center)
				.shadow(color: .black.opacity(0.4), radius: 6)
				.padding(.top, 28)
			Spacer()
			Button(action: onOpenFile) {
				Label(String(localized: L10n.Ios.openInvitationFile), systemSymbol: .docText)
					.font(.body.weight(.semibold))
			}
			.buttonStyle(.glass)
			.buttonBorderShape(.capsule)
			.controlSize(.extraLarge)
			.padding(.bottom, 8)
		}
		.foregroundStyle(.white)
		.padding(20)
	}
}

/// The four corner brackets of the viewfinder.
private struct ViewfinderCorners: Shape {
	func path(in rect: CGRect) -> Path {
		let arm: CGFloat = 44
		let radius: CGFloat = 22
		var path = Path()
		for (corner, dx, dy) in [
			(CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0), (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
			(CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0), (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0),
		] {
			path.move(to: CGPoint(x: corner.x, y: corner.y + dy * arm))
			path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * radius))
			path.addQuadCurve(
				to: CGPoint(x: corner.x + dx * radius, y: corner.y),
				control: corner
			)
			path.addLine(to: CGPoint(x: corner.x + dx * arm, y: corner.y))
		}
		return path
	}
}

/// Shown instead of the scanner when camera access was refused: how to turn it
/// on, or the file route that needs no camera.
private struct CameraDeniedView: View {
	@Environment(\.openURL) private var openURL
	let onOpenFile: () -> Void
	let onCancel: () -> Void

	var body: some View {
		NavigationStack {
			ContentUnavailableView {
				Label(String(localized: L10n.Scanner.cameraNeededTitle), systemSymbol: .cameraFill)
			} description: {
				Text(String(localized: L10n.Error.camera))
				Text(String(localized: L10n.Apple.cameraSettingsHint))
			} actions: {
				Button(String(localized: L10n.Button.openSettings)) {
					if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
				}
				.prominentButtonStyle()
				Button(String(localized: L10n.Scanner.openFileInstead), action: onOpenFile)
			}
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button(String(localized: L10n.Button.cancel), action: onCancel)
				}
			}
		}
	}
}

#endif
