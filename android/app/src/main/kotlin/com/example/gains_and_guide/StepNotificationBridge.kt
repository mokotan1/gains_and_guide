package com.example.gains_and_guide

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.lifecycleScope
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.time.Instant
import kotlinx.coroutines.launch

internal class StepNotificationBridge(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
) : AutoCloseable {
    private val channel = MethodChannel(messenger, "gains_and_guide/step_notification")
    private val events = EventChannel(messenger, "gains_and_guide/live_steps")
    private var pending: MethodChannel.Result? = null
    private val permissions = activity.registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions(),
    ) {
        val result = pending
        pending = null
        if (result != null) enable(result)
    }

    init {
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                TodaySteps.update(activity)
                TodaySteps.onDisplay = { sink.success(TodaySteps.display()) }
                sink.success(TodaySteps.display())
            }

            override fun onCancel(arguments: Any?) {
                TodaySteps.onDisplay = null
            }
        })
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "dailySteps" -> {
                    val start = call.argument<Number>("start")?.toLong()
                    val end = call.argument<Number>("end")?.toLong()
                    val observedAt = call.argument<Number>("through")?.toLong() ?: end
                    if (start == null || end == null || end <= start) {
                        result.error("interval", null, null)
                    } else {
                        val date = call.argument<String>("today")
                        val total = call.argument<Number>("steps")?.toLong()
                        activity.lifecycleScope.launch {
                            val source = readStepTotal(activity, Instant.ofEpochMilli(start),
                                Instant.ofEpochMilli(end), samsungOnly = true)
                            val reading = if (date != null) {
                                TodaySteps.update(activity, date, total, samsungSteps = source.count,
                                    through = if (source.failed) null else observedAt)
                                TodaySteps.display()
                            } else null
                            val values = reading?.takeIf { it["date"] == date }
                                ?: mapOf("steps" to (source.count ?: total), "samsung" to source.count)
                            result.success(values + ("failed" to source.failed))
                        }
                    }
                }
                "enabled" -> result.success(StepNotificationService.enabled(activity))
                "disable" -> {
                    StepNotificationService.disable(activity)
                    result.success(false)
                }
                "enable" -> {
                    val missing = StepNotificationService.missingPermissions(activity)
                    when {
                        pending != null -> result.error("busy", null, null)
                        missing.isEmpty() -> enable(result)
                        else -> {
                            pending = result
                            try {
                                permissions.launch(missing)
                            } catch (_: RuntimeException) {
                                pending = null
                                result.error("unavailable", null, null)
                            }
                        }
                    }
                }
                "settings" -> {
                    val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:" + activity.packageName))
                    result.success(runCatching { activity.startActivity(intent) }.isSuccess)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun enable(result: MethodChannel.Result) {
        when {
            !StepNotificationService.permitted(activity) -> result.error("permission", null, null)
            StepNotificationService.enable(activity) -> result.success(true)
            else -> result.error("unavailable", null, null)
        }
    }

    override fun close() {
        TodaySteps.onDisplay = null
        events.setStreamHandler(null)
        permissions.unregister()
        channel.setMethodCallHandler(null)
        pending?.error("cancelled", null, null)
        pending = null
    }
}
