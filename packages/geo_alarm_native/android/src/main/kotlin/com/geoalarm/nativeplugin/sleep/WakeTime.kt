package com.geoalarm.nativeplugin.sleep

import java.util.Calendar
import java.util.TimeZone

/**
 * When a wake alarm rings next. Pure Kotlin (no Android), so it is unit
 * tested on the JVM; `WakeAlarm.nextRing` in Dart follows the same rules.
 */
object WakeTime {

    /** Lets an alarm that is due but not yet delivered survive a re-schedule. */
    const val DUE_GRACE_MS = 2 * 60 * 1000L

    /**
     * First occurrence strictly after [after].
     *
     * [days] are ISO weekdays (1 = Monday .. 7 = Sunday); empty = next time
     * the clock shows [hour]:[minute]. [dateMillis] (naps) is an absolute
     * moment and wins over everything else.
     */
    fun next(
        hour: Int,
        minute: Int,
        days: Set<Int>,
        dateMillis: Long?,
        after: Long,
        zone: TimeZone = TimeZone.getDefault(),
    ): Long? {
        if (dateMillis != null) return if (dateMillis > after) dateMillis else null
        // 8 days: a weekly alarm whose time already passed today rings in 7.
        for (offset in 0..8) {
            val c = Calendar.getInstance(zone).apply {
                timeInMillis = after
                add(Calendar.DAY_OF_MONTH, offset)
                // A time skipped by daylight saving rolls forward (lenient).
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            if (c.timeInMillis <= after) continue
            if (days.isEmpty() || isoDay(c.get(Calendar.DAY_OF_WEEK)) in days) {
                return c.timeInMillis
            }
        }
        return null
    }

    /** The moment `yyyy-MM-dd` [hour]:[minute], if it is still ahead. */
    fun onDate(
        date: String,
        hour: Int,
        minute: Int,
        after: Long,
        zone: TimeZone = TimeZone.getDefault(),
    ): Long? {
        val parts = date.split('-').map { it.toIntOrNull() ?: return null }
        if (parts.size != 3) return null
        val at = Calendar.getInstance(zone).apply {
            clear()
            set(parts[0], parts[1] - 1, parts[2], hour, minute, 0)
        }.timeInMillis
        return at.takeIf { it > after }
    }

    /**
     * The point after which the next ring is searched.
     *
     * [handled] / [skipped]: occurrences already rung or skipped.
     * [scheduled]: what was last handed to AlarmManager. If it fell due a
     * moment ago but has not been handled, searching from "now" would jump to
     * tomorrow and cancel an alarm that is about to ring.
     */
    fun searchFrom(now: Long, handled: Long, skipped: Long, scheduled: Long?): Long {
        val done = maxOf(handled, skipped)
        if (scheduled != null && scheduled <= now &&
            now - scheduled < DUE_GRACE_MS && scheduled > done
        ) {
            return scheduled - 1
        }
        return maxOf(now, done)
    }

    /**
     * [moment] (rung or skipped up to here), or 0 if it is further ahead than
     * [reach] allows: the clock was wrong when it was noted and has been set
     * back since. Believing it would keep the alarm silent until then.
     */
    fun believable(moment: Long, now: Long, reach: Long): Long =
        if (moment > now + reach) 0 else moment

    /** Smart wake rings at most 45 minutes before the set time. */
    const val HANDLED_REACH_MS = 2 * 60 * 60 * 1000L

    /** A weekly alarm can be skipped a week ahead. */
    const val SKIP_REACH_MS = 9 * 24 * 60 * 60 * 1000L

    private fun isoDay(calendarDay: Int): Int =
        if (calendarDay == Calendar.SUNDAY) 7 else calendarDay - 1
}
