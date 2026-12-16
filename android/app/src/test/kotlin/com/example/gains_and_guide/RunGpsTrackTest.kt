package com.example.gains_and_guide

import java.io.*
import org.junit.Assert.*
import org.junit.Test

class RunGpsTrackTest {
    private val run = RunGpsTrack("one", false, 1_000_000L, 0L)
    private fun fix(seconds: Int, meters: Double, speed: Double? = null, accuracy: Double = 4.0) =
        RunFix(meters / 111195, 0.0, seconds * 1000L, accuracy, speed, 13.5)

    private fun RunGpsTrack.add(seconds: Int, meters: Double, speed: Double? = null) =
        accept(fix(seconds, meters, speed), seconds * 1000L)

    @Test fun staleInaccurateAndImpossibleJumpsDoNotIncreaseDistance() {
        run.add(0, 0.0)
        run.add(5, 15.0)
        run.add(6, 200.0)
        run.accept(fix(7, 20.0, accuracy = 60.0), 7000L)
        run.accept(fix(8, 22.0), 14000L)
        run.add(4, 10.0)
        assertEquals(15.0, run.distance, 0.1)
        assertNull(run.snapshot(16000L)["accuracy"])
        run.add(32, 85.0)
        run.add(35, 94.0)
        assertEquals(24.0, run.distance, 0.1)
        val points = run.snapshot(35000L)["points"] as List<*>
        assertEquals(true, (points[2] as Map<*, *>)["breakBefore"])
    }

    @Test fun pauseExcludesTimeAndDoesNotBridgeCoordinates() {
        run.add(0, 0.0)
        run.add(5, 15.0)
        run.transition("paused", 5000L, 1005000L)
        run.add(8, 80.0)
        run.transition("running", 10000L, 1010000L)
        run.add(11, 120.0)
        run.add(15, 130.0)
        run.transition("finished", 15000L, 1015000L)
        run.transition("running", 21000L, 1021000L)
        assertEquals(10, run.seconds(32000L))
        assertEquals(25.0, run.distance, 0.1)
    }

    @Test fun autoPausesOnlyOnStationaryFixesAndResumesOnMotion() {
        val auto = RunGpsTrack("two", true, 0L, 0L)
        auto.add(0, 0.0)
        auto.add(3, 10.0, 3.0)
        for (i in 4..16) auto.add(i, 10.0 + i % 2, 0.1)
        assertEquals("autoPaused", auto.state)
        assertEquals(12, auto.seconds(16000))
        auto.add(17, 13.0, 2.5)
        assertEquals("running", auto.state)
        auto.add(20, 20.0, 2.5)
        assertEquals(17.0, auto.distance, 0.1)
        assertEquals(15, auto.seconds(20000))
    }

    @Test fun recoveryFreezesClockAndRetainsFinishedStateAndRoute() {
        run.add(0, 0.0)
        run.add(3, 10.0)
        fun reload(): RunGpsTrack {
            val bytes = ByteArrayOutputStream()
            run.checkpoint(6000L, 1006000L)(DataOutputStream(bytes))
            return RunGpsTrack.restore(DataInputStream(bytes.toByteArray().inputStream()))
        }
        val restored = reload()
        assertEquals("interrupted", restored.state)
        assertEquals(6, restored.seconds(120000))
        assertEquals(run.snapshot(6000)["points"], restored.snapshot(120000)["points"])
        restored.transition("finished", 120000L, 1120000L)
        assertEquals(1006000L, restored.snapshot(120000)["endedAt"])
        run.transition("finished", 5000L, 1005000L)
        assertEquals("finished", reload().state)
        assertEquals(1005000L, reload().snapshot(120000)["endedAt"])
    }
}
