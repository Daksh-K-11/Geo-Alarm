package com.geoalarm.nativeplugin.sleep

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin
import kotlin.math.tan
import kotlin.math.tanh

/**
 * Sleep sounds computed on the fly: endless, never looping, no audio files.
 * Pure Kotlin, unit tested on the JVM.
 *
 * Every layer is built from noise shaped like the real thing: rain is a wash
 * plus single drops, each somewhere between left and right; surf is waves
 * that rise, break and run out. All are about equally loud at level 1.
 */
class Soundscape(private val rate: Int = 44_100, private val seed: Long = System.nanoTime()) {

    private val layers = HashMap<String, Layer>()
    private val frame = DoubleArray(2)

    /** Fills [out] with interleaved stereo at [gain], mixing [levels] (0..1). */
    fun render(out: ShortArray, levels: Map<String, Float>, gain: (Int) -> Float) {
        val mix = levels.filter { it.value > 0f && it.key in NAMES }
            .map { (name, level) -> layers.getOrPut(name) { create(name) } to level.toDouble() }
        for (i in 0 until out.size / 2) {
            var l = 0.0
            var r = 0.0
            for ((layer, level) in mix) {
                layer.next(frame)
                l += level * frame[0]
                r += level * frame[1]
            }
            val g = gain(i)
            out[i * 2] = pcm(l * g)
            out[i * 2 + 1] = pcm(r * g)
        }
    }

    /** Clean up to two thirds, then rounded off: many layers never crackle. */
    private fun pcm(v: Double): Short {
        val a = if (v < 0) -v else v
        val x = if (a <= KNEE) a else KNEE + (1 - KNEE) * tanh((a - KNEE) / (1 - KNEE))
        return ((if (v < 0) -x else x) * 32_000).toInt().toShort()
    }

    private fun create(name: String): Layer = make(name).let {
        if (name in setOf("rain", "ocean", "wind", "fan")) Clear(it) else it
    }

    private fun make(name: String): Layer {
        val noise = Noise(seed xor (name.hashCode() * 0x9E3779B97F4A7C15uL.toLong()))
        return when (name) {
            "white" -> Plain(noise, 0.115) { it.white() }
            "pink" -> Plain(noise, 0.30) { it.pink() }
            "brown" -> Brown(noise)
            "rain" -> Rain(noise)
            "ocean" -> Ocean(noise)
            "wind" -> Wind(noise)
            "fan" -> Fan(noise)
            else -> Binaural()
        }
    }

    // ---- building blocks --------------------------------------------------

    private interface Layer {
        /** The next stereo sample. */
        fun next(out: DoubleArray)
    }

    /** White and pink noise from a fast generator, one per ear. */
    private class Noise(seed: Long) {
        private var s = if (seed == 0L) 1L else seed

        fun white(): Double = unit() * 2 - 1

        /** 0..1 */
        fun unit(): Double {
            s = s xor (s shl 13)
            s = s xor (s ushr 7)
            s = s xor (s shl 17)
            return (s ushr 11) * (1.0 / (1L shl 53))
        }

        fun between(a: Double, b: Double) = a + (b - a) * unit()

        private var b0 = 0.0
        private var b1 = 0.0
        private var b2 = 0.0

        /** Paul Kellet's economy filter. */
        fun pink(): Double {
            val w = white()
            b0 = 0.99765 * b0 + w * 0.0990460
            b1 = 0.96300 * b1 + w * 0.2965164
            b2 = 0.57000 * b2 + w * 1.0526913
            return (b0 + b1 + b2 + w * 0.1848) * 0.2
        }

        fun twin() = Noise(s * 31 + 0x5DEECE66DL)
    }

    /** State-variable filter; stays clean while its pitch moves. */
    private inner class Filter(hz: Double, private var q: Double = 0.707) {
        private var a1 = 0.0
        private var a2 = 0.0
        private var a3 = 0.0
        private var ic1 = 0.0
        private var ic2 = 0.0
        var low = 0.0
            private set
        var band = 0.0
            private set
        var high = 0.0
            private set

        init {
            tune(hz)
        }

        fun tune(hz: Double) {
            val g = tan(PI * hz.coerceIn(10.0, rate * 0.45) / rate)
            a1 = 1 / (1 + g * (g + 1 / q))
            a2 = g * a1
            a3 = g * a2
        }

        fun push(x: Double) {
            val v3 = x - ic2
            val v1 = a1 * ic1 + a2 * v3
            val v2 = ic2 + a2 * ic1 + a3 * v3
            ic1 = 2 * v1 - ic1
            ic2 = 2 * v2 - ic2
            low = v2
            band = v1 / q
            high = x - v1 / q - v2
        }
    }

