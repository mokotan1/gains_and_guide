package com.example.gains_and_guide

import android.annotation.SuppressLint
import android.app.*
import android.content.Context
import android.content.Intent
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock.elapsedRealtime
import android.util.AtomicFile
import android.util.Log
import java.io.*
import java.util.Locale
import java.util.concurrent.Executors
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

// Only this app process owns the run. Reattaching a Flutter engine never starts GPS.
internal object RunGpsSession {
    private val io = Executors.newSingleThreadExecutor().asCoroutineDispatcher()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val commands = Mutex()
    private var loaded = false
    private var track: RunGpsTrack? = null
    private var service: RunGpsService? = null
    private var startup: CompletableDeferred<Boolean>? = null

    private fun file(context: Context) = AtomicFile(File(context.noBackupFilesDir, "run-gps-v1"))

    fun checkpoint(context: Context): Deferred<Boolean> {
        val target = file(context)
        val encode = track?.checkpoint(elapsedRealtime(), System.currentTimeMillis())
        return scope.async(io) {
            try {
                if (encode == null) {
                    target.delete()
                    return@async !target.baseFile.exists()
                }
                val stream = target.startWrite()
                try {
                    val out = DataOutputStream(BufferedOutputStream(stream))
                    encode(out)
                    out.flush()
                    target.finishWrite(stream)
                } catch (e: Exception) {
                    target.failWrite(stream)
                    throw e
                }
                true
            } catch (_: IOException) {
                Log.w("RunGps", "Could not persist run")
                false
            }
        }
    }

    fun attach(instance: RunGpsService): RunGpsTrack? {
        if (startup == null) return null
        service = instance
        return track
    }

    fun started(success: Boolean) {
        startup?.complete(success)
    }

    fun detach(instance: RunGpsService) {
        if (service !== instance) return
        service = null
        track?.transition("interrupted", elapsedRealtime(), System.currentTimeMillis())
        checkpoint(instance)
    }

    private fun abortTracking(method: String) {
        service?.stopTracking()
        service = null
        if (method == "start") track = null
        else track?.transition("interrupted", elapsedRealtime(), System.currentTimeMillis())
    }

    fun execute(context: Context, method: String, id: String?, autoPause: Boolean, metadataOnly: Boolean,
                success: (Any?) -> Unit, error: (String, String) -> Unit) {
        scope.launch {
            commands.withLock {
                try {
                    if (!loaded) {
                        track = withContext(io) {
                            try {
                                file(context).openRead().buffered().use {
                                    RunGpsTrack.restore(DataInputStream(it))
                                }
                            } catch (_: FileNotFoundException) { null }
                        }
                        loaded = true
                    }
                    val current = track
                    if ((method == "start" && current != null) ||
                        (method != "start" && id != null && current != null && current.id != id)) {
                        return@withLock error("busy", "다른 러닝 기록이 남아 있어요.")
                    }
                    val now = elapsedRealtime()
                    val wall = System.currentTimeMillis()
                    when (method) {
                        "status" -> if (metadataOnly) return@withLock success(current?.let { mapOf("id" to it.id) })
                        "finish", "clear" -> {
                            current?.transition("finished", now, wall)
                            service?.stopTracking()
                            service = null
                            if (method == "clear") track = null
                        }
                        "pause" -> if (service != null) {
                            current?.transition("paused", now, wall)
                            service?.listen(false)
                        }
                        "start", "resume" -> {
                            if (method == "start") {
                                track = RunGpsTrack(requireNotNull(id), autoPause, wall, now)
                            } else if (current == null || current.state == "finished") {
                                return@withLock success(current?.snapshot(now))
                            } else {
                                current.transition("running", now, wall)
                            }
                            val active = service
                            if (active != null) {
                                active.listen(true)
                            } else {
                                val ready = CompletableDeferred<Boolean>()
                                startup = ready
                                try {
                                    context.startForegroundService(Intent(context, RunGpsService::class.java))
                                    check(withTimeoutOrNull(8000) { ready.await() } == true)
                                } finally {
                                    startup = null
                                }
                            }
                        }
                    }
                    if (method != "status" && !checkpoint(context).await()) {
                        if (method == "start" || method == "resume") abortTracking(method)
                        if (method == "clear") track = current
                        return@withLock error("storage", "러닝 기록을 보관할 저장 공간을 확인해 주세요.")
                    }
                    success(track?.snapshot(elapsedRealtime()))
                } catch (_: Exception) {
                    if (method == "start" || method == "resume") {
                        abortTracking(method)
                        if (loaded) checkpoint(context)
                    }
                    error("unavailable", "러닝 추적을 시작하거나 기록을 읽을 수 없어요.")
                }
            }
        }
    }
}

