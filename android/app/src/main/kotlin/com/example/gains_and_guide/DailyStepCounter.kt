package com.example.gains_and_guide

import java.time.LocalDate

/** Health Connect and the phone count the same steps. Never add their totals. */
internal class DailyStepCounter {
    var day: LocalDate? = null
        private set
    var samsung: Long? = null
        private set
    private var samsungThrough = 0L
    private val fallback: Long?
        get() = phoneEstimate?.let { maxOf(it, peakAggregate ?: 0L) } ?: peakAggregate
    val steps: Long? get() = samsung ?: fallback
    private var phoneEstimate: Long? = null
    private var lastSensor: Long? = null
    private var peakAggregate: Long? = null

    fun startDay(date: LocalDate) {
        if (day == date) return
        day = date
        samsung = null
        samsungThrough = 0L
        phoneEstimate = null
        lastSensor = null
        peakAggregate = null
    }

    fun sensor(totalSinceBoot: Long) {
        if (totalSinceBoot < 0) return
        val previous = lastSensor
        lastSensor = totalSinceBoot
        if (previous == null || totalSinceBoot < previous) {
            phoneEstimate = fallback
            return
        }
        phoneEstimate = (phoneEstimate ?: peakAggregate ?: 0L) + (totalSinceBoot - previous)
    }

    // Only completed queries reach here. An older notification poll must not
    // replace a newer diary reading. Samsung corrections can go down, even to 0.
    fun syncSamsung(count: Long?, through: Long) {
        if (through < samsungThrough || (count != null && count < 0L)) return
        samsungThrough = through
        samsung = count
    }

    fun sync(aggregate: Long) {
        // Keep the sensor's anchor independent: a batch may arrive after
        // Health Connect has already counted the very same steps.
        if (aggregate < 0) return
        if (peakAggregate == null) phoneEstimate = maxOf(phoneEstimate ?: 0L, aggregate)
        peakAggregate = maxOf(peakAggregate ?: 0L, aggregate)
    }

    fun forgetSensor() {
        lastSensor = null
    }

    // Keep both anchors, not just the displayed maximum. Re-anchoring the
    // sensor to the maximum after every restart can double count a late batch.
    fun snapshot(boot: Int): String =
        listOf(day, boot, phoneEstimate, lastSensor, peakAggregate, samsung, samsungThrough)
            .joinToString("|")

    fun restore(snapshot: String?, date: LocalDate, boot: Int) {
        startDay(date)
        val parts = snapshot?.split('|') ?: return
        if (parts.size !in setOf(5, 7) || parts[0] != date.toString()) return
        fun count(index: Int) = parts[index].toLongOrNull()?.takeIf { it >= 0L }
        phoneEstimate = count(2)
        peakAggregate = count(4)
        lastSensor = if (boot >= 0 && parts[1].toIntOrNull() == boot) count(3) else null
        if (parts.size == 7) {
            samsung = count(5)
            samsungThrough = count(6) ?: 0L
        }
    }
}
