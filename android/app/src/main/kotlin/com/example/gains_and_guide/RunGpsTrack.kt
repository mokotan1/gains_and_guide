package com.example.gains_and_guide

import java.io.DataInputStream
import java.io.DataOutputStream
import kotlin.math.*

internal data class RunFix(
    val lat: Double, val lng: Double, val at: Long, val accuracy: Double,
    val speedMps: Double? = null, val altitude: Double? = null,
) {
    fun distanceTo(other: RunFix): Double {
        val a = sin(Math.toRadians(other.lat - lat) / 2).pow(2) +
            cos(Math.toRadians(lat)) * cos(Math.toRadians(other.lat)) *
            sin(Math.toRadians(other.lng - lng) / 2).pow(2)
        return 12_742_000 * asin(sqrt(a.coerceIn(0.0, 1.0)))
    }
}

internal data class RunPoint(
    val lat: Double, val lng: Double, val seconds: Int,
    val metres: Double, val altitude: Double?, val breakBefore: Boolean,
) {
    fun asMap() = mapOf(
        "lat" to lat, "lng" to lng, "seconds" to seconds, "metres" to metres,
        "altitude" to altitude, "breakBefore" to breakBefore,
    )
}

// Monotonic times are in milliseconds. Only active duration survives a reboot.
internal class RunGpsTrack(
    val id: String, val autoPause: Boolean, val startedAt: Long, startTick: Long,
) {
    var state = "running"
        private set
    var distance = 0.0
        private set
    private var activeMillis = 0L
    private var runningSince = startTick
    private var stoppedAt: Long? = null
    private var previous: RunFix? = null
    private var latest: RunFix? = null
    private var stationarySince: Long? = null
    private var speed = 0.0
    private val points = mutableListOf<RunPoint>()

    private fun elapsed(now: Long) = activeMillis +
        if (state == "running") (now - runningSince).coerceAtLeast(0L) else 0L

    fun seconds(now: Long) = (elapsed(now) / 1000).toInt()

    fun transition(next: String, now: Long, wall: Long) {
        if (state == next || state == "finished") return
        activeMillis = elapsed(now)
        runningSince = now
        state = next
        stoppedAt = if (next == "finished" || next == "interrupted") stoppedAt ?: wall else null
        stationarySince = null
        speed = 0.0
        if (next != "autoPaused") {
            previous = null
            latest = null
        }
    }

    fun accept(fix: RunFix, now: Long) {
        if (state != "running" && state != "autoPaused") return
        val last = latest
        if (now - fix.at !in 0L..5000L || fix.at < runningSince ||
            (last != null && fix.at <= last.at) ||
            fix.lat !in -90.0..90.0 || fix.lng !in -180.0..180.0 ||
            fix.accuracy !in 0.1..25.0 || (fix.speedMps ?: 0.0) !in 0.0..12.0) return

        // Do not draw a straight line across pauses, tunnels or a lost signal.
        val anchor = previous?.takeIf { last != null && fix.at - last.at <= 15000L }
        val delta = anchor?.distanceTo(fix) ?: 0.0
        val dt = if (anchor != null) (fix.at - anchor.at) / 1000.0 else 0.0
        if (anchor != null && delta > 12 * dt + max(4.0, fix.accuracy)) return
        latest = fix
        if (state == "autoPaused") {
            if (anchor == null) previous = fix
            val moving = fix.speedMps?.let { it >= 1.0 }
                ?: (delta >= max(8.0, fix.accuracy))
            if (!moving) return
            transition("running", fix.at, 0L)
            latest = fix
        } else if (anchor != null) {
            val threshold = max(3.0, min(8.0, fix.accuracy * 0.6))
            val still = fix.speedMps?.let { it < 0.55 } ?: (delta < threshold)
            if (still) {
                speed = 0.0
                val since = stationarySince ?: fix.at
                stationarySince = since
                if (autoPause && fix.at - since >= 8000) {
                    transition("autoPaused", fix.at, 0L)
                    previous = fix
                } else if (fix.speedMps != null) {
                    previous = fix
                }
                return
            }
            stationarySince = null
            speed = (fix.speedMps ?: delta / dt).coerceAtMost(12.0) * 3.6
            if (delta < threshold || dt < 2.0 || delta / dt > 12.0) return
            distance += delta
        } else {
            stationarySince = null
            speed = 0.0
        }
        points.add(RunPoint(fix.lat, fix.lng, seconds(fix.at), distance,
            fix.altitude?.takeIf { it.isFinite() }, anchor == null || previous == null))
        previous = fix
    }

    fun snapshot(now: Long): Map<String, Any?> {
        val recent = latest?.takeIf { now - it.at <= 10000L }
        return mapOf(
            "id" to id, "state" to state, "autoPause" to autoPause, "startedAt" to startedAt,
            "endedAt" to stoppedAt, "seconds" to seconds(now), "distance" to distance,
            "speed" to if (recent != null) speed else 0.0, "accuracy" to recent?.accuracy,
            "points" to points.map { it.asMap() },
        )
    }

    // Capture immutable values on the service thread. Encode and flush on the IO thread.
    fun checkpoint(now: Long, wall: Long): (DataOutputStream) -> Unit {
        val total = elapsed(now)
        val through = stoppedAt ?: wall
        val finished = state == "finished"
        val savedPoints = points.toList()
        return { out ->
            out.writeUTF(id)
            out.writeBoolean(autoPause)
            out.writeLong(startedAt)
            out.writeLong(through)
            out.writeBoolean(finished)
            out.writeLong(total)
            out.writeInt(savedPoints.size)
            for (p in savedPoints) {
                out.writeDouble(p.lat)
                out.writeDouble(p.lng)
                out.writeInt(p.seconds)
                out.writeDouble(p.metres)
                out.writeDouble(p.altitude ?: Double.NaN)
                out.writeBoolean(p.breakBefore)
            }
        }
    }

    companion object {
        fun restore(input: DataInputStream): RunGpsTrack {
            val track = RunGpsTrack(input.readUTF(), input.readBoolean(), input.readLong(), 0L)
            track.stoppedAt = input.readLong()
            track.state = if (input.readBoolean()) "finished" else "interrupted"
            track.activeMillis = input.readLong()
            val count = input.readInt()
            require(count in 0..500000)
            repeat(count) {
                track.points.add(RunPoint(input.readDouble(), input.readDouble(), input.readInt(),
                    input.readDouble(), input.readDouble().takeIf { it.isFinite() }, input.readBoolean()))
            }
            track.distance = track.points.lastOrNull()?.metres ?: 0.0
            return track
        }
    }
}