    /** Wanders between 0 and 1, reaching a new value every [from]..[to] s. */
    private inner class Drift(private val n: Noise, private val from: Double, private val to: Double) {
        private var a = n.unit()
        private var b = n.unit()
        private var at = 0
        private var span = 1

        /** Call once per [STEP] samples. */
        fun step(): Double {
            if (at >= span) {
                a = b
                b = n.unit()
                at = 0
                span = (n.between(from, to) * rate / STEP).toInt().coerceAtLeast(1)
            }
            val x = at++.toDouble() / span
            return a + (b - a) * (0.5 - 0.5 * cos(PI * x))
        }
    }

    // ---- layers -----------------------------------------------------------

    private class Plain(
        private val left: Noise, private val gain: Double, private val make: (Noise) -> Double,
    ) : Layer {
        private val right = left.twin()
        override fun next(out: DoubleArray) {
            out[0] = make(left) * gain
            out[1] = make(right) * gain
        }
    }

    /** Without the lowest rumble: a phone cannot play it, it only blurs. */
    private inner class Clear(private val inner: Layer) : Layer {
        private val cut = Array(2) { Filter(85.0) }
        override fun next(out: DoubleArray) {
            inner.next(out)
            for (c in 0..1) {
                cut[c].push(out[c])
                out[c] = cut[c].high
            }
        }
    }

    /** Deep, but without the rumble that only makes a small speaker rattle. */
    private inner class Brown(noise: Noise) : Layer {
        private val n = arrayOf(noise, noise.twin())
        private val sum = DoubleArray(2)
        private val floor = Array(2) { Filter(45.0) }
        override fun next(out: DoubleArray) {
            for (c in 0..1) {
                sum[c] = (sum[c] + 0.02 * n[c].white()) / 1.02
                floor[c].push(sum[c])
                out[c] = floor[c].high * 2.3
            }
        }
    }

    private inner class Rain(private val n: Noise) : Layer {
        private val sides = arrayOf(n.twin(), n.twin().twin())
        private val wash = Array(2) { Filter(5200.0, 0.6) }
        private val body = Array(2) { Filter(1100.0, 0.5) }
        private val shower = Drift(n, 4.0, 11.0)
        private var strength = 0.5
        private var i = 0

        // A drop: a short ring that glides up, as a real one does when the
        // air bubble under it closes. Small ones tick, big ones plop.
        private val left = DoubleArray(DROPS)
        private val fade = DoubleArray(DROPS)
        private val level = DoubleArray(DROPS)
        private val attack = DoubleArray(DROPS)
        private val pitch = DoubleArray(DROPS)
        private val glide = DoubleArray(DROPS)
        private val phase = DoubleArray(DROPS)
        private var slot = 0

        private fun drop() {
            val k = slot
            slot = (slot + 1) % DROPS
            val big = n.unit() < 0.16
            val hz = if (big) n.between(420.0, 950.0) else n.between(1500.0, 5200.0)
            val seconds = if (big) n.between(0.018, 0.040) else n.between(0.003, 0.010)
            val near = n.unit()
            left[k] = n.between(0.12, 0.88)
            fade[k] = exp(-1 / (seconds * rate))
            level[k] = (0.05 + 0.24 * near * near * near) * if (big) 1.1 else 1.0
            attack[k] = 0.0
            pitch[k] = 2 * PI * hz / rate
            glide[k] = 1 + (if (big) 9.0 else 14.0) / rate
            phase[k] = 0.0
        }

        override fun next(out: DoubleArray) {
            if (i++ % STEP == 0) strength = shower.step()
            if (n.unit() < (26 + 34 * strength) / rate) drop()
            for (c in 0..1) {
                val p = sides[c].pink()
                wash[c].push(sides[c].white())
                body[c].push(p)
                out[c] = wash[c].band * (0.060 + 0.040 * strength) + body[c].low * 0.17 + p * 0.13
            }
            for (k in 0 until DROPS) {
                if (level[k] < 0.0004) continue
                attack[k] += (1 - attack[k]) * 0.06
                phase[k] += pitch[k]
                pitch[k] *= glide[k]
                val v = sin(phase[k]) * level[k] * attack[k]
                level[k] *= fade[k]
                out[0] += v * left[k]
                out[1] += v * (1 - left[k])
            }
        }
    }

