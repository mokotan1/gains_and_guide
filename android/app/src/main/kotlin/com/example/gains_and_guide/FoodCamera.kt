package com.example.gains_and_guide

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.SystemClock
import android.util.Size
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.Camera
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.util.concurrent.Executors

internal class FoodCameraFactory(
    private val activity: FlutterFragmentActivity,
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE), AutoCloseable {
    private val channel = MethodChannel(messenger, "gains_and_guide/food_camera")
    private var pending: MethodChannel.Result? = null
    private val permission = activity.registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        pending?.success(granted)
        pending = null
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when {
                call.method != "request" -> result.notImplemented()
                activity.checkSelfPermission(Manifest.permission.CAMERA) ==
                    PackageManager.PERMISSION_GRANTED -> result.success(true)
                pending != null -> result.error("busy", null, null)
                else -> {
                    pending = result
                    try {
                        permission.launch(Manifest.permission.CAMERA)
                    } catch (_: RuntimeException) {
                        pending = null
                        result.success(false)
                    }
                }
            }
        }
    }

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        FoodCamera(context, activity, MethodChannel(messenger, "gains_and_guide/scan/$viewId"))

    override fun close() {
        channel.setMethodCallHandler(null)
        permission.unregister()
        pending?.success(false)
        pending = null
    }
}

