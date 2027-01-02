package com.vnidrop.app.feature.receive

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import android.util.Size
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size as GeometrySize
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.theme.LocalUsesDynamicColors
import com.vnidrop.app.ui.theme.VniDropTheme
import com.vnidrop.app.ui.theme.VniDropThemeTokens
import com.vnidrop.app.ui.platform.FullscreenDialog
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.*
import zxingcpp.BarcodeReader

@Composable
internal fun QrScanner(
	activity: ComponentActivity,
	onResult: (Result<String>) -> Unit,
	onDismiss: () -> Unit,
	onOpenFileInstead: (() -> Unit)? = null,
) {
	var granted by remember { mutableStateOf(ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) }
	var requested by rememberSaveable { mutableStateOf(false) }
	val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted = it }
	val owner = LocalLifecycleOwner.current
	DisposableEffect(owner) {
		val observer = LifecycleEventObserver { _, event ->
			if (event == Lifecycle.Event.ON_RESUME) granted = ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
		}
		owner.lifecycle.addObserver(observer)
		onDispose { owner.lifecycle.removeObserver(observer) }
	}
	LaunchedEffect(Unit) {
		if (!granted && !requested) { requested = true; permission.launch(Manifest.permission.CAMERA) }
	}
	var camera by remember { mutableStateOf<Camera?>(null) }
	var torch by remember { mutableStateOf(false) }
	FullscreenDialog(onDismiss) {
		// Always dark as a viewfinder, but in the same accent as the rest of the app.
		VniDropTheme(isDarkTheme = true, useDynamicColors = LocalUsesDynamicColors.current) {
			Column(Modifier.fillMaxSize().background(VniDropThemeTokens.scannerBackground).systemBarsPadding().testTag("qr-scanner")) {
				Row(Modifier.fillMaxWidth().height(64.dp).padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
					IconButton(onClick = onDismiss) { PlatformIcon(AppIcon.Close, stringResource(Res.string.button_close), tint = VniDropThemeTokens.scannerContent) }
					Spacer(Modifier.weight(1f))
					if (granted && camera?.cameraInfo?.hasFlashUnit() == true) {
						IconToggleButton(checked = torch, onCheckedChange = { torch = it; camera?.cameraControl?.enableTorch(it) }) {
							PlatformIcon(
								AppIcon.Flashlight,
								stringResource(if (torch) Res.string.scanner_flash_off else Res.string.scanner_flash_on),
								tint = if (torch) MaterialTheme.colorScheme.primary else VniDropThemeTokens.scannerContent,
							)
						}
					}
				}
				Box(Modifier.weight(1f).fillMaxWidth()) {
					if (granted) CameraScanner(activity, onResult, onCameraChanged = { camera = it; torch = false })
					else CameraPermissionNeeded(activity, onRequest = { permission.launch(Manifest.permission.CAMERA) }, onOpenFileInstead = onOpenFileInstead)
				}
				if (granted && onOpenFileInstead != null) {
					Box(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 32.dp), contentAlignment = Alignment.Center) {
						Button(
							onClick = onOpenFileInstead,
							colors = ButtonDefaults.buttonColors(containerColor = VniDropThemeTokens.scannerControl, contentColor = VniDropThemeTokens.scannerContent),
						) {
							PlatformIcon(AppIcon.File, contentDescription = null, modifier = Modifier.size(ButtonDefaults.IconSize))
							Text(stringResource(Res.string.scanner_open_file_instead), Modifier.padding(start = ButtonDefaults.IconSpacing))
						}
					}
				}
			}
		}
	}
}

@Composable
private fun CameraPermissionNeeded(activity: ComponentActivity, onRequest: () -> Unit, onOpenFileInstead: (() -> Unit)?) {
	Column(
		Modifier.fillMaxSize().padding(horizontal = 40.dp),
		horizontalAlignment = Alignment.CenterHorizontally,
		verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
	) {
		PlatformIcon(AppIcon.Scan, null, tint = VniDropThemeTokens.scannerContent, modifier = Modifier.size(48.dp))
		Text(
			stringResource(Res.string.error_camera),
			modifier = Modifier.semantics { heading() },
			color = VniDropThemeTokens.scannerContent,
			style = MaterialTheme.typography.titleLarge,
			textAlign = TextAlign.Center,
		)
		Text(stringResource(Res.string.scanner_privacy_note), color = VniDropThemeTokens.scannerContentVariant, textAlign = TextAlign.Center)
		// After a second refusal Android stops showing the prompt; only Settings can grant it then.
		val canRequest = activity.shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)
		Button(
			onClick = {
				if (canRequest) onRequest()
				else activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}")))
			},
			colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary, contentColor = MaterialTheme.colorScheme.onPrimary),
		) { Text(stringResource(if (canRequest) Res.string.scanner_allow_camera else Res.string.scanner_open_settings)) }
		if (onOpenFileInstead != null) {
			TextButton(onClick = onOpenFileInstead, colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.primary)) {
				Text(stringResource(Res.string.scanner_open_file_instead))
			}
		}
	}
}

