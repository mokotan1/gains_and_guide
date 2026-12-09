package com.example.gains_and_guide

import android.Manifest
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.OperationCanceledException
import android.provider.CalendarContract
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Collections
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** Read-only access to the device's Calendar Provider; never calls insert/update/delete. */
internal class DeviceCalendarBridge(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
) : AutoCloseable {
    private val channel = MethodChannel(messenger, "gains_and_guide/device_calendar")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val signals = Collections.synchronizedSet(mutableSetOf<CancellationSignal>())
    // Method calls, replies, and lifecycle cleanup run on the main thread.
    private val pendingResults = mutableSetOf<MethodChannel.Result>()
    private var permissionResult: MethodChannel.Result? = null
    @Volatile private var closed = false

    private val permissionLauncher = activity.registerForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted ->
        val result = permissionResult
        permissionResult = null
        if (!closed) result?.success(granted)
    }

    init {
        channel.setMethodCallHandler(::onMethodCall)
    }

    private fun hasPermission(): Boolean = activity.checkSelfPermission(
        Manifest.permission.READ_CALENDAR,
    ) == PackageManager.PERMISSION_GRANTED

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (closed) {
            result.error("cancelled", "Calendar access was closed.", null)
            return
        }
        when (call.method) {
            "hasPermission" -> result.success(hasPermission())
            "requestPermission" -> requestPermission(result)
            "listCalendars" -> runQuery(result, ::listCalendars)
            "listEvents" -> {
                try {
                    val request = eventRequest(call)
                    runQuery(result) { signal -> listEvents(request, signal) }
                } catch (error: CalendarFailure) {
                    result.error(error.code, error.message, null)
                }
            }
            "openSettings" -> {
                try {
                    activity.startActivity(
                        Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", activity.packageName, null),
                        ),
                    )
                    result.success(null)
                } catch (_: RuntimeException) {
                    result.error("unsupported", "Application settings are unavailable.", null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun requestPermission(result: MethodChannel.Result) {
        if (hasPermission()) {
            result.success(true)
        } else if (permissionResult != null) {
            result.error("permission_request_in_progress", "A permission request is open.", null)
        } else {
            permissionResult = result
            try {
                // This is the only code path that opens the permission dialog.
                permissionLauncher.launch(Manifest.permission.READ_CALENDAR)
            } catch (_: RuntimeException) {
                permissionResult = null
                result.error("cancelled", "Calendar permission could not be requested.", null)
            }
        }
    }

    private fun runQuery(
        result: MethodChannel.Result,
        query: (CancellationSignal) -> Any,
    ) {
        if (!hasPermission()) {
            result.error("permission_denied", "Calendar read permission is required.", null)
            return
        }
        val signal = CancellationSignal()
        signals.add(signal)
        pendingResults.add(result)
        try {
            executor.execute {
                var value: Any? = null
                var failure: CalendarFailure? = null
                try {
                    signal.throwIfCanceled()
                    value = query(signal)
                } catch (error: CalendarFailure) {
                    failure = error
                } catch (_: SecurityException) {
                    failure = CalendarFailure("permission_denied", "Calendar read permission is required.")
                } catch (_: OperationCanceledException) {
                    failure = CalendarFailure("cancelled", "Calendar query was cancelled.")
                } catch (_: Exception) {
                    // Provider exceptions may contain private event/account data: never log or return them.
                    failure = CalendarFailure("query_failed", "The device calendar could not be read.")
                } finally {
                    signals.remove(signal)
                }
                val completedValue = value
                val completedFailure = failure
                mainHandler.post {
                    if (!closed && pendingResults.remove(result)) {
                        if (completedFailure == null) {
                            result.success(completedValue)
                        } else {
                            result.error(completedFailure.code, completedFailure.message, null)
                        }
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            signals.remove(signal)
            pendingResults.remove(result)
            result.error("cancelled", "Calendar access was closed.", null)
        }
    }

    private fun listCalendars(signal: CancellationSignal): List<Map<String, Any?>> {
        val projection = arrayOf(
            CalendarContract.Calendars._ID,
            CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
            CalendarContract.Calendars.NAME,
            CalendarContract.Calendars.ACCOUNT_NAME,
            CalendarContract.Calendars.VISIBLE,
        )
        val result = mutableListOf<Map<String, Any?>>()
        val cursor = activity.contentResolver.query(
            CalendarContract.Calendars.CONTENT_URI,
            projection,
            "${CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL} >= ? AND " +
                "(${CalendarContract.Calendars.DELETED} IS NULL OR ${CalendarContract.Calendars.DELETED} != 1)",
            arrayOf(CalendarContract.Calendars.CAL_ACCESS_READ.toString()),
            "${CalendarContract.Calendars.CALENDAR_DISPLAY_NAME} COLLATE NOCASE ASC, ${CalendarContract.Calendars._ID} ASC",
            signal,
        ) ?: throw CalendarFailure("query_failed", "The device calendar could not be read.")
        cursor.use {
            while (it.moveToNext()) {
                signal.throwIfCanceled()
                val name = it.getString(1)?.takeIf(String::isNotBlank)
                    ?: it.getString(2)?.takeIf(String::isNotBlank)
                    ?: "Calendar"
                result.add(
                    mapOf(
                        "id" to it.getLong(0).toString(),
                        "name" to name,
                        "accountName" to it.getString(3),
                        "isVisible" to (it.getInt(4) != 0),
                    ),
                )
            }
        }
        return result
    }

    private fun requireSource(calendarId: Long, signal: CancellationSignal) {
        val cursor = activity.contentResolver.query(
            ContentUris.withAppendedId(CalendarContract.Calendars.CONTENT_URI, calendarId),
            arrayOf(CalendarContract.Calendars._ID),
            "${CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL} >= ? AND " +
                "(${CalendarContract.Calendars.DELETED} IS NULL OR ${CalendarContract.Calendars.DELETED} != 1)",
            arrayOf(CalendarContract.Calendars.CAL_ACCESS_READ.toString()),
            null,
            signal,
        ) ?: throw CalendarFailure("query_failed", "The device calendar could not be read.")
        cursor.use {
            if (!it.moveToFirst()) {
                throw CalendarFailure("source_unavailable", "The selected calendar is unavailable.")
            }
        }
    }

    private fun listEvents(
        request: EventRequest,
        signal: CancellationSignal,
    ): List<Map<String, Any?>> {
        requireSource(request.calendarId, signal)
        // A URI range triggers provider-side recurrence expansion. Include both
        // local instants and UTC all-day dates, then filter each kind separately.
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, min(request.start, request.allDayStart))
            ContentUris.appendId(it, max(request.end, request.allDayEnd))
        }.build()
        val projection = arrayOf(
            CalendarContract.Instances.EVENT_ID,
            CalendarContract.Instances.CALENDAR_ID,
            CalendarContract.Instances.TITLE,
            CalendarContract.Instances.DESCRIPTION,
            CalendarContract.Instances.BEGIN,
            CalendarContract.Instances.END,
            CalendarContract.Instances.ALL_DAY,
        )
        // Deleting an event removes its instances. DELETED belongs to Events'
        // sync metadata, not the public Instances column contract; do not rely
        // on a provider-specific joined column here.
        val selection = "${CalendarContract.Instances.CALENDAR_ID} = ? AND " +
            "(${CalendarContract.Instances.STATUS} IS NULL OR ${CalendarContract.Instances.STATUS} != ?) AND " +
            "(${CalendarContract.Instances.SELF_ATTENDEE_STATUS} IS NULL OR " +
            "${CalendarContract.Instances.SELF_ATTENDEE_STATUS} != ?) AND " +
            "((${CalendarContract.Instances.ALL_DAY} = 1 AND " +
            "${CalendarContract.Instances.BEGIN} < ? AND ${CalendarContract.Instances.END} > ?) OR " +
            "(${CalendarContract.Instances.ALL_DAY} = 0 AND " +
            "${CalendarContract.Instances.BEGIN} < ? AND ${CalendarContract.Instances.END} > ?))"
        val args = arrayOf(
            request.calendarId.toString(),
            CalendarContract.Events.STATUS_CANCELED.toString(),
            CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED.toString(),
            request.allDayEnd.toString(),
            request.allDayStart.toString(),
            request.end.toString(),
            request.start.toString(),
        )
        val cursor = activity.contentResolver.query(
            uri,
            projection,
            selection,
            args,
            "${CalendarContract.Instances.BEGIN} ASC, ${CalendarContract.Instances.EVENT_ID} ASC",
            signal,
        ) ?: throw CalendarFailure("query_failed", "The device calendar could not be read.")
        val events = mutableListOf<Map<String, Any?>>()
        cursor.use {
            while (it.moveToNext()) {
                signal.throwIfCanceled()
                val begin = it.getLong(4)
                val end = it.getLong(5)
                if (end <= begin) continue
                if (events.size >= MAX_EVENTS) {
                    throw CalendarFailure("too_many_events", "Select a shorter range with at most 500 events.")
                }
                events.add(
                    mapOf(
                        "id" to it.getLong(0).toString(),
                        "calendarId" to it.getLong(1).toString(),
                        "title" to (it.getString(2) ?: ""),
                        "description" to (it.getString(3) ?: ""),
                        "startMillis" to begin,
                        "endMillis" to end,
                        "allDay" to (it.getInt(6) != 0),
                    ),
                )
            }
        }
        return events
    }

    private fun eventRequest(call: MethodCall): EventRequest {
        val calendarId = (call.argument<Any?>("calendarId") as? String)?.toLongOrNull()
        val start = call.epoch("startMillis")
        val end = call.epoch("endMillis")
        val allDayStart = call.epoch("allDayStartMillis")
        val allDayEnd = call.epoch("allDayEndMillis")
        if (calendarId == null || calendarId < 0 || end <= start || end - start > MAX_RANGE ||
            allDayEnd <= allDayStart || allDayEnd - allDayStart > MAX_RANGE + DAY ||
            Math.floorMod(allDayStart, DAY) != 0L || Math.floorMod(allDayEnd, DAY) != 0L ||
            abs(start - allDayStart) > DAY || abs(end - allDayEnd) > DAY
        ) {
            throw CalendarFailure("invalid_arguments", "Select a calendar and a range of at most 93 days.")
        }
        return EventRequest(calendarId, start, end, allDayStart, allDayEnd)
    }

    private fun MethodCall.epoch(key: String): Long {
        val value = argument<Any?>(key)
        val epoch = when (value) {
            is Long -> value
            is Int -> value.toLong()
            else -> null
        }
        if (epoch == null || epoch < -MAX_EPOCH || epoch > MAX_EPOCH) {
            throw CalendarFailure("invalid_arguments", "Invalid calendar time range.")
        }
        return epoch
    }

    override fun close() {
        if (closed) return
        closed = true
        channel.setMethodCallHandler(null)
        permissionLauncher.unregister()
        permissionResult?.error("cancelled", "Calendar access was closed.", null)
        permissionResult = null
        pendingResults.forEach { it.error("cancelled", "Calendar access was closed.", null) }
        pendingResults.clear()
        synchronized(signals) {
            signals.forEach { it.cancel() }
            signals.clear()
        }
        executor.shutdownNow()
    }

    private data class EventRequest(
        val calendarId: Long,
        val start: Long,
        val end: Long,
        val allDayStart: Long,
        val allDayEnd: Long,
    )

    private class CalendarFailure(val code: String, override val message: String) : Exception(message)

    private companion object {
        const val MAX_EVENTS = 500
        const val DAY = 86_400_000L
        const val MAX_RANGE = 93L * DAY
        const val MAX_EPOCH = 8_640_000_000_000_000L
    }
}
