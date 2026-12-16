package com.example.gains_and_guide

import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import kotlin.concurrent.thread

/**
 * The `health` plugin registers Health Connect permissions with
 * `ComponentActivity.registerForActivityResult`, which needs [FlutterFragmentActivity].
 */
class MainActivity : FlutterFragmentActivity() {
    private var deviceCalendarBridge: DeviceCalendarBridge? = null
    private var stepNotificationBridge: StepNotificationBridge? = null
    private var runGpsBridge: RunGpsBridge? = null
    private var foodCamera: FoodCameraFactory? = null
    private var workoutExportChannel: MethodChannel? = null
    private data class PendingExport(val bytes: ByteArray, val result: MethodChannel.Result)
    private var pendingExport: PendingExport? = null
    private var writingExport = false
    private val createWorkoutCsv = registerForActivityResult(
        ActivityResultContracts.CreateDocument("text/csv"),
    ) { uri ->
        val request = pendingExport ?: return@registerForActivityResult
        pendingExport = null
        if (uri == null) {
            request.result.success(false)
            return@registerForActivityResult
        }
        writingExport = true
        thread(name = "workout-csv-export") {
            val saved = runCatching {
                val stream = contentResolver.openOutputStream(uri)
                    ?: throw IOException("No document output stream")
                stream.use { it.write(request.bytes) }
            }.isSuccess
            runOnUiThread {
                writingExport = false
                if (saved) request.result.success(true)
                else request.result.error("write_failed", "Could not write the CSV.", null)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        foodCamera = FoodCameraFactory(this, flutterEngine.dartExecutor.binaryMessenger).also {
            flutterEngine.platformViewsController.registry.registerViewFactory(
                "gains_and_guide/food_camera", it)
        }
        stepNotificationBridge?.close()
        stepNotificationBridge = StepNotificationBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        runGpsBridge?.close()
        runGpsBridge = RunGpsBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            AndroidProductPreviewFactory.VIEW_TYPE,
            AndroidProductPreviewFactory(flutterEngine.dartExecutor.binaryMessenger),
        )
        deviceCalendarBridge?.close()
        deviceCalendarBridge = DeviceCalendarBridge(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        workoutExportChannel?.setMethodCallHandler(null)
        workoutExportChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "gains_and_guide/workout_export",
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method != "saveCsv") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                if (name == null || !Regex("workouts_[0-9_-]+\\.csv").matches(name) ||
                    bytes == null || bytes.isEmpty()
                ) {
                    result.error("invalid_csv", "Invalid CSV export.", null)
                } else if (pendingExport != null || writingExport) {
                    result.error("busy", "A CSV save is already open.", null)
                } else {
                    pendingExport = PendingExport(bytes, result)
                    try {
                        createWorkoutCsv.launch(name)
                    } catch (_: RuntimeException) {
                        pendingExport = null
                        result.error("picker_unavailable", "Could not open the file picker.", null)
                    }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        StepNotificationService.restore(this)
    }

    private fun closeWorkoutExport() {
        workoutExportChannel?.setMethodCallHandler(null)
        workoutExportChannel = null
        pendingExport?.result?.success(false)
        pendingExport = null
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        foodCamera?.close()
        foodCamera = null
        stepNotificationBridge?.close()
        stepNotificationBridge = null
        runGpsBridge?.close()
        runGpsBridge = null
        deviceCalendarBridge?.close()
        deviceCalendarBridge = null
        closeWorkoutExport()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        deviceCalendarBridge?.close()
        deviceCalendarBridge = null
        closeWorkoutExport()
        super.onDestroy()
    }
}
