package com.geoalarm.nativeplugin.sleep

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NotifyCallsTest {
    private fun kind(
        vararg lines: String,
        category: String? = null,
        channel: String? = null,
        chat: Boolean = false,
        style: Boolean = false,
        full: Boolean = false,
        ongoing: Boolean = false,
    ) = CallSigns.kind(category, channel, chat, style, full, ongoing, lines.toList())

    @Test fun whatAndroidIsTold() {
        assertEquals(CallKind.LIVE, kind("Mum", "कॉल", category = "call"))
        assertEquals(CallKind.LIVE, kind("Mum", style = true))
        assertEquals(CallKind.LIVE, kind("Mum", category = "call", chat = true))
        assertEquals(CallKind.MISSED, kind("Mum", category = "missed_call"))
        assertEquals(CallKind.MISSED, kind("Mum", "Missed voice call", category = "call"))
        assertEquals(CallKind.LIVE, kind("Mum", full = true, ongoing = true))
        // Full screen alone is also what alarms and alerts do.
        assertEquals(CallKind.OTHER, kind("Server down", full = true))
        assertEquals(CallKind.MESSAGE, kind("Server down", full = true, ongoing = true, category = "alarm"))
    }

    @Test fun channels() {
        for (c in listOf("voip_notification_12", "incoming_calls", "IncomingCall", "calls_v3", "group-call"))
            assertEquals(c, CallKind.LIVE, kind("Mum", channel = c))
        assertEquals(CallKind.MISSED, kind("Mum", channel = "missedCalls"))
        for (c in listOf("recall", "callback_requests", "meeting_reminders", "chats", "locally", null))
            assertEquals("$c", CallKind.OTHER, kind("Mum", channel = c))
        assertEquals(CallKind.MESSAGE, kind("Mum", channel = "chats_and_calls", chat = true))
    }

    @Test fun phrases() {
        for (s in listOf(
            "Incoming voice call", "Incoming video call from Mum", "Ongoing group call", "Ongoing voice call",
            "Calling…", "Ringing…", "Priya is calling you", "Tap to return to call", "Tap to join the meeting",
            "Priya joined the call", "Rahul left the meeting", "Meeting started", "Group video call in progress",
        )) assertEquals(s, CallKind.LIVE, kind("Office", s))
        assertEquals(CallKind.MISSED, kind("Mum", "2 missed calls"))
        assertEquals(CallKind.MISSED, kind("Missed group video call"))
        for (s in listOf(
            "Please call me", "Meeting at 5", "Call with HR tomorrow", "Can you join the call at 6?",
            "I missed your call, sorry", "Your meeting starts in 10 minutes", "Mum joined the group", "Phone ringing off the hook",
        )) assertEquals(s, CallKind.OTHER, kind("Office", s))
        // The same words, but written by somebody.
        assertEquals(CallKind.MESSAGE, kind("Mum", "Missed call", chat = true))
        assertEquals(CallKind.MESSAGE, kind("Boss", "Incoming call", category = "email"))
    }

    @Test fun onlyMessagesUnlessAsked() {
        for (rule in listOf(
            NotifyRule(NotifyRule.ANY),
            NotifyRule(NotifyRule.TITLE, words = listOf("Mum")),
            NotifyRule(NotifyRule.WORDS, words = listOf("call")),
        )) {
            assertTrue(rule.matches("Mum", "call me"))
            assertFalse(rule.matches("Mum", "Incoming call", call = true))
            assertFalse(rule.matches("Mum", "Ongoing call", ongoing = true, call = true))
        }
        val calls = NotifyRule(NotifyRule.TITLE, words = listOf("Mum"), exceptFrom = listOf("Dad"), calls = true)
        assertTrue(calls.matches("Mum", "Incoming call", ongoing = true, call = true))
        assertFalse(calls.matches("Dad", "Incoming call", ongoing = true, call = true))
        assertTrue(NotifyRule(NotifyRule.ANY, calls = true).matches("Mum", "", ongoing = true, call = true))
        // A call no app marked as one: still a state, not a message.
        assertFalse(NotifyRule(NotifyRule.TITLE, words = listOf("Mum")).matches("Mum", "00:12", ongoing = true))
    }

    @Test fun ringsOncePerCall() {
        val w = CallWatch()
        var t = 1_000_000L
        fun note(key: String, kind: CallKind, vararg showing: String) =
            w.note("chat", key, kind, t, showing.toSet() + key)
        assertTrue(note("in", CallKind.LIVE))
        assertTrue(w.mayRing("chat", "a1"))
        // Answered: another notification takes over a moment later.
        w.ended("chat", "in", t)
        t += 2_000
        assertTrue(note("on", CallKind.LIVE))
        assertFalse(w.mayRing("chat", "a1"))
        // People come and go for an hour, also in words nobody knows.
        repeat(20) {
            t += 180_000
            assertTrue(note("on", if (it % 2 == 0) CallKind.LIVE else CallKind.OTHER))
            assertFalse(w.mayRing("chat", "a1"))
            assertTrue(note("joined$it", CallKind.LIVE, "on"))
            assertFalse(w.mayRing("chat", "a1"))
        }
        // A message during the call is a message, and so is another app's.
        assertFalse(note("msg", CallKind.MESSAGE, "on"))
        assertFalse(w.note("mail", "on", CallKind.OTHER, t, null))
        // It ends as "missed", which stays in the bar; the next call is new.
        w.ended("chat", "on", t)
        t += 1_000
        assertTrue(note("missed", CallKind.MISSED))
        assertFalse(w.mayRing("chat", "a1"))
        t += 60_000
        assertTrue(note("in", CallKind.LIVE, "missed"))
        assertTrue(w.mayRing("chat", "a1"))
    }

    @Test fun aCallAlreadyGoingOnStaysSilent() {
        val w = CallWatch()
        w.note("chat", "on", CallKind.LIVE, 0, setOf("on"), old = true)
        assertTrue(w.note("chat", "on", CallKind.LIVE, 900_000, setOf("on")))
        assertFalse(w.mayRing("chat", "a1"))
    }
}
