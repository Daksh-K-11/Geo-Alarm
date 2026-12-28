package com.geoalarm.nativeplugin.sleep

import java.text.Normalizer
import java.util.Calendar
import java.util.Locale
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
    /** ISO weekdays, 1 = Monday. Empty = every day. */
    val days: Set<Int> = emptySet(),
    /** Minutes of the day; both or neither. May run past midnight. */
    val from: Int? = null,
    val to: Int? = null,
    /** Quiet for this long after it rang. 0 = never quiet. */
    val gapMinutes: Int = 5,
) {
    /**
     * [ongoing]: progress bars, players, "running" notices. They are not news,
     * so they only count when the user asked for their words.
     */
    fun matches(title: String, text: String, ongoing: Boolean = false): Boolean {
        val head = plain(title)
        val all = plain("$title\n$text")
        if (except.any { it.isIn(all) }) return false
        return when (match) {
            ANY -> !ongoing
            TITLE -> words.any { it.isIn(head) }
            WORDS -> words.any { it.isIn(all) }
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

    private fun String.isIn(haystack: String): Boolean {
        val needle = plain(this)
        return needle.isNotEmpty() && needle in haystack
    }

    companion object {
        const val ANY = "any"
        const val TITLE = "title"
        const val WORDS = "words"

        private val accents = Regex("[\\u0300-\\u036f]")
        private val spaces = Regex("\\s+")

        /** Case, accents, letter variants and line breaks do not matter. */
        fun plain(s: String): String =
            Normalizer.normalize(s, Normalizer.Form.NFKD)
                .replace(accents, "")
                .lowercase(Locale.ROOT)
                .replace(spaces, " ")
                .trim()
    }
}

/**
 * Apps post the same notification again and again (to refresh it, or because
 * it was read elsewhere). Remembers a hash of the latest, in memory only.
 */
class RepeatGuard(private val limit: Int = 200) {
    private val seen = object : LinkedHashMap<String, Int>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Int>) =
            size > limit
    }

    fun isRepeat(key: String, title: String, text: String, at: Long): Boolean {
        val print = listOf(title, text, at).hashCode()
        return seen.put(key, print) == print
    }

    fun forget(key: String) {
        seen.remove(key)
    }
}
