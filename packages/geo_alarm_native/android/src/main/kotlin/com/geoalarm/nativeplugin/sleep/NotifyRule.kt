package com.geoalarm.nativeplugin.sleep

import java.util.Calendar
import java.util.TimeZone

/**
 * When a notification should set off an app alarm. Plain Kotlin on purpose:
 * see NotifyRuleTest.
 */
class NotifyRule(
    /** [ANY], [TITLE] (who or what it is from) or [WORDS] (anywhere in it). */
    val match: String,
    val words: List<String> = emptyList(),
    /** Stays silent if one of these is anywhere in the notification. */
    val except: List<String> = emptyList(),
    /** Stays silent if it is from one of these, whatever it says. */
    val exceptFrom: List<String> = emptyList(),
    /** ISO weekdays, 1 = Monday. Empty = every day. */
    val days: Set<Int> = emptySet(),
    /** Minutes of the day; both or neither. May run past midnight. */
    val from: Int? = null,
    val to: Int? = null,
    /** Quiet for this long after it rang. 0 = never quiet. */
    val gapMinutes: Int = 5,
    /** Calls and online meetings too, not only messages. */
    val calls: Boolean = false,
) {
    /**
     * [ongoing]: progress bars, players, "running" notices. They are not news,
     * so they only count when the user asked for their words. [call]: see
     * [CallSigns].
     */
    fun matches(
        title: String,
        text: String,
        ongoing: Boolean = false,
        call: Boolean = false,
    ): Boolean {
        if (call && !calls) return false
        val all = NotifyText("$title\n$text")
        if (except.any(all::hasPhrase)) return false
        val head = NotifyText(title)
        if (exceptFrom.any(head::hasName)) return false
        return when (match) {
            ANY -> call || !ongoing
            TITLE -> (call || !ongoing) && words.any(head::has)
            WORDS -> words.any(all::has)
            else -> false
        }
    }

    fun activeAt(now: Long, zone: TimeZone = TimeZone.getDefault()): Boolean {
        val c = Calendar.getInstance(zone).apply { timeInMillis = now }
        val minute = c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE)
        val start = from
        val end = to
        if (start != null && end != null && start != end) {
            if (start < end) {
                if (minute < start || minute >= end) return false
            } else if (minute < end) {
                // After midnight: still part of the evening before.
                c.add(Calendar.DAY_OF_MONTH, -1)
            } else if (minute < start) {
                return false
            }
        }
        // Calendar: Sunday = 1; ISO: Monday = 1.
        val day = (c.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1
        return days.isEmpty() || day in days
    }

    fun rested(lastRang: Long, now: Long): Boolean =
        // A clock set back must not silence it for hours.
        lastRang > now || now - lastRang >= gapMinutes * 60_000L

    companion object {
        const val ANY = "any"
        const val TITLE = "title"
        const val WORDS = "words"
    }
}
