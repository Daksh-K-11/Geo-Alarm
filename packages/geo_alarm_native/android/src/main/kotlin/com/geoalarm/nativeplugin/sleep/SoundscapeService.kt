package com.geoalarm.nativeplugin.sleep

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import org.json.JSONObject

/** Plays a [Soundscape] mix until its timer ends, the user sleeps, or Stop. */
class SoundscapeService : Service() {

    private var worker: Thread? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var focus: AudioFocusRequest? = null

    @Volatile
    private var running = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = WakeNotifications.soundscape(this, mix.keys.joinToString(" + "))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                WakeNotifications.ID_SOUND, notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(WakeNotifications.ID_SOUND, notification)
        }
        if (mix.isEmpty()) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!running) begin()
        return START_NOT_STICKY
    }

    private fun begin() {
        running = true
        instance = this
        wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "GeoAlarm::Soundscape")
            .apply { acquire(12 * 60 * 60 * 1000L) }
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attributes)
                .setOnAudioFocusChangeListener { change ->
                    // The user started something else to listen to.
                    if (change == AudioManager.AUDIOFOCUS_LOSS) stop(applicationContext)
                }
                .build().also { audio.requestAudioFocus(it) }
        }
        worker = Thread({ play(attributes) }, "soundscape").apply { start() }
    }

    private fun play(attributes: AudioAttributes) {
        val format = AudioFormat.Builder()
            .setSampleRate(RATE)
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build()
        val block = ShortArray(RATE / 5 * 2) // 200 ms
        val min = AudioTrack.getMinBufferSize(
            RATE, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT,
        )
        val track = AudioTrack(
            attributes, format, maxOf(min, block.size * 4),
            AudioTrack.MODE_STREAM, AudioManager.AUDIO_SESSION_ID_GENERATE,
        )
        try {
            track.play()
            val scape = Soundscape(RATE)
            val levels = mutableMapOf<String, Float>()
            var gain = 0f
            while (running) {
                // Glide towards the sliders so changes never click.
                val target = mix
                for (name in target.keys + levels.keys) {
                    val from = levels[name] ?: 0f
                    levels[name] = from + ((target[name] ?: 0f) - from) * 0.35f
                }
                levels.entries.removeAll { it.value < 0.003f && it.key !in target }

                val now = System.currentTimeMillis()
                if (endsAt in 1..now && fadeFrom == 0L) fadeFrom = now
                val goal = if (fadeFrom == 0L) 1f
                else (1f - (now - fadeFrom) / FADE_MS.toFloat()).coerceIn(0f, 1f)
                if (fadeFrom != 0L && goal <= 0f) break
                val from = gain
                gain += (goal - gain).coerceIn(-0.1f, 0.1f)
                val to = gain
                val frames = block.size / 2
                scape.render(block, levels) { i -> from + (to - from) * i / frames }
                if (track.write(block, 0, block.size) < 0) break
            }
        } finally {
            runCatching { track.stop() }
            track.release()
            if (running) stop(applicationContext)
        }
    }

    override fun onDestroy() {
        running = false
        worker?.join(1000)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focus?.let {
                (getSystemService(Context.AUDIO_SERVICE) as AudioManager).abandonAudioFocusRequest(it)
            }
        }
        wakeLock?.let { if (it.isHeld) it.release() }
        instance = null
        endsAt = 0
        fadeFrom = 0
        SleepHub.changed()
        super.onDestroy()
    }

    companion object {
        private const val RATE = 44_100
        private const val FADE_MS = 45_000L

        @Volatile
        private var instance: SoundscapeService? = null

        @Volatile
        private var mix: Map<String, Float> = emptyMap()

        @Volatile
        private var endsAt = 0L

        @Volatile
        private var fadeFrom = 0L

        /** Starts or re-mixes. [minutes] null keeps the timer; 0 = no timer. */
        fun play(context: Context, levels: Map<String, Float>, minutes: Int?) {
            mix = levels.filter { it.key in Soundscape.NAMES && it.value > 0f }
            if (mix.isEmpty()) return stop(context)
            fadeFrom = 0
            if (minutes != null) {
                endsAt = if (minutes <= 0) 0 else System.currentTimeMillis() + minutes * 60_000L
            }
            if (instance == null) {
                val intent = Intent(context, SoundscapeService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            }
            SleepHub.changed()
        }

        fun fadeOut() {
            if (instance != null && fadeFrom == 0L) fadeFrom = System.currentTimeMillis()
        }

        fun stop(context: Context) {
            if (instance == null) return
            context.stopService(Intent(context, SoundscapeService::class.java))
        }

        fun status(): JSONObject? {
            if (instance == null) return null
            return JSONObject()
                .put("mix", JSONObject(mix.mapValues { it.value.toDouble() }))
                .put("endsAt", endsAt)
                .put("fading", fadeFrom != 0L)
        }
    }
}