@androidx.annotation.OptIn(androidx.camera.camera2.interop.ExperimentalCamera2Interop::class)
internal class FoodCamera(
    context: Context,
    private val activity: FlutterFragmentActivity,
    private val channel: MethodChannel,
) : PlatformView {
    private val view = PreviewView(context).apply {
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FIT_CENTER
    }
    private val main = ContextCompat.getMainExecutor(activity)
    private val worker = Executors.newSingleThreadExecutor()
    private var provider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private val focus = LabelFocus(context, main) { channel.invokeMethod("macro", it) }
    private val preview = Preview.Builder().apply {
        androidx.camera.camera2.interop.Camera2Interop.Extender(this)
            .setSessionCaptureCallback(focus)
    }.build()
    @Suppress("DEPRECATION")
    private val analysis = ImageAnalysis.Builder()
        .setTargetResolution(Size(1920, 1440))
        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
    private val barcodeAnalysis = barcodeAnalyzer()
    @Suppress("DEPRECATION")
    private val capture = ImageCapture.Builder()
        .setCaptureMode(ImageCapture.CAPTURE_MODE_MAXIMIZE_QUALITY)
        .setTargetResolution(Size(4000, 3000))
        .build()
    private var boundMode: String? = null
    private var pendingPhoto: MethodChannel.Result? = null
    private val barcode by lazy { ProductBarcode() }
    private val dishes by lazy { DishClassifier.catalog(activity) }
    private var classifier: DishClassifier? = null
    private val ocr = LabelScanner(activity.applicationContext)
    @Volatile private var disposed = false
    @Volatile private var mode = "paused"
    @Volatile private var next = 0L

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "mode") {
                mode = call.arguments as String
                bindCamera()
                result.success(null)
            } else if (call.method == "capture") {
                takePhoto(call.arguments == true, result)
            } else if (call.method == "macro") {
                if ((mode == "label" || mode == "barcode") && pendingPhoto == null)
                    focus.select(call.arguments == true)
                result.success(null)
            } else if (call.method == "focus") {
                val point = view.meteringPointFactory.createPoint(
                    call.argument<Double>("x")!!.toFloat() * view.width,
                    call.argument<Double>("y")!!.toFloat() * view.height)
                camera?.cameraControl?.startFocusAndMetering(FocusMeteringAction.Builder(point).build())
                result.success(null)
            } else result.notImplemented()
        }
        view.post {
            if (disposed) return@post
            val future = ProcessCameraProvider.getInstance(activity)
            future.addListener({
                if (disposed) return@addListener
                try {
                    val cameras = future.get()
                    provider = cameras
                    preview.setSurfaceProvider(view.surfaceProvider)
                    analysis.setAnalyzer(worker, ::analyze)
                    barcodeAnalysis.setAnalyzer(worker, ::analyze)
                    bindCamera()
                } catch (_: Exception) {
                    channel.invokeMethod("error", "camera")
                }
            }, main)
        }
    }

    private fun bindCamera() {
        val cameras = provider ?: return
        if (disposed || mode == "paused") return
        try {
            if (boundMode != mode) {
                focus.reset()
                camera = null
                boundMode = null
                next = 0L
                cameras.unbind(preview, analysis, barcodeAnalysis, capture)
                val useCase = when (mode) {
                    "label" -> capture
                    "barcode" -> barcodeAnalysis
                    else -> analysis
                }
                camera = try {
                    cameras.bindToLifecycle(activity, CameraSelector.DEFAULT_BACK_CAMERA, preview, useCase)
                } catch (e: IllegalArgumentException) {
                    if (mode != "barcode") throw e
                    cameras.unbind(preview, barcodeAnalysis)
                    cameras.bindToLifecycle(activity, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis)
                }
                boundMode = mode
                if (mode == "label" || mode == "barcode") focus.bind(requireNotNull(camera))
                if (mode == "food") {
                    channel.invokeMethod("catalog", dishes.map { line ->
                        val parts = line.split('|')
                        listOf(parts.first(), parts.getOrElse(2) { parts.first() })
                    })
                }
            }
            if (mode == "label" || mode == "barcode") channel.invokeMethod("ready", null)
        } catch (_: Exception) {
            channel.invokeMethod("error", "camera")
        }
    }

    private fun takePhoto(curved: Boolean, result: MethodChannel.Result) {
        if (disposed || mode != "label" || boundMode != "label" || pendingPhoto != null) {
            result.error("not_ready", null, null)
            return
        }
        focus.resetForShot()
        pendingPhoto = result
        fun complete(readings: List<String>?) {
            if (pendingPhoto !== result) return
            pendingPhoto = null
            if (readings == null) result.error("capture", null, null)
            else result.success(readings)
        }
        try {
            capture.takePicture(main, object : ImageCapture.OnImageCapturedCallback() {
                override fun onError(exception: ImageCaptureException) = complete(null)

                override fun onCaptureSuccess(image: ImageProxy) {
                    if (disposed || pendingPhoto !== result) {
                        image.close()
                        return
                    }
                    worker.execute {
                        val readings = try {
                            recognizePhoto(image, curved, result)
                        } catch (_: Exception) {
                            null
                        }
                        main.execute { complete(readings) }
                    }
                }
            })
        } catch (_: Exception) {
            complete(null)
        }
    }

    private fun recognizePhoto(frame: ImageProxy, curved: Boolean,
                               result: MethodChannel.Result): List<String> {
        val rotation = frame.imageInfo.rotationDegrees
        val source = try { frame.toBitmap() } finally { frame.close() }
        val original = LabelPhoto.upright(source, rotation)
        if (source !== original) source.recycle()
        try {
            val bytes = LabelPhoto.preview(original)
            main.execute {
                if (!disposed && pendingPhoto === result) channel.invokeMethod("photo", bytes)
            }
            return ocr.scan(original, curved, { disposed }) { warning ->
                main.execute {
                    if (!disposed && pendingPhoto === result) channel.invokeMethod("quality", warning)
                }
            }
        } finally {
            original.recycle()
        }
    }

    private fun analyze(frame: ImageProxy) {
        try {
            val now = SystemClock.elapsedRealtime()
            val current = mode
            if (disposed || (current != "food" && current != "barcode") || now < next) return
            if (current == "barcode") {
                next = now + 150
                val plane = frame.planes.first()
                val code = barcode.decode(plane.buffer, frame.width, frame.height,
                    plane.rowStride, plane.pixelStride, frame.imageInfo.rotationDegrees)
                if (code != null) main.execute {
                    if (!disposed && mode == "barcode") channel.invokeMethod("barcode", code)
                }
                return
            }
            next = now + 900
            val bitmap = frame.toBitmap()
            val data = try {
                val ranker = classifier ?: DishClassifier(activity, dishes).also { classifier = it }
                ranker.detect(bitmap, frame.imageInfo.rotationDegrees)
            } finally {
                bitmap.recycle()
            }
            main.execute {
                if (!disposed && mode == "food") channel.invokeMethod("food", data)
            }
        } catch (_: Exception) {
            main.execute {
                if (!disposed && (mode == "food" || mode == "barcode")) {
                    val reason = mode
                    mode = "paused"
                    channel.invokeMethod("error", reason)
                }
            }
        } finally {
            frame.close()
        }
    }

    override fun getView() = view

    companion object {
        fun barcodeAnalyzer(): ImageAnalysis = ImageAnalysis.Builder()
            .setResolutionSelector(ResolutionSelector.Builder()
                .setResolutionStrategy(ResolutionStrategy(Size(3648, 2736),
                    ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER))
                .build())
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
    }

    override fun dispose() {
        if (disposed) return
        disposed = true
        channel.setMethodCallHandler(null)
        focus.reset()
        analysis.clearAnalyzer()
        barcodeAnalysis.clearAnalyzer()
        pendingPhoto?.error("closed", null, null)
        pendingPhoto = null
        provider?.unbind(preview, analysis, barcodeAnalysis, capture)
        worker.execute {
            classifier?.close()
            ocr.close()
        }
        worker.shutdown()
    }
}
