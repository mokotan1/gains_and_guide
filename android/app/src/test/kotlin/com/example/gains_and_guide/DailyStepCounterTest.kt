package com.example.gains_and_guide

import java.time.LocalDate
import java.time.Duration
import java.time.ZoneId
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DailyStepCounterTest {
    private val today = LocalDate.of(2026, 12, 14)
    private val counter = DailyStepCounter().apply { startDay(today) }

    @Test fun notificationReadsAWholeLocalDayEvenAtLunch() {
        val now = ZonedDateTime.parse("2026-12-15T12:49:59+09:00[Asia/Seoul]")
        val (start, end) = stepDayBounds(now)
        assertEquals("2026-12-14T15:00:00Z", start.toString())
        assertEquals("2026-12-15T15:00:00Z", end.toString())
        val dst = LocalDate.of(2026, 3, 8).atTime(12, 0).atZone(ZoneId.of("America/New_York"))
        val (springStart, springEnd) = stepDayBounds(dst)
        assertEquals(23L, Duration.between(springStart, springEnd).toHours())
    }

    @Test fun samsungWinsOverBothSmallerAndLargerTotalsAndLiveSteps() {
        counter.sync(2000)
        counter.syncSamsung(5032, 100)
        assertEquals(5032L, counter.steps)
        counter.sensor(50000)
        counter.sensor(59000)
        counter.sync(6000)
        assertEquals(5032L, counter.steps)
        counter.syncSamsung(4900, 120)
        counter.syncSamsung(6000, 110)
        assertEquals(4900L, counter.steps)
        counter.syncSamsung(0, 130)
        assertEquals(0L, counter.steps)
        counter.syncSamsung(null, 140)
        assertEquals(11000L, counter.steps)
    }

    @Test fun samsungSurvivesRestartButNotMidnightAndAcceptsLegacySnapshots() {
        counter.restore("$today|42|7000|30000|2000", today, 42)
        assertEquals(7000L, counter.steps)
        counter.syncSamsung(5032, 123)
        val restored = DailyStepCounter()
        restored.restore(counter.snapshot(42), today, 43)
        restored.sync(8000)
        assertEquals(5032L, restored.steps)
        restored.startDay(today.plusDays(1))
        assertNull(restored.steps)
        assertNull(restored.samsung)
    }

    @Test fun overlappingBatchesDoNotDoubleCount() {
        counter.sync(2900)
        counter.sensor(40_500)
        counter.sensor(40_600)
        assertEquals(3000L, counter.steps)
        counter.sync(2950)
        assertEquals(3000L, counter.steps)
        counter.sync(3100)
        counter.sensor(40_700)
        assertEquals(3100L, counter.steps)
        counter.sync(2850)
        assertEquals(3100L, counter.steps)
    }

    @Test fun appUpdateWithDelayedHealthConnectRestoresToday() {
        counter.sync(2000)
        counter.sensor(30000)
        counter.sensor(33000)
        assertEquals(5000L, counter.steps)
        val restored = DailyStepCounter()
        restored.restore(counter.snapshot(42), today, 42)
        restored.sync(2000)
        assertEquals(5000L, restored.steps)
        restored.sensor(33050)
        assertEquals(5050L, restored.steps)
        restored.sync(5050)
        assertEquals(5050L, restored.steps)
    }

    @Test fun aggregateAloneSurvivesSmallerReadingButNeverCrossesMidnight() {
        counter.sync(5000)
        val snapshot = counter.snapshot(7)
        val restored = DailyStepCounter()
        restored.restore(snapshot, today, 7)
        restored.sync(2000)
        restored.sync(0)
        assertEquals(5000L, restored.steps)
        val next = DailyStepCounter()
        next.restore(snapshot, today.plusDays(1), 7)
        assertNull(next.steps)
        next.sync(20)
        assertEquals(20L, next.steps)
    }

    @Test fun lateBatchAfterRestartDoesNotReuseAlreadyCountedSteps() {
        counter.sync(2000)
        counter.sensor(8000)
        counter.sync(5000)
        val restored = DailyStepCounter()
        restored.restore(counter.snapshot(8), today, 8)
        restored.sensor(11000)
        assertEquals(5000L, restored.steps)
    }

    @Test fun rebootAndOptOutDiscardSensorBaselineButKeepToday() {
        counter.sync(5000)
        counter.sensor(500)
        val restored = DailyStepCounter()
        restored.restore(counter.snapshot(4), today, 5)
        restored.sensor(1200)
        assertEquals(5000L, restored.steps)
        restored.sensor(1234)
        assertEquals(5034L, restored.steps)
        restored.forgetSensor()
        restored.sensor(1400)
        assertEquals(5034L, restored.steps)
    }

    @Test fun previousDayAndBootTotalAreNotDailySteps() {
        counter.sensor(90_000)
        counter.sync(12_480)
        assertEquals(12_480L, counter.steps)
        counter.startDay(today.plusDays(1))
        assertNull(counter.steps)
        counter.sensor(90_040)
        counter.sync(0)
        counter.sensor(90_050)
        assertEquals(10L, counter.steps)
        counter.sensor(4)
        counter.sensor(5)
        assertEquals(11L, counter.steps)
    }
}
