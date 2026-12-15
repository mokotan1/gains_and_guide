package com.example.gains_and_guide

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.metadata.DataOrigin
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.time.TimeRangeFilter
import java.time.Instant
import java.time.ZonedDateTime
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull

/** A missing record is different from a timeout and from a recorded zero. */
internal data class StepRead(val count: Long?, val failed: Boolean = false)

// Samsung updates a record spanning the whole day. Ending at "now" can
// prorate its already accumulated count. Use local calendar boundaries.
internal fun stepDayBounds(now: ZonedDateTime): Pair<Instant, Instant> {
    val day = now.toLocalDate()
    return day.atStartOfDay(now.zone).toInstant() to
        day.plusDays(1).atStartOfDay(now.zone).toInstant()
}

internal suspend fun readStepTotal(
    context: Context, start: Instant, end: Instant, samsungOnly: Boolean,
): StepRead {
    if (!start.isBefore(end)) return StepRead(null)
    return try {
        withTimeoutOrNull(15_000) {
            val response = HealthConnectClient.getOrCreate(context).aggregate(AggregateRequest(
                metrics = setOf(StepsRecord.COUNT_TOTAL),
                timeRangeFilter = TimeRangeFilter.between(start, end),
                dataOriginFilter = if (samsungOnly) {
                    setOf(DataOrigin("com.sec.android.app.shealth"))
                } else emptySet(),
            ))
            StepRead(response[StepsRecord.COUNT_TOTAL])
        } ?: StepRead(null, failed = true)
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        StepRead(null, failed = true)
    }
}