@Composable
private fun CameraScanner(activity: ComponentActivity, onResult: (Result<String>) -> Unit, onCameraChanged: (Camera?) -> Unit) {
	val lifecycleOwner = LocalLifecycleOwner.current
	val currentResult = rememberUpdatedState(onResult)
	val previewView = remember(activity) { PreviewView(activity).apply { implementationMode = PreviewView.ImplementationMode.COMPATIBLE } }
	val cameraChanged = rememberUpdatedState(onCameraChanged)
	var unavailable by remember { mutableStateOf(false) }
	var attempt by remember { mutableIntStateOf(0) }
	DisposableEffect(lifecycleOwner, previewView, attempt) {
		val mainExecutor = ContextCompat.getMainExecutor(activity)
		val executor = Executors.newSingleThreadExecutor()
		val disposed = AtomicBoolean(false)
		cameraChanged.value(null)
		val session = QrScanSession { currentResult.value(it) }
		val preview = Preview.Builder().build().also { it.setSurfaceProvider(previewView.surfaceProvider) }
		val analysis = ImageAnalysis.Builder()
			.setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
			.setResolutionSelector(ResolutionSelector.Builder().setResolutionStrategy(ResolutionStrategy(Size(1280, 720), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)).build())
			.build()
		val reader = BarcodeReader(BarcodeReader.Options(formats = setOf(BarcodeReader.Format.QR_CODE), tryRotate = true, tryInvert = true, tryHarder = true))
		analysis.setAnalyzer(executor) { frame ->
			try {
				if (!disposed.get()) {
					val value = reader.read(frame).firstOrNull { !it.text.isNullOrBlank() }?.text
					if (value != null) mainExecutor.execute { session.complete(Result.success(value)) }
				}
			} catch (_: Exception) {
				// A malformed frame must not end the camera session; the next frame can decode.
			} finally { frame.close() }
		}
		var provider: ProcessCameraProvider? = null
		val future = ProcessCameraProvider.getInstance(activity)
		future.addListener({
			if (!disposed.get()) {
				runCatching {
					val ready = future.get().also { provider = it }
					val selector = if (ready.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA)) CameraSelector.DEFAULT_BACK_CAMERA else CameraSelector.DEFAULT_FRONT_CAMERA
					cameraChanged.value(ready.bindToLifecycle(lifecycleOwner, selector, preview, analysis))
				}.onFailure { unavailable = true }
			}
		}, mainExecutor)
		onDispose {
			// Close delivery before unbinding: decoded frames may already be queued on main.
			session.close()
			disposed.set(true)
			analysis.clearAnalyzer()
			provider?.unbind(preview, analysis)
			executor.shutdown()
		}
	}
	Box(Modifier.fillMaxSize()) {
		AndroidView(factory = { previewView }, modifier = Modifier.fillMaxSize())
		if (unavailable) Surface(Modifier.align(Alignment.Center).padding(24.dp), shape = MaterialTheme.shapes.large) {
			Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
				Text(stringResource(Res.string.scanner_unavailable))
				Button(onClick = { unavailable = false; attempt++ }) { Text(stringResource(Res.string.button_retry)) }
			}
		} else {
			Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(28.dp)) {
				Viewfinder()
				Text(
					stringResource(Res.string.scanner_instruction),
					modifier = Modifier.padding(horizontal = 32.dp),
					color = VniDropThemeTokens.scannerContent,
					style = MaterialTheme.typography.titleMedium,
					textAlign = TextAlign.Center,
				)
			}
		}
	}
}

/** Square target that dims everything around it, so the code to scan is obvious. */
@Composable
private fun Viewfinder() {
	Box(
		Modifier.size(248.dp).drawBehind {
			val corner = CornerRadius(28.dp.toPx())
			val hole = Path().apply { addRoundRect(RoundRect(0f, 0f, size.width, size.height, corner)) }
			clipPath(hole, ClipOp.Difference) {
				drawRect(VniDropThemeTokens.scannerScrim, topLeft = Offset(-4000f, -4000f), size = GeometrySize(8000f + size.width, 8000f + size.height))
			}
			drawRoundRect(VniDropThemeTokens.cameraOverlay, cornerRadius = corner, style = Stroke(width = 2.dp.toPx()))
		},
	)
}
