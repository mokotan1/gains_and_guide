package com.example.gains_and_guide

import android.Manifest.permission.*
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.location.LocationManager
import android.os.Build
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class RunGpsBridge(
    private val activity: FlutterFragmentActivity, messenger: BinaryMessenger,
) : AutoCloseable {
    private val channel = MethodChannel(messenger, "gains_guide/run_gps")
    private var pending: Pair<MethodCall, MethodChannel.Result>? = null
    private val permissions = activity.registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions(),
    ) {
        val request = pending
        pending = null
        if (request != null) execute(request.first, request.second)
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start", "resume" -> {
                    val missing = mutableListOf<String>()
                    if (activity.checkSelfPermission(ACCESS_FINE_LOCATION) != PERMISSION_GRANTED) {
                        missing.add(ACCESS_COARSE_LOCATION)
                        missing.add(ACCESS_FINE_LOCATION)
                    }
                    if (Build.VERSION.SDK_INT >= 33 &&
                        activity.checkSelfPermission(POST_NOTIFICATIONS) != PERMISSION_GRANTED) {
                        missing.add(POST_NOTIFICATIONS)
                    }
                    when {
                        pending != null -> result.error("busy", "위치 권한 요청이 진행 중이에요.", null)
                        missing.isEmpty() -> execute(call, result)
                        else -> {
                            pending = call to result
                            try {
                                permissions.launch(missing.toTypedArray())
                            } catch (_: RuntimeException) {
                                pending = null
                                result.error("unavailable", "위치 권한을 요청할 수 없어요.", null)
                            }
                        }
                    }
                }
                "pause", "status", "finish", "clear" -> execute(call, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun execute(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id")
        if (call.method == "start" && id.isNullOrBlank()) {
            result.error("invalid", "러닝 기록 ID가 없어요.", null)
            return
        }
        if (call.method == "start" || call.method == "resume") {
            if (activity.checkSelfPermission(ACCESS_FINE_LOCATION) != PERMISSION_GRANTED) {
                result.error("permission", "앱 설정에서 정확한 위치 권한을 허용해 주세요.", null)
                return
            }
            val manager = activity.getSystemService(LocationManager::class.java)
            if (!manager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                result.error("gps_disabled", "휴대폰의 GPS 위치 기능을 켜 주세요.", null)
                return
            }
        }
        RunGpsSession.execute(activity.applicationContext, call.method, id,
            call.argument<Boolean>("autoPause") == true, call.argument<Boolean>("metadataOnly") == true,
            result::success) { code, message ->
            result.error(code, message, null)
        }
    }

    override fun close() {
        permissions.unregister()
        channel.setMethodCallHandler(null)
        pending?.second?.error("cancelled", "위치 권한 요청이 취소됐어요.", null)
        pending = null
    }
}
