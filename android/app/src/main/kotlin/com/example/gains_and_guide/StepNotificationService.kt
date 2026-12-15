package com.example.gains_and_guide

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import java.text.NumberFormat
import java.time.ZonedDateTime
import java.util.Locale
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

class StepNotificationService : Service(), SensorEventListener {
    companion object {
        private const val CHANNEL = "daily_steps"
        private const val ID = 19041
        private const val STOP = "stop_steps"
        private const val GOAL = 10000
        private var running = false

        private fun prefs(context: Context) =
            context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)

        fun enabled(context: Context) = prefs(context).getBoolean("enabled", false)

        fun missingPermissions(context: Context) = buildList {
            if (Build.VERSION.SDK_INT >= 29) add(Manifest.permission.ACTIVITY_RECOGNITION)
            if (Build.VERSION.SDK_INT >= 33) add(Manifest.permission.POST_NOTIFICATIONS)
        }.filter { context.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
            .toTypedArray()

        fun permitted(context: Context): Boolean {
            val manager = context.getSystemService(NotificationManager::class.java)
            return missingPermissions(context).isEmpty() && manager.areNotificationsEnabled() &&
                manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
        }

        fun enable(context: Context): Boolean {
            prefs(context).edit().putBoolean("enabled", true).apply()
            return try {
                context.startForegroundService(Intent(context, StepNotificationService::class.java))
                true
            } catch (_: RuntimeException) {
                disable(context)
                false
            }
        }

        fun disable(context: Context) {
            prefs(context).edit().putBoolean("enabled", false).apply()
            context.stopService(Intent(context, StepNotificationService::class.java))
        }

        fun restore(context: Context) {
            if (!enabled(context)) return
            if (!permitted(context)) disable(context)
            else if (!running) enable(context)
        }
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val sensors by lazy { getSystemService(SensorManager::class.java) }
    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private val numbers = NumberFormat.getIntegerInstance(Locale.KOREA)
    private var lastShown: Long? = null
    private var readFailed = false

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP || !enabled(this) || !permitted(this)) {
            disable(this)
            stopSelf()
            return START_NOT_STICKY
        }
        if (running) return START_STICKY
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "오늘 걸음 수", NotificationManager.IMPORTANCE_LOW).apply {
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_SECRET
            },
        )
        TodaySteps.update(this)
        lastShown = TodaySteps.steps
        try {
            startForeground(ID, notification())
        } catch (_: RuntimeException) {
            disable(this)
            return START_NOT_STICKY
        }
        running = true
        TodaySteps.onChange = { publish(statusChanged = true) }
        sensors.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)?.let {
            sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        scope.launch {
            while (isActive) {
                if (!permitted(this@StepNotificationService)) {
                    disable(this@StepNotificationService)
                    break
                }
                val now = ZonedDateTime.now()
                TodaySteps.update(this@StepNotificationService)
                val (start, end) = stepDayBounds(now)
                val samsung = readStepTotal(this@StepNotificationService, start, end, samsungOnly = true)
                val fallback = if (samsung.count == null) {
                    readStepTotal(this@StepNotificationService, start, end, samsungOnly = false)
                } else null
                val failed = samsung.failed || fallback?.failed == true
                val statusChanged = failed != readFailed
                readFailed = failed
                TodaySteps.update(this@StepNotificationService, now.toLocalDate().toString(),
                    fallback?.count, samsungSteps = samsung.count,
                    through = if (samsung.failed) null else now.toInstant().toEpochMilli())
                publish(statusChanged)
                delay(60_000)
            }
        }
        return START_STICKY
    }

    override fun onSensorChanged(event: SensorEvent) {
        TodaySteps.update(this, sensor = event.values[0].toLong())
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun publish(statusChanged: Boolean = false) {
        if ((!statusChanged && lastShown == TodaySteps.steps) || !enabled(this)) return
        lastShown = TodaySteps.steps
        manager.notify(ID, notification())
    }

    private fun notification(): Notification {
        val open = PendingIntent.getActivity(this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 1,
            Intent(this, StepNotificationService::class.java).setAction(STOP),
            PendingIntent.FLAG_IMMUTABLE)
        val count = TodaySteps.steps
        val title = when {
            count != null -> "오늘 ${numbers.format(count)}보"
            readFailed -> "오늘 걸음 동기화 대기 중"
            else -> "오늘 걸음 확인 중"
        }
        val detail = when {
            readFailed -> "헬스 커넥트 연결을 확인해 주세요"
            count == null -> "헬스 커넥트와 걸음 센서를 확인하고 있어요"
            count >= GOAL -> "10,000보 목표 달성"
            else -> "10,000보까지 ${numbers.format(GOAL - count)}보"
        }
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_steps)
            .setContentTitle(title)
            .setContentText(if (TodaySteps.samsung != null) "삼성 헬스 · $detail" else detail)
            .setProgress(GOAL, count?.coerceIn(0L, GOAL.toLong())?.toInt() ?: 0, false)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "걸음 알림 끄기", stop).build())
            .setVisibility(Notification.VISIBILITY_SECRET)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .build()
    }

    override fun onDestroy() {
        TodaySteps.onChange = null
        if (running && !enabled(this)) TodaySteps.update(this, disconnect = true)
        running = false
        scope.cancel()
        sensors.unregisterListener(this)
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
