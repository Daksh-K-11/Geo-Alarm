package com.geoalarm.nativeplugin.sleep

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone

class NotifyRuleTest {
    private val utc = TimeZone.getTimeZone("UTC")

    /** 2026-12-24 is a Thursday. */
    private fun at(day: Int, hour: Int, minute: Int = 0) = Calendar.getInstance(utc).apply {
        clear()
        set(2026, 11, day, hour, minute, 0)
    }.timeInMillis

    @Test fun anyNotification() {
        val any = NotifyRule(NotifyRule.ANY)
        assertTrue(any.matches("Mum", "Call me"))
        assertTrue(any.matches("", ""))
        // A download bar or a music player is not news.
        assertFalse(any.matches("Downloading", "34 %", ongoing = true))
    }

    @Test fun fromSomebody() {
        val mum = NotifyRule(NotifyRule.TITLE, words = listOf("Mum", "Dr. Rao"))
        assertTrue(mum.matches("mum (2 messages)", "hi"))
        assertTrue(mum.matches("DR. RAO", "Your report"))
        // Only mentioned, not from her.
        assertFalse(mum.matches("Ana", "Mum says hi"))
    }

    @Test fun words() {
        val rule = NotifyRule(NotifyRule.WORDS, words = listOf("server down", "café"))
        assertTrue(rule.matches("Alert", "SERVER\n  DOWN in Mumbai"))
        assertTrue(rule.matches("Cafe Coffee Day", ""))
        assertFalse(rule.matches("Alert", "server is up"))
        // Asked for by its words, so a live notification counts.
        assertTrue(rule.matches("Alert", "server down", ongoing = true))
    }

    @Test fun otherScripts() {
        val rule = NotifyRule(NotifyRule.WORDS, words = listOf("की"))
        assertTrue(rule.matches("", "राम की किताब"))
        // Vowel signs are letters, not accents.
        assertFalse(rule.matches("", "राम को"))
    }

    @Test fun exceptions() {
        val rule = NotifyRule(NotifyRule.ANY, except = listOf("typing", ""))
        assertFalse(rule.matches("Ana", "is typing…"))
        // An empty word is in every text; it must not silence everything.
        assertTrue(rule.matches("Ana", "hello"))
    }

    @Test fun nothingToLookForNeverMatches() {
        assertFalse(NotifyRule(NotifyRule.WORDS).matches("a", "b"))
        assertFalse(NotifyRule(NotifyRule.WORDS, listOf("", " ")).matches("a", "b"))
        assertFalse(NotifyRule("").matches("a", "b"))
    }

    @Test fun daysAndHours() {
        val office = NotifyRule(NotifyRule.ANY, days = setOf(1, 2, 3, 4, 5), from = 9 * 60, to = 17 * 60)
        assertTrue(office.activeAt(at(24, 9), utc))
        assertTrue(office.activeAt(at(24, 16, 59), utc))
        assertFalse(office.activeAt(at(24, 17), utc))
        assertFalse(office.activeAt(at(24, 8, 59), utc))
        assertFalse(office.activeAt(at(26, 12), utc)) // Saturday
        assertTrue(NotifyRule(NotifyRule.ANY).activeAt(at(27, 3), utc))
    }

    @Test fun overMidnightBelongsToTheEvening() {
        val friday = NotifyRule(NotifyRule.ANY, days = setOf(5), from = 22 * 60, to = 6 * 60)
        assertTrue(friday.activeAt(at(25, 23), utc))
        assertTrue(friday.activeAt(at(26, 5, 59), utc))
        assertFalse(friday.activeAt(at(26, 6), utc))
        assertFalse(friday.activeAt(at(25, 5), utc)) // Thursday's night
        assertFalse(friday.activeAt(at(25, 12), utc))
    }

    @Test fun sameStartAndEndIsAllDay() {
        assertTrue(NotifyRule(NotifyRule.ANY, from = 480, to = 480).activeAt(at(24, 3), utc))
    }

    @Test fun quietAfterRinging() {
        val rule = NotifyRule(NotifyRule.ANY, gapMinutes = 5)
        val rang = at(24, 12)
        assertFalse(rule.rested(rang, rang + 4 * 60_000))
        assertTrue(rule.rested(rang, rang + 5 * 60_000))
        assertTrue(rule.rested(0, rang))
        assertTrue(NotifyRule(NotifyRule.ANY, gapMinutes = 0).rested(rang, rang))
        // The clock was set back.
        assertTrue(rule.rested(rang, rang - 3_600_000))
    }

    @Test fun repeats() {
        val guard = RepeatGuard(limit = 2)
        assertFalse(guard.isRepeat("a", "Ana", "ok", 1))
        assertTrue(guard.isRepeat("a", "Ana", "ok", 1))
        // The same words sent again are a new message.
        assertFalse(guard.isRepeat("a", "Ana", "ok", 2))
        assertFalse(guard.isRepeat("a", "Ana", "bye", 2))
        guard.forget("a")
        assertFalse(guard.isRepeat("a", "Ana", "bye", 2))
        // Bounded: the oldest is dropped.
        guard.isRepeat("b", "", "", 1)
        guard.isRepeat("c", "", "", 1)
        assertFalse(guard.isRepeat("a", "Ana", "bye", 2))
    }
}
