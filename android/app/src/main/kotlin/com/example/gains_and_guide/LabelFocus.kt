package com.example.gains_and_guide

import android.content.Context
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.os.Build
import android.os.SystemClock
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.core.Camera
import java.util.concurrent.Executor

/** Use the logical camera only if it includes a wider lens with closer focus. */
@androidx.annotation.OptIn(androidx.camera.camera2.interop.ExperimentalCamera2Interop::class)
internal class LabelFocus(private val context: Context, private val main: Executor,
                          private val notify: (Boolean?) -> Unit) : CameraCaptureSession.CaptureCallback() {
    private var camera: Camera? = null
    private var limit = 0f
    private var wide = 1f
    private var macro = false
    private var manual = false
    private var since = 0L
    private var changed = 0L
    @Volatile private var watching = false

    fun resetForShot() { watching = false }

    fun reset() {
        watching = false
        camera?.cameraControl?.setZoomRatio(1f)
        camera = null
        manual = false
        macro = false
        since = 0
    }

    fun bind(active: Camera) {
        if (Build.VERSION.SDK_INT < 30) return
        val info = active.cameraInfo
        wide = info.zoomState.value?.minZoomRatio ?: return
        if (wide !in .3f.. .9f) return
        val available = runCatching {
            val manager = context.getSystemService(CameraManager::class.java)
            val logical = manager.getCameraCharacteristics(Camera2CameraInfo.from(info).cameraId)
            val focus = CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE
            val lengths = CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS
            limit = logical[focus] ?: return
            val focal = logical[lengths]?.minOrNull() ?: return
            limit > 0 && logical.physicalCameraIds.any { id ->
                val lens = manager.getCameraCharacteristics(id)
                (lens[focus] ?: 0f) > limit * 1.2f &&
                    (lens[lengths]?.minOrNull() ?: focal) < focal
            }
        }.getOrDefault(false)
        if (!available) return
        camera = active
        changed = SystemClock.elapsedRealtime()
        watching = true
        notify(false)
    }

    fun select(close: Boolean, byUser: Boolean = true) {
        val active = camera ?: return
        if (byUser) manual = true
        since = 0
        changed = SystemClock.elapsedRealtime()
        macro = close
        val zoom = active.cameraControl.setZoomRatio(if (close) wide else 1f)
        zoom.addListener({
            if (active !== camera || macro != close) return@addListener
            if (runCatching { zoom.get() }.isFailure) {
                reset()
                notify(null)
            } else notify(close)
        }, main)
    }

    override fun onCaptureCompleted(session: CameraCaptureSession, request: CaptureRequest,
                                    result: TotalCaptureResult) {
        if (!watching) return
        val distance = result[CaptureResult.LENS_FOCUS_DISTANCE] ?: return
        val af = result[CaptureResult.CONTROL_AF_STATE]
        main.execute {
            if (!watching || manual) return@execute
            val now = SystemClock.elapsedRealtime()
            if (now - changed < 1000) return@execute
            val stable = af == CaptureResult.CONTROL_AF_STATE_PASSIVE_FOCUSED ||
                af == CaptureResult.CONTROL_AF_STATE_FOCUSED_LOCKED
            val switch = if (macro) stable && distance < limit * .52f
                else distance >= limit * .9f
            if (!switch) since = 0L
            else if (since == 0L) since = now
            else if (now - since >= 650) select(!macro, byUser = false)
        }
    }
}
