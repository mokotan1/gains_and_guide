package com.example.gains_and_guide

import android.content.Context
import android.provider.Settings
import android.util.AtomicFile
import java.io.File
import java.io.IOException
import java.time.LocalDate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch

/** The Flutter bridge and the foreground service both run on the main thread. */
internal object TodaySteps {
    private val counter = DailyStepCounter()
    private val writes = Channel<String>(Channel.CONFLATED)
    private var initialized = false
    private var boot = -1
    private var saved: String? = null
    var onChange: (() -> Unit)? = null
    var onDisplay: (() -> Unit)? = null
    val steps: Long? get() = counter.steps
    val samsung: Long? get() = counter.samsung
    fun display() = mapOf("date" to counter.day?.toString(), "steps" to steps, "samsung" to samsung)

    private fun initialize(context: Context, today: LocalDate) {
        val file = AtomicFile(File(context.noBackupFilesDir, "today_steps_v1"))
        boot = runCatching {
            Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1)
        }.getOrDefault(-1)
        saved = runCatching { file.readFully().decodeToString() }.getOrNull()
        counter.restore(saved, today, boot)
        if (!StepNotificationService.enabled(context)) counter.forgetSensor()
        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            for (snapshot in writes) {
                try {
                    val stream = file.startWrite()
                    try {
                        stream.write(snapshot.encodeToByteArray())
                        file.finishWrite(stream)
                    } catch (_: IOException) {
                        file.failWrite(stream)
                    }
                } catch (_: IOException) {
                    // A storage failure must not stop the live pedometer.
                }
            }
        }
        initialized = true
    }

    fun update(context: Context, date: String? = null, aggregate: Long? = null,
               sensor: Long? = null, disconnect: Boolean = false,
               samsungSteps: Long? = null, through: Long? = null): Long? {
        val today = LocalDate.now()
        val previous = steps
        val previousSamsung = samsung
        val previousDay = counter.day
        if (!initialized) initialize(context, today)
        counter.startDay(today)
        val current = date == null || date == today.toString()
        if (current && aggregate != null) counter.sync(aggregate)
        if (current && through != null) counter.syncSamsung(samsungSteps, through)
        if (sensor != null) counter.sensor(sensor)
        if (disconnect) counter.forgetSensor()
        val snapshot = counter.snapshot(boot)
        if (snapshot != saved) {
            saved = snapshot
            writes.trySend(snapshot)
        }
        if (previous != steps || previousSamsung != samsung || previousDay != counter.day) {
            onChange?.invoke()
            onDisplay?.invoke()
        }
        return if (current) steps else null
    }
}
