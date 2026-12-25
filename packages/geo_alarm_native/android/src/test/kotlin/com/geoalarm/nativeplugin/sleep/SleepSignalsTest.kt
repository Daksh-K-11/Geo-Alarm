package com.geoalarm.nativeplugin.sleep

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.sin
import kotlin.random.Random

class SleepSignalsTest {

    @Test fun restingPhoneScoresZeroAndATurnScoresHigh() {
        val m = MotionMeter()
        val r = Random(1)
        fun g() = 9.81 + (r.nextDouble() - 0.5) * 0.06 // typical sensor noise
        for (i in 0 until 300) m.sample(i * 100L, 0.0, 0.0, g())
        assertEquals(0.0, m.take().first, 0.05)
        for (i in 0 until 300) {
            val t = i * 0.1
            val roll = if (t in 5.0..9.0) sin(t * 3) * 1.5 else 0.0
            m.sample(30_000 + i * 100L, roll, 0.0, g())
        }
        val (sum, peak) = m.take()
        assertTrue("sum $sum", sum > 2.0)
        assertTrue("peak $peak", peak > 0.5)
    }

    @Test fun fallsAsleepAfterQuietAndStirsBeforeWaking() {
        val d = SleepDetector()
        repeat(10) { d.add(3.0) }
        assertFalse(d.asleep)
        assertTrue("awake counts as a good moment", d.isLightNow())
        repeat(30) { d.add(0.0) }
        assertTrue(d.asleep)
        assertFalse(d.isLightNow())
        d.add(2.5)
        assertTrue(d.isLightNow())
        repeat(6) { d.add(0.0) }
        assertFalse("quiet again", d.isLightNow())
        repeat(8) { d.add(9.0) }
        assertFalse("got up", d.asleep)
    }

    @Test fun phoneOnTheTableNeverClaimsLightSleep() {
        val d = SleepDetector()
        repeat(500) { d.add(0.0) }
        assertFalse(d.isLightNow())
    }

    // ---- sound ------------------------------------------------------------

    private val random = Random(7)

    /** 100 ms at 16 kHz: room noise plus an optional tone. */
    private fun frame(at: Int, hz: Double, amplitude: Double) = ShortArray(1600) { i ->
        val t = at / 10.0 + i / 16_000.0
        ((random.nextDouble() - 0.5) * 40 + sin(2 * PI * hz * t) * amplitude).toInt().toShort()
    }

    private fun run(frames: Int, sound: (Int) -> Pair<Double, Double>): List<SoundClassifier.Event> {
        val c = SoundClassifier()
        val out = mutableListOf<SoundClassifier.Event>()
        for (i in 0 until frames) {
            val (hz, a) = sound(i)
            c.frame(i * 100L, frame(i, hz, a))?.let { out += it }
        }
        c.finish()?.let { out += it }
        return out
    }

    @Test fun silenceIsNotAnEvent() = assertTrue(run(600) { 0.0 to 0.0 }.isEmpty())

    @Test fun lowRhythmicBurstsAreSnoring() {
        // 1.2 s of 120 Hz every 4 s.
        val events = run(600) { i ->
            120.0 to if (i > 50 && i % 40 < 12) 6000.0 else 0.0
        }
        assertTrue(events.isNotEmpty())
        assertTrue("$events", events.all { it.kind == SoundClassifier.Kind.SNORE })
    }

    @Test fun brightSpeechLikeSoundIsTalk() {
        val events = run(300) { i -> 1500.0 to if (i in 60..85) 6000.0 else 0.0 }
        assertEquals(1, events.size)
        assertEquals(SoundClassifier.Kind.TALK, events[0].kind)
    }

    @Test fun singleThudIsNoise() {
        val events = run(300) { i -> 90.0 to if (i in 60..63) 9000.0 else 0.0 }
        assertEquals(1, events.size)
        assertEquals(SoundClassifier.Kind.NOISE, events[0].kind)
    }

    @Test fun aSteadyFanBecomesTheRoom() {
        val c = SoundClassifier()
        var late = 0
        for (i in 0 until 6000) {
            val e = c.frame(i * 100L, frame(i, 200.0, 900.0))
            if (e != null && i > 3000) late++
        }
        assertEquals(0, late)
    }

    // ---- soundscape -------------------------------------------------------

    @Test fun everySoundIsAudibleAndDoesNotClip() {
        for (name in Soundscape.NAMES) {
            val block = ShortArray(44_100 * 2 * 4)
            Soundscape(seed = 3).render(block, mapOf(name to 1f)) { 1f }
            val rms = kotlin.math.sqrt(block.sumOf { it.toDouble() * it } / block.size)
            assertTrue("$name rms $rms", rms in 800.0..14_000.0)
            val clipped = block.count { it >= 31_900 || it <= -31_900 }
            assertTrue("$name clipped $clipped", clipped < block.size / 1000)
        }
        val silent = ShortArray(4410)
        Soundscape(seed = 3).render(silent, mapOf("rain" to 1f)) { 0f }
        assertTrue(silent.all { it.toInt() == 0 })
    }

    @Test fun openEventIsClosedOnFinish() {
        val c = SoundClassifier()
        for (i in 0 until 40) c.frame(i * 100L, frame(i, 0.0, 0.0))
        for (i in 40 until 60) assertNull(c.frame(i * 100L, frame(i, 1500.0, 6000.0)))
        assertNotNull(c.finish())
        assertNull(c.finish())
    }

    @Test
    fun `a restarted tracker knows the night it was in`() {
        val live = SleepDetector()
        val lines = (0 until 400).map { i ->
            val activity = if (i < 20 || i % 40 == 0) 7.0 else 0.0
            live.add(activity)
            "${1_000_000L + i * 30_000L},$activity,1.0,,"
        }
        val restarted = SleepDetector()
        restarted.replay((lines + "17777,").asSequence()) // last line cut short
        assertTrue(restarted.seesMovement)
        assertTrue(restarted.asleep)
        assertEquals(live.isLightNow(), restarted.isLightNow())
        restarted.add(5.0)
        assertTrue(restarted.isLightNow())
    }
}