class RunGpsService : Service(), LocationListener {
    private val manager by lazy { getSystemService(LocationManager::class.java) }
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var track: RunGpsTrack
    private var listening = false
    private val refresh = object : Runnable {
        override fun run() {
            RunGpsSession.checkpoint(this@RunGpsService)
            notifications.notify(ID, notification())
            handler.postDelayed(this, 10000L)
        }
    }

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val session = RunGpsSession.attach(this)
        if (session == null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        track = session
        try {
            notifications.createNotificationChannel(NotificationChannel(
                CHANNEL, "실외 러닝", NotificationManager.IMPORTANCE_LOW))
            startForeground(ID, notification())
            listen(true)
            handler.postDelayed(refresh, 10000L)
            RunGpsSession.started(true)
        } catch (_: RuntimeException) {
            RunGpsSession.started(false)
            stopTracking()
        }
        // An explicit foreground resume is required after interruption.
        return START_NOT_STICKY
    }

    @SuppressLint("MissingPermission")
    internal fun listen(enabled: Boolean) {
        if (enabled && !listening) {
            check(manager.isProviderEnabled(LocationManager.GPS_PROVIDER))
            manager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 0f, this,
                Looper.getMainLooper())
            listening = true
        } else if (!enabled && listening) {
            runCatching { manager.removeUpdates(this) }
            listening = false
        }
        notifications.notify(ID, notification())
    }

    private fun notification(): Notification {
        val open = PendingIntent.getActivity(this, ID,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE)
        val title = when (track.state) {
            "paused" -> "러닝 일시정지"
            "autoPaused" -> "러닝 자동 일시정지"
            else -> "실외 러닝 기록 중"
        }
        val seconds = track.seconds(elapsedRealtime())
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_steps)
            .setContentTitle(title)
            .setContentText(String.format(Locale.KOREA, "%.2f km · %d분 %02d초",
                track.distance / 1000, seconds / 60, seconds % 60))
            .setVisibility(Notification.VISIBILITY_SECRET)
            .setContentIntent(open)
            .setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false).build()
    }

    override fun onLocationChanged(location: Location) {
        if (!listening || !location.hasAccuracy()) return
        val state = track.state
        track.accept(RunFix(
            location.latitude, location.longitude, location.elapsedRealtimeNanos / 1_000_000,
            location.accuracy.toDouble(),
            location.speed.toDouble().takeIf { location.hasSpeed() &&
                (!location.hasSpeedAccuracy() || location.speedAccuracyMetersPerSecond <= 1.5f) },
            location.altitude.takeIf { location.hasAltitude() &&
                (!location.hasVerticalAccuracy() || location.verticalAccuracyMeters <= 15f) },
        ), elapsedRealtime())
        if (state != track.state) {
            RunGpsSession.checkpoint(this)
            notifications.notify(ID, notification())
        }
    }

    override fun onProviderDisabled(provider: String) {
        if (listening) {
            RunGpsSession.detach(this)
            stopTracking()
        }
    }
    override fun onProviderEnabled(provider: String) = Unit
    @Deprecated("Required on Android 8–10")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit

    private fun release() {
        handler.removeCallbacks(refresh)
        if (listening) runCatching { manager.removeUpdates(this) }
        listening = false
    }

    internal fun stopTracking() {
        release()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        release()
        RunGpsSession.detach(this)
        super.onDestroy()
    }

    private companion object {
        const val CHANNEL = "run_gps"
        const val ID = 40721
    }
}
