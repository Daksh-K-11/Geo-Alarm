package com.geoalarm.nativeplugin.sleep

/**
 * Live sleep / light-sleep decisions during the night, from movement alone.
 *
 * Only two questions need answering while the phone lies on the mattress:
 * "has the user fallen asleep?" (fades the soundscape) and "is the user
 * stirring right now?" (smart wake). The full hypnogram is computed
 * afterwards in Dart, with the whole night at hand.
 *
 * Fed once per epoch. Pure Kotlin, unit tested on the JVM.
 */
class SleepDetector(private val epochSeconds: Int = 30) {

    private val recent = ArrayDeque<Double>()
    private var quietEpochs = 0
    private var asleepSince = -1
    private var epochs = 0
    private var activeEpochs = 0

    var asleep = false
        private set

    /** Any real movement at all tonight: false means "phone on the table". */
    val seesMovement: Boolean get() = activeEpochs >= 3

    /**
     * Relearns the night so far from its recording (`time,activity,...` lines)
     * after Android restarted the tracker, so smart wake is not blind.
     */
    fun replay(lines: Sequence<String>) =
        lines.mapNotNull { it.split(',').getOrNull(1)?.toDoubleOrNull() }.forEach(::add)

    fun add(activity: Double) {
        epochs++
        if (activity >= STIR) activeEpochs++
        recent.addLast(activity)
        while (recent.size > WINDOW) recent.removeFirst()

        quietEpochs = if (activity < MOVING) quietEpochs + 1 else 0
        if (!asleep && quietEpochs * epochSeconds >= ASLEEP_AFTER_SECONDS) {
            asleep = true
            asleepSince = epochs
        }
        // Clearly up: most of the last few minutes had big movement.
        if (asleep && recent.count { it >= RESTLESS } >= 6) asleep = false
    }

    /**
     * Good moment to wake: the sleeper is stirring now, or lay awake anyway.
     * With no movement seen all night there is nothing to judge by, so this
     * stays false and the alarm rings at its set time.
     */
    fun isLightNow(): Boolean {
        if (!seesMovement) return false
        if (!asleep) return true
        val last = recent.toList().takeLast(4)
        return last.any { it >= MOVING } || last.count { it >= STIR } >= 2
    }

    private companion object {
        /** Activity per epoch (see MotionMeter): a twitch, a move, tossing. */
        const val STIR = 0.25
        const val MOVING = 1.5
        const val RESTLESS = 6.0
        const val WINDOW = 10
        const val ASLEEP_AFTER_SECONDS = 12 * 60
    }
}

/** The choice "only in light sleep". Pure Kotlin, unit tested. */
object SmartWake {
    /**
     * Whether an alarm that may ring only in light sleep stays silent at its
     * set time. It must have been watched through nearly the whole window and
     * the phone must have felt movement tonight. Otherwise nobody can say how
     * the sleep was, and an alarm that cannot judge has to ring.
     */
    fun staysSilent(epochsWatched: Int, windowMinutes: Int, seesMovement: Boolean): Boolean =
        seesMovement && windowMinutes > 0 && epochsWatched >= windowMinutes * 2 * 8 / 10
}

/**
 * Turns raw accelerometer samples into one activity number per epoch.
 *
 * Gravity is removed with a slow average, each second contributes its largest
 * deviation above the sensor's noise floor, and the seconds are summed. A
 * phone at rest scores 0, a turn in bed scores several units.
 */
class MotionMeter {
    private var gx = 0.0
    private var gy = 0.0
    private var gz = 0.0
    private var primed = false
    private var second = -1L
    private var secondMax = 0.0
    private var sum = 0.0
    private var peak = 0.0

    fun sample(timeMs: Long, x: Double, y: Double, z: Double) {
        if (!primed) {
            gx = x; gy = y; gz = z
            primed = true
        }
        val dx = x - gx
        val dy = y - gy
        val dz = z - gz
        gx += dx * ALPHA
        gy += dy * ALPHA
        gz += dz * ALPHA
        val dev = kotlin.math.sqrt(dx * dx + dy * dy + dz * dz)
        val s = timeMs / 1000
        if (s != second) {
            flushSecond()
            second = s
        }
        if (dev > secondMax) secondMax = dev
    }

    /** Ends the epoch: (summed activity, largest single deviation). */
    fun take(): Pair<Double, Double> {
        flushSecond()
        val result = sum to peak
        sum = 0.0
        peak = 0.0
        return result
    }

    private fun flushSecond() {
        if (secondMax > NOISE) sum += secondMax - NOISE
        if (secondMax > peak) peak = secondMax
        secondMax = 0.0
    }

    private companion object {
        const val ALPHA = 0.2
        const val NOISE = 0.08
    }
}
