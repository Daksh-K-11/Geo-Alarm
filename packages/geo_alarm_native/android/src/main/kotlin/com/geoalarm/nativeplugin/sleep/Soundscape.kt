package com.geoalarm.nativeplugin.sleep

import kotlin.math.PI
import kotlin.math.pow
import kotlin.math.sin
import kotlin.random.Random

/**
 * Sleep sounds computed on the fly: endless, never looping, no audio files.
 * Pure Kotlin, unit tested on the JVM.
 */
class Soundscape(private val rate: Int = 44_100, seed: Long = System.nanoTime()) {

    private val random = Random(seed)
    private val left = Channel(random.nextLong())
    private val right = Channel(random.nextLong())
    private var t = 0L

    /** Fills [out] with interleaved stereo at [gain], mixing [levels] (0..1). */
    fun render(out: ShortArray, levels: Map<String, Float>, gain: (Int) -> Float) {
        val frames = out.size / 2
        for (i in 0 until frames) {
            val s = t.toDouble() / rate
            val g = gain(i)
            // Soft clip: several layers at full level must not crackle.
            out[i * 2] = pcm(left.mix(levels, s, 0) * g)
            out[i * 2 + 1] = pcm(right.mix(levels, s, 1) * g)
            t++
        }
    }

    private fun pcm(v: Double): Short {
        val x = kotlin.math.tanh(v)
        return (x * 32_000).toInt().toShort()
    }

    private inner class Channel(seed: Long) {
        private val rnd = Random(seed)
        private var b0 = 0.0
        private var b1 = 0.0
        private var b2 = 0.0
        private var brown = 0.0
        private var wave = 0.0
        private var wind = 0.0
        private var fan = 0.0
        private var rainHigh = 0.0
        private var drop = 0.0
        private var dropTone = 0.0
        private var dropPhase = 0.0

        fun mix(levels: Map<String, Float>, s: Double, side: Int): Double {
            val white = rnd.nextDouble() * 2 - 1
            // Paul Kellet's economy pink filter.
            b0 = 0.99765 * b0 + white * 0.0990460
            b1 = 0.96300 * b1 + white * 0.2965164
            b2 = 0.57000 * b2 + white * 1.0526913
            val pink = (b0 + b1 + b2 + white * 0.1848) * 0.16
            brown = (brown + 0.02 * white) / 1.02

            var v = 0.0
            for ((name, level) in levels) {
                if (level <= 0f) continue
                v += level * when (name) {
                    "white" -> white * 0.28
                    "pink" -> pink * 1.1
                    "brown" -> brown * 3.2
                    "rain" -> rain(white, pink)
                    "ocean" -> ocean(s, pink)
                    "wind" -> wind(s, white)
                    "fan" -> fan(s, white)
                    // A slightly different tone in each ear: 100 / 102.5 Hz.
                    "binaural" -> sin(2 * PI * (100.0 + side * 2.5) * s) * 0.3
                    else -> 0.0
                }
            }
            return v
        }

        private fun rain(white: Double, pink: Double): Double {
            rainHigh += 0.35 * (white - rainHigh)
            if (rnd.nextDouble() < 14.0 / rate) { // drops on a window
                drop = 0.25 + rnd.nextDouble() * 0.35
                dropTone = 900 + rnd.nextDouble() * 1800
                dropPhase = 0.0
            }
            drop *= 0.9965
            dropPhase += 2 * PI * dropTone / rate
            return (white - rainHigh) * 0.16 + pink * 0.45 + sin(dropPhase) * drop * 0.35
        }

        private fun ocean(s: Double, pink: Double): Double {
            // Two swells of unrelated length, so no two waves are alike.
            val swell = (0.5 + 0.5 * sin(2 * PI * s / 11.0)) * 0.7 +
                (0.5 + 0.5 * sin(2 * PI * s / 17.3 + 1.0)) * 0.3
            wave += (0.06 + 0.25 * swell) * (pink - wave)
            return wave * (0.35 + 1.7 * swell.pow(2.0))
        }

        private fun wind(s: Double, white: Double): Double {
            val gust = 0.5 + 0.3 * sin(2 * PI * s / 13.0) + 0.2 * sin(2 * PI * s / 5.7 + 2)
            wind += (0.008 + 0.022 * gust) * (white - wind)
            return wind * (1.6 + 3.2 * gust)
        }

        private fun fan(s: Double, white: Double): Double {
            fan += 0.045 * (white - fan)
            return fan * 2.2 + sin(2 * PI * 118 * s) * 0.03 + sin(2 * PI * 59 * s) * 0.05
        }
    }

    companion object {
        val NAMES = listOf("rain", "ocean", "wind", "fan", "white", "pink", "brown", "binaural")
    }
}
