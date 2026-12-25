package com.geoalarm.nativeplugin.sleep

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.sqrt

/**
 * Finds and labels night sounds in 100 ms frames of 16 kHz mono audio.
 *
 * An event opens when the level rises clearly above the room's own noise
 * floor (which adapts, so a fan or a soundscape does not trigger it) and
 * closes after a pause. Snoring is told from talking by where its energy sits
 * (most of it below ~500 Hz) and by its breathing-paced rhythm. This is a
 * heuristic, not a diagnosis. Pure Kotlin, unit tested on the JVM.
 */
class SoundClassifier(private val sampleRate: Int = 16_000) {

    enum class Kind { SNORE, TALK, NOISE }

    data class Event(
        val startMs: Long,
        val endMs: Long,
        val kind: Kind,
        val peakDb: Double,
    )

    /** Level of the last frame, dB relative to full scale (about -90 .. 0). */
    var levelDb = -90.0
        private set
    var floorDb = -60.0
        private set

    /** An event is open: the caller should be recording. */
    val active: Boolean get() = openedAt >= 0

    private var openedAt = -1L
    private var lastLoud = -1L
    private var peak = -90.0
    private var primed = 0

    private var loudFrames = 0
    private var lowFrames = 0
    private var bursts = 0
    private var burstOpen = false

    /** Analyses one frame; returns the event that this frame closed, if any. */
    fun frame(timeMs: Long, samples: ShortArray, length: Int = samples.size): Event? {
        if (length == 0) return null
        var sum = 0.0
        for (i in 0 until length) {
            val v = samples[i] / 32768.0
            sum += v * v
        }
        levelDb = (20 * log10(sqrt(sum / length) + 1e-6)).coerceIn(-90.0, 0.0)

        // Learn the room for two seconds before judging anything.
        if (primed < 20) {
            floorDb = if (primed == 0) levelDb else floorDb * 0.8 + levelDb * 0.2
            primed++
            return null
        }
        // Falls quickly, rises slowly: speech never becomes "the room", but a
        // fan switched on does within a couple of minutes.
        floorDb += (levelDb - floorDb) * if (levelDb < floorDb) 0.1 else 0.002

        val loud = levelDb > floorDb + THRESHOLD_DB && levelDb > MIN_DB
        if (loud) {
            if (openedAt < 0) open(timeMs)
            lastLoud = timeMs
            if (levelDb > peak) peak = levelDb
            loudFrames++
            if (lowShare(samples, length) > 0.6) lowFrames++
            if (!burstOpen) {
                bursts++
                burstOpen = true
            }
        } else {
            burstOpen = false
        }
        if (openedAt < 0) return null
        val silent = timeMs - lastLoud
        val tooLong = timeMs - openedAt >= MAX_EVENT_MS
        return if (silent >= CLOSE_AFTER_MS || tooLong) close() else null
    }

    /** Closes a still open event (tracking stopped). */
    fun finish(): Event? = if (openedAt >= 0) close() else null

    private fun open(timeMs: Long) {
        openedAt = timeMs
        peak = -90.0
        loudFrames = 0
        lowFrames = 0
        bursts = 0
        burstOpen = false
    }

    private fun close(): Event? {
        val start = openedAt
        val end = lastLoud + FRAME_MS
        openedAt = -1
        if (loudFrames < MIN_LOUD_FRAMES) return null
        val low = lowFrames.toDouble() / loudFrames
        val seconds = (end - start) / 1000.0
        // Breathing: one burst every ~2 to 7 seconds.
        val rhythm = if (bursts >= 2) seconds / (bursts - 0.5) else 0.0
        val kind = when {
            low >= 0.6 && bursts >= 2 && rhythm in 1.5..8.0 -> Kind.SNORE
            low < 0.6 && loudFrames >= 6 -> Kind.TALK
            else -> Kind.NOISE
        }
        return Event(start, end, kind, peak)
    }

    /** Share of the frame's energy below ~500 Hz (one-pole low-pass). */
    private fun lowShare(samples: ShortArray, length: Int): Double {
        val x = 1 - cos(2 * PI * 500.0 / sampleRate)
        val a = -x + sqrt(x * x + 2 * x)
        var y1 = 0.0
        var y2 = 0.0
        var low = 0.0
        var all = 0.0
        for (i in 0 until length) {
            val v = samples[i].toDouble()
            y1 += a * (v - y1)
            y2 += a * (y1 - y2)
            low += abs(y2)
            all += abs(v)
        }
        return if (all <= 0) 0.0 else (low / all).coerceIn(0.0, 1.0)
    }

    companion object {
        const val FRAME_MS = 100L
        private const val THRESHOLD_DB = 9.0
        private const val MIN_DB = -58.0
        private const val CLOSE_AFTER_MS = 6_000L
        private const val MAX_EVENT_MS = 60_000L
        private const val MIN_LOUD_FRAMES = 3
    }
}
