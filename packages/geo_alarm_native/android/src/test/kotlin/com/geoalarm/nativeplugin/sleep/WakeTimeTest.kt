package com.geoalarm.nativeplugin.sleep

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone

class WakeTimeTest {
    private val utc = TimeZone.getTimeZone("UTC")

    private fun at(y: Int, mo: Int, d: Int, h: Int, mi: Int, zone: TimeZone = utc): Long =
        Calendar.getInstance(zone).apply {
            clear()
            set(y, mo - 1, d, h, mi, 0)
        }.timeInMillis

    private fun next(h: Int, m: Int, days: Set<Int>, after: Long, zone: TimeZone = utc) =
        WakeTime.next(h, m, days, null, after, zone)

    // 2026-12-24 is a Thursday.
    @Test fun onceIsTodayOrTomorrow() {
        val now = at(2026, 12, 24, 6, 0)
        assertEquals(at(2026, 12, 24, 7, 0), next(7, 0, emptySet(), now))
        assertEquals(at(2026, 12, 25, 5, 30), next(5, 30, emptySet(), now))
        // Exactly now is not "next".
        assertEquals(at(2026, 12, 25, 6, 0), next(6, 0, emptySet(), now))
    }

    @Test fun repeatsOnChosenDays() {
        val now = at(2026, 12, 24, 8, 0)
        assertEquals(at(2026, 12, 25, 7, 0), next(7, 0, setOf(1, 2, 3, 4, 5), now))
        assertEquals(at(2026, 12, 27, 7, 0), next(7, 0, setOf(7), now))
        // Same weekday, time already passed: a full week later.
        assertEquals(at(2026, 12, 31, 7, 0), next(7, 0, setOf(4), now))
    }

    @Test fun daylightSaving() {
        val berlin = TimeZone.getTimeZone("Europe/Berlin")
        // Clocks jump 02:00 -> 03:00 on 2026-03-29; 07:00 stays 07:00.
        assertEquals(
            at(2026, 3, 29, 7, 0, berlin),
            next(7, 0, emptySet(), at(2026, 3, 28, 22, 0, berlin), berlin),
        )
        // 02:30 does not exist that night: it still rings, at 03:30.
        assertEquals(
            at(2026, 3, 29, 3, 30, berlin),
            next(2, 30, emptySet(), at(2026, 3, 28, 22, 0, berlin), berlin),
        )
    }

    @Test fun oneDate() {
        val now = at(2026, 12, 24, 6, 0)
        assertEquals(at(2026, 12, 31, 7, 5), WakeTime.onDate("2026-12-31", 7, 5, now, utc))
        // The minute itself, and anything before it, has passed.
        assertNull(WakeTime.onDate("2026-12-24", 6, 0, now, utc))
        assertNull(WakeTime.onDate("2026-12-23", 23, 0, now, utc))
        for (bad in listOf("", "tomorrow", "2026-12")) {
            assertNull(WakeTime.onDate(bad, 7, 0, now, utc))
        }
        // It is a local date: the same day wherever the phone travels.
        val tokyo = TimeZone.getTimeZone("Asia/Tokyo")
        assertEquals(
            at(2026, 12, 31, 7, 5, tokyo), WakeTime.onDate("2026-12-31", 7, 5, now, tokyo),
        )
    }

    @Test fun clockSetForwardAndBackDoesNotSilenceAnAlarm() {
        val now = at(2026, 12, 25, 6, 0)
        val reach = WakeTime.HANDLED_REACH_MS
        assertEquals(0L, WakeTime.believable(at(2027, 6, 1, 7, 0), now, reach))
        // Rung a little early by smart wake: that one is real.
        val early = at(2026, 12, 25, 6, 45)
        assertEquals(early, WakeTime.believable(early, now, reach))
        assertEquals(5L, WakeTime.believable(5, now, reach))
        val nextWeek = at(2027, 1, 1, 7, 0)
        assertEquals(nextWeek, WakeTime.believable(nextWeek, now, WakeTime.SKIP_REACH_MS))
    }

    @Test fun napIsAbsolute() {
        assertEquals(500L, WakeTime.next(0, 0, emptySet(), 500, 400, utc))
        assertNull(WakeTime.next(0, 0, emptySet(), 500, 500, utc))
    }

    @Test fun dueButUndeliveredAlarmIsNotSkipped() {
        val due = at(2026, 12, 24, 7, 0)
        val now = due + 5_000
        val from = WakeTime.searchFrom(now, handled = 0, skipped = 0, scheduled = due)
        assertEquals(due, next(7, 0, emptySet(), from))
        // Once handled it moves on.
        val after = WakeTime.searchFrom(now, handled = due, skipped = 0, scheduled = due)
        assertEquals(at(2026, 12, 25, 7, 0), next(7, 0, emptySet(), after))
    }

    @Test fun earlyRingAndSkipConsumeTheOccurrence() {
        val due = at(2026, 12, 25, 7, 0)
        val now = at(2026, 12, 25, 6, 40)
        val rung = WakeTime.searchFrom(now, handled = due, skipped = 0, scheduled = null)
        assertEquals(at(2026, 12, 28, 7, 0), next(7, 0, setOf(1, 2, 3, 4, 5), rung))
        val skipped = WakeTime.searchFrom(now, handled = 0, skipped = due, scheduled = due)
        assertEquals(at(2026, 12, 28, 7, 0), next(7, 0, setOf(1, 2, 3, 4, 5), skipped))
    }
}
