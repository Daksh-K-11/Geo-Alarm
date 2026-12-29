package com.geoalarm.nativeplugin.sleep

import org.junit.Assert.assertEquals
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

    @Test fun neverFromSomebody() {
        val rule = NotifyRule(NotifyRule.ANY, exceptFrom = listOf("Ana", "noreply@shop.com", "राम", " "))
        assertFalse(rule.matches("ANA (2 messages)", "hi"))
        assertFalse(rule.matches("Family\nAna", "hi"))
        assertFalse(rule.matches("Shop\nnoreply@shop.com", "Sale"))
        assertFalse(rule.matches("राम", "नमस्ते"))
        // Another name that only begins the same, or Ana only mentioned.
        assertTrue(rule.matches("Anand", "hi"))
        assertTrue(rule.matches("Mum", "Ana says hi"))
        // It wins over who or what should ring.
        val family = NotifyRule(NotifyRule.TITLE, words = listOf("Family"), exceptFrom = listOf("Dad"))
        assertTrue(family.matches("Family\nMum", "dinner"))
        assertFalse(family.matches("Family\nDad", "dinner"))
        val urgent = NotifyRule(NotifyRule.WORDS, words = listOf("urgent"), exceptFrom = listOf("Newsletter"))
        assertFalse(urgent.matches("Newsletter", "urgent offer"))
        assertTrue(urgent.matches("Boss", "urgent"))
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

    private fun words(vararg w: String) = NotifyRule(NotifyRule.WORDS, words = w.toList())

    @Test fun severalWordsInAnyOrderButCloseTogether() {
        val rule = words("server down")
        assertTrue(rule.matches("", "The server in Mumbai is down."))
        assertTrue(rule.matches("", "Down again: your server"))
        assertFalse(rule.matches("", "The observer looks down"))
        val far = "server " + "and more ".repeat(20) + "down"
        assertFalse(rule.matches("", far))
        assertTrue(words("interview scheduled").matches("HR", "Hi, we have scheduled your interview for Monday"))
    }

    @Test fun mailsAreFullOfOddCharacters() {
        // Zero-width padding, soft hyphens, no-break spaces, curly quotes.
        assertTrue(words("payment failed").matches("Bank", "Pay\u200bment\u00a0fai\u00adled \u034f\u200c"))
        assertTrue(words("don't miss").matches("", "Don\u2019t miss it"))
        assertTrue(words("email").matches("", "New e-mail"))
        assertTrue(words("5000").matches("", "Rs. 5,000 debited"))
        assertTrue(words("c++").matches("", "C++ meetup"))
        assertFalse(words("c++").matches("", "come home"))
    }

    @Test fun quotesMeanExactlyThat() {
        assertFalse(words("\"server down\"").matches("", "server is down"))
        assertTrue(words("\u201cserver down\u201d").matches("", "ALERT: server down!"))
        assertFalse(words("\"mum\"").matches("", "Mumbai"))
        assertTrue(words("mum").matches("", "Mumbai"))
    }

    @Test fun onlyTheExactPhraseSilences() {
        val rule = NotifyRule(NotifyRule.ANY, except = listOf("test server"))
        assertFalse(rule.matches("", "The TEST server is down"))
        assertTrue(rule.matches("", "server down, this is no test"))
    }

    @Test fun onlyWhatIsNewCounts() {
        val seen = SeenParts(limit = 2)
        fun p(text: String, at: Long = 0) = NotifyPart(text, at)
        assertEquals(listOf("urgent", "hi"), seen.fresh("chat", listOf(p("urgent", 1), p("hi", 2))))
        // Refreshed: nothing new. One more message: only that one.
        assertEquals(emptyList<String>(), seen.fresh("chat", listOf(p("urgent", 1), p("hi", 2))))
        assertEquals(listOf("lunch?"), seen.fresh("chat", listOf(p("urgent", 1), p("hi", 2), p("lunch?", 3))))
        // The same words sent again are new, with or without a time.
        assertEquals(listOf("hi"), seen.fresh("chat", listOf(p("urgent", 1), p("hi", 2), p("lunch?", 3), p("hi", 4))))
        seen.fresh("list", listOf(p("ok")))
        assertEquals(listOf("ok"), seen.fresh("list", listOf(p("ok"), p("ok"))))
        seen.forget("list")
        assertEquals(listOf("ok"), seen.fresh("list", listOf(p("ok"))))
        // Bounded: the oldest is dropped.
        seen.fresh("x", listOf(p("a")))
        assertEquals(1, seen.fresh("chat", listOf(p("urgent", 1))).size)
    }

    @Test fun onlyInLightSleep() {
        // Watched for the whole half hour without a stir: stays silent.
        assertTrue(SmartWake.staysSilent(58, 30, seesMovement = true))
        // Phone on the table, tracking started late or restarted: rings.
        assertFalse(SmartWake.staysSilent(58, 30, seesMovement = false))
        assertFalse(SmartWake.staysSilent(20, 30, seesMovement = true))
        assertFalse(SmartWake.staysSilent(0, 0, seesMovement = true))
    }
}