    private inner class Ocean(private val n: Noise) : Layer {
        /** One wave: rises, breaks, and runs out over the sand. */
        private inner class Wave(private val n: Noise, begin: Double) {
            private val water = Filter(400.0, 0.6)
            private val foam = Filter(2600.0, 0.6)
            private var length = 10.0
            private var t = 0.0
            private var size = 1.0
            private var pan = 0.5
            private var swell = 0.0
            private var spray = 0.0
            var l = 0.0
            var r = 0.0

            init {
                fresh()
                t = begin * length
            }

            private fun fresh() {
                length = n.between(8.5, 13.5)
                size = n.between(0.6, 1.0)
                pan = n.between(0.3, 0.7)
                t = 0.0
            }

            fun step(seconds: Double) {
                t += seconds
                if (t >= length) fresh()
                val x = t / length
                swell = if (x < CREST) {
                    val u = x / CREST
                    u * u * (3 - 2 * u) * (0.25 + 0.75 * u)
                } else {
                    exp(-(x - CREST) * 6.5) * (1 - smooth((x - 0.85) / 0.15))
                }
                // Foam appears as the wave breaks and hisses on after it.
                spray = smooth((x - CREST + 0.07) / 0.12) *
                    exp(-(x - CREST).coerceAtLeast(0.0) * 4.2) * (1 - smooth((x - 0.85) / 0.15))
                water.tune(260 + 2900 * swell * swell * size)
            }

            fun next() {
                val p = n.pink()
                water.push(p)
                foam.push(p)
                val v = (water.low * swell * 1.25 + foam.high * spray * 0.80) * size
                l = v * (1 - pan) * 2
                r = v * pan * 2
            }
        }

        private val waves = Array(3) { Wave(n.also { n.white() }.twin(), it / 3.0) }
        private val deep = Array(2) { Filter(170.0, 0.5) }
        private val sides = arrayOf(n.twin(), n.twin().twin())
        private var i = 0

        override fun next(out: DoubleArray) {
            if (i++ % STEP == 0) for (w in waves) w.step(STEP.toDouble() / rate)
            for (c in 0..1) {
                deep[c].push(sides[c].pink())
                out[c] = deep[c].low * 0.36
            }
            for (w in waves) {
                w.next()
                out[0] += w.l * 0.62
                out[1] += w.r * 0.62
            }
        }
    }

    private inner class Wind(private val n: Noise) : Layer {
        private val sides = arrayOf(n.twin(), n.twin().twin())
        private val air = Array(2) { Filter(400.0, 0.9) }
        private val howl = Array(2) { Filter(600.0, 7.0) }
        private val gust = Drift(n, 2.0, 6.0)
        private val tone = Drift(n, 1.5, 5.0)
        private val lean = Drift(n, 5.0, 12.0)
        private var g = 0.5
        private var pan = 0.5
        private var i = 0

        override fun next(out: DoubleArray) {
            if (i++ % STEP == 0) {
                g = gust.step()
                pan = 0.35 + 0.3 * lean.step()
                val up = tone.step()
                for (c in 0..1) {
                    air[c].tune(190 + 520 * g + c * 25)
                    howl[c].tune(330 + 380 * (0.6 * g + 0.4 * up) + c * 9)
                }
            }
            for (c in 0..1) {
                val p = sides[c].pink()
                air[c].push(p)
                howl[c].push(p)
                val side = 2 * if (c == 0) 1 - pan else pan
                out[c] = (air[c].low * (0.18 + 0.50 * g) + howl[c].band * (0.05 + 0.30 * g * g) + p * 0.035) * side
            }
        }
    }

    private inner class Fan(noise: Noise) : Layer {
        private val sides = arrayOf(noise, noise.twin())
        private val air = Array(2) { Filter(620.0, 0.55) }
        private val hiss = Array(2) { Filter(2400.0, 0.5) }
        private var t = 0L

        override fun next(out: DoubleArray) {
            val s = t++.toDouble() / rate
            // The blades pass 24 times a second: a faint flutter and a hum.
            val flutter = 1 + 0.06 * sin(2 * PI * 24 * s)
            val hum = sin(2 * PI * 96 * s) * 0.022 + sin(2 * PI * 192 * s) * 0.012
            for (c in 0..1) {
                val p = sides[c].pink()
                air[c].push(p)
                hiss[c].push(p)
                out[c] = (air[c].low * 0.46 + hiss[c].band * 0.17) * flutter + hum
            }
        }
    }

    /** A slightly different tone in each ear: 100 / 102.5 Hz. */
    private inner class Binaural : Layer {
        private var t = 0L
        override fun next(out: DoubleArray) {
            val s = t++.toDouble() / rate
            for (c in 0..1) {
                val hz = 100.0 + c * 2.5
                // An octave on top, or phone earphones hardly play it.
                out[c] = sin(2 * PI * hz * s) * 0.15 + sin(4 * PI * hz * s) * 0.03
            }
        }
    }

    companion object {
        val NAMES = listOf("rain", "ocean", "wind", "fan", "white", "pink", "brown", "binaural")
        private const val KNEE = 0.66
        private const val DROPS = 24
        private const val CREST = 0.42

        /** Slow movements are worked out this often, in samples. */
        private const val STEP = 32

        private fun smooth(x: Double): Double {
            val u = x.coerceIn(0.0, 1.0)
            return u * u * (3 - 2 * u)
        }
    }
}
