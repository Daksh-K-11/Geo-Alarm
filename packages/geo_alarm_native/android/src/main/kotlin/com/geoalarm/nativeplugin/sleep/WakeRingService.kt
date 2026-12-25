package com.geoalarm.nativeplugin.sleep

import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.util.Log
import com.geoalarm.nativeplugin.Headset
import kotlin.math.ceil

/**
 * Makes the noise. Needs no Flutter engine: the ring screen is only a view of
 * the state in [SleepStore], so the alarm sounds even if the UI cannot start.
 */
class WakeRingService : Service() {

    private val handler = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var fallback: ToneGenerator? = null
    private var vibrator: Vibrator? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var focus: AudioFocusRequest? = null
    private var current: WakeAlarm? = null
    private var startedAt = 0L

    /** Where the sound goes now. */
    private enum class Route { SPEAKER, EARPHONES, SILENT }
    private var route = Route.SPEAKER
    private var watchingDevices = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val store = SleepStore.of(this)
        val ring = store.ring
        val alarm = ring?.optJSONObject("alarm")?.let { WakeAlarm(it) }
        val snoozes = ring?.optInt("snoozes") ?: 0

        // Must happen even with nothing to ring: Android crashes an app whose
        // startForegroundService() is not answered.
        goForeground(alarm ?: WakeAlarm(org.json.JSONObject().put("id", "none")), snoozes)
        if (alarm == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        silence()
        current = alarm
        startedAt = System.currentTimeMillis()
        val limit = WakeController.limitMs(store, alarm)
        wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "GeoAlarm::WakeRing")
            .apply { acquire(limit + 60_000L) }
        lightScreenIfLocked()
        handler.postDelayed({ WakeController.timedOut(applicationContext) }, limit)
        startSound(alarm, routeFor(alarm, Headset.find(this)))
        startVibration(alarm)
        watchDevices(alarm)
        SleepHub.changed()
        return START_STICKY // killed for memory: come back and keep ringing
    }

    /**
     * After a reboot the app cannot open before the first unlock, so nothing
     * would switch the screen on. Show the lock screen with its Stop button.
     */
    @Suppress("DEPRECATION")
    private fun lightScreenIfLocked() {
        if (SleepHub.userUnlocked(this)) return
        try {
            (getSystemService(Context.POWER_SERVICE) as PowerManager).newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
                "GeoAlarm::WakeScreen",
            ).acquire(60_000L)
        } catch (error: Exception) {
            Log.w(TAG, "Could not light the screen", error)
        }
    }

    private fun goForeground(alarm: WakeAlarm, snoozes: Int) {
        val notification = WakeNotifications.ringing(this, alarm, snoozes)
        try {
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> startForeground(
                    WakeNotifications.ID_RING, notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SYSTEM_EXEMPTED,
                )
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> startForeground(
                    WakeNotifications.ID_RING, notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
                else -> startForeground(WakeNotifications.ID_RING, notification)
            }
        } catch (error: Exception) {
            // systemExempted needs exact-alarm access; without it (or on a
            // sticky restart) media playback is the honest description too.
            Log.w(TAG, "startForeground fell back", error)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startForeground(
                        WakeNotifications.ID_RING, notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                    )
                }
            } catch (again: Exception) {
                Log.e(TAG, "Ringing without foreground status", again)
            }
        }
    }

    // ---- sound ------------------------------------------------------------

    /**
     * The alarm stream always plays on the speaker too, so a ring meant for
     * earphones goes out as media, which follows the headset.
     */
    private fun attributes(): AudioAttributes = AudioAttributes.Builder()
        .setUsage(
            if (route == Route.EARPHONES) AudioAttributes.USAGE_MEDIA else AudioAttributes.USAGE_ALARM,
        )
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    private fun routeFor(alarm: WakeAlarm, headset: AudioDeviceInfo?): Route = when {
        alarm.output == WakeAlarm.SPEAKER -> Route.SPEAKER
        headset != null -> Route.EARPHONES
        alarm.output == WakeAlarm.EARPHONES_ONLY -> Route.SILENT
        else -> Route.SPEAKER
    }

    /** Earphones pulled out or put in while it rings: follow at once. */
    private val devices = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>) = reroute()
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) = reroute()
    }

    /** Arrives before the device is gone; without it media would blare out. */
    private val unplugged = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (route == Route.EARPHONES) stopSound()
            handler.postDelayed({ reroute(force = true) }, 700)
        }
    }

    private fun watchDevices(alarm: WakeAlarm) {
        if (alarm.output == WakeAlarm.SPEAKER || watchingDevices) return
        watchingDevices = true
        (getSystemService(Context.AUDIO_SERVICE) as AudioManager)
            .registerAudioDeviceCallback(devices, handler)
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(unplugged, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(unplugged, filter)
        }
    }

    private fun unwatchDevices() {
        if (!watchingDevices) return
        watchingDevices = false
        (getSystemService(Context.AUDIO_SERVICE) as AudioManager)
            .unregisterAudioDeviceCallback(devices)
        runCatching { unregisterReceiver(unplugged) }
    }

    private fun reroute(force: Boolean = false) {
        val alarm = current ?: return
        val next = routeFor(alarm, Headset.find(this))
        if (next == route && !(force && player == null && next != Route.SILENT)) return
        stopSound()
        startSound(alarm, next)
        if (next == Route.SILENT) buzz(alarm)
    }

    private fun startSound(alarm: WakeAlarm, to: Route) {
        route = to
        if (alarm.toneSource == "none" || to == Route.SILENT) return
        requestFocus()
        setVolume(alarm)
        player = openPlayer(alarm)
        if (player == null) {
            Log.e(TAG, "No tone could be opened; using the tone generator")
            fallback = runCatching {
                ToneGenerator(
                    if (route == Route.EARPHONES) AudioManager.STREAM_MUSIC else AudioManager.STREAM_ALARM,
                    if (route == Route.EARPHONES) 40 else 100,
                ).also {
                    it.startTone(ToneGenerator.TONE_CDMA_EMERGENCY_RINGBACK)
                }
            }.getOrNull()
        }
        handler.post(volumeTick)
    }

    private fun openPlayer(alarm: WakeAlarm): MediaPlayer? {
        val sources = listOf<(MediaPlayer) -> Unit>(
            { p ->
                when (alarm.toneSource) {
                    "file" -> p.setDataSource(requireNotNull(alarm.tonePath))
                    "device" -> p.setDataSource(this, defaultTone())
                    else -> asset(p, requireNotNull(alarm.tonePath))
                }
            },
            { p -> asset(p, "assets/sounds/classic.wav") },
            { p -> p.setDataSource(this, defaultTone()) },
        )
        for (source in sources) {
            val p = MediaPlayer()
            try {
                p.setAudioAttributes(attributes())
                if (route == Route.EARPHONES && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    Headset.find(this)?.let { p.preferredDevice = it }
                }
                source(p)
                p.isLooping = true
                p.setVolume(0f, 0f)
                p.prepare()
                p.start()
                return p
            } catch (error: Exception) {
                Log.w(TAG, "Tone failed, trying the next", error)
                p.release()
            }
        }
        return null
    }

    private fun asset(p: MediaPlayer, path: String) {
        assets.openFd("flutter_assets/$path").use {
            p.setDataSource(it.fileDescriptor, it.startOffset, it.length)
        }
    }

    private fun defaultTone(): Uri =
        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)

    /** Gentle rise, and a dip while a puzzle is being solved. */
    private val volumeTick = object : Runnable {
        override fun run() {
            val alarm = current ?: return
            val now = System.currentTimeMillis()
            val ramp = alarm.rampSeconds * 1000f
            val t = if (ramp <= 0) 1f else ((now - startedAt) / ramp).coerceIn(0f, 1f)
            var v = 0.03f + 0.97f * t * t // loudness is felt logarithmically
            if (now < quietUntil) v = minOf(v, 0.12f)
            // On the phone: noticeable, but not into somebody's ear.
            if (inCall()) v = minOf(v, 0.08f)
            runCatching { player?.setVolume(v, v) }
            // With a puzzle set, the volume keys are not a way out.
            if (alarm.hasPuzzle && route == Route.SPEAKER) setVolume(alarm)
            handler.postDelayed(this, 500)
        }
    }

    private fun inCall(): Boolean = runCatching {
        val mode = (getSystemService(Context.AUDIO_SERVICE) as AudioManager).mode
        mode == AudioManager.MODE_IN_CALL || mode == AudioManager.MODE_IN_COMMUNICATION
    }.getOrDefault(false)

    private fun setVolume(alarm: WakeAlarm) {
        if (route == Route.EARPHONES) raiseMediaVolume() else setAlarmVolume(alarm)
    }

    /** In earphones: the listener's own volume, but never too low to hear. */
    private fun raiseMediaVolume() {
        runCatching {
            val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
            val floor = ceil(max * EARPHONE_FLOOR).toInt().coerceIn(1, max)
            val now = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
            if (now >= floor) return
            val store = SleepStore.of(this)
            if (store.savedMediaVolume < 0) store.savedMediaVolume = now
            audio.setStreamVolume(AudioManager.STREAM_MUSIC, floor, 0)
        }
    }

    private fun setAlarmVolume(alarm: WakeAlarm) {
        runCatching {
            val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = audio.getStreamMaxVolume(AudioManager.STREAM_ALARM)
            val target = ceil(max * alarm.volume / 100.0).toInt().coerceIn(1, max)
            val now = audio.getStreamVolume(AudioManager.STREAM_ALARM)
            if (now == target) return
            val store = SleepStore.of(this)
            if (store.savedVolume < 0) store.savedVolume = now
            audio.setStreamVolume(AudioManager.STREAM_ALARM, target, 0)
        }
    }

    private fun requestFocus() {
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(attributes()).build().also { audio.requestAudioFocus(it) }
        }
    }

    // ---- vibration --------------------------------------------------------

    private fun startVibration(alarm: WakeAlarm) {
        if (route == Route.SILENT) return buzz(alarm)
        if (alarm.vibration.isEmpty()) return
        // Joins in once the sound has risen, or at once if there is none.
        val delay = if (alarm.toneSource == "none") 0L else alarm.rampSeconds * 1000L
        handler.postDelayed({ buzz(alarm) }, delay)
    }

    /** With no earphones to ring in, vibration is all there is: never none. */
    private fun buzz(alarm: WakeAlarm) {
        if (vibrator != null) return
        val pattern = alarm.vibration.takeIf { it.isNotEmpty() } ?: longArrayOf(0, 500, 500)
        @Suppress("DEPRECATION")
        vibrator = (getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator)
            ?.also { Haptics.repeat(it, pattern) }
    }

    // -----------------------------------------------------------------------

    private fun stopSound() {
        handler.removeCallbacks(volumeTick)
        runCatching { player?.stop() }
        player?.release()
        player = null
        fallback?.release()
        fallback = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focus?.let {
                (getSystemService(Context.AUDIO_SERVICE) as AudioManager).abandonAudioFocusRequest(it)
            }
            focus = null
        }
    }

    private fun silence() {
        handler.removeCallbacksAndMessages(null)
        unwatchDevices()
        stopSound()
        vibrator?.cancel()
        vibrator = null
        quietUntil = 0
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
    }

    override fun onDestroy() {
        silence()
        current = null
        instance = null
        restoreVolume(this)
        super.onDestroy()
    }

    companion object {
        private const val TAG = "GeoAlarmWake"

        /** Stays under Android's hearing-safety threshold. */
        private const val EARPHONE_FLOOR = 0.4

        @Volatile
        private var instance: WakeRingService? = null

        val running: Boolean get() = instance != null

        /** Until when the ring stays soft (a puzzle is being solved). */
        @Volatile
        private var quietUntil = 0L

        fun quietFor(ms: Long) {
            if (instance != null) quietUntil = System.currentTimeMillis() + ms.coerceIn(0, 60_000)
        }

        /** Puts the volumes back, also after a crash mid-ring. */
        fun restoreVolume(context: Context) {
            val store = SleepStore.of(context)
            restore(context, AudioManager.STREAM_ALARM, store.savedVolume)
            restore(context, AudioManager.STREAM_MUSIC, store.savedMediaVolume)
            if (store.savedVolume >= 0) store.savedVolume = -1
            if (store.savedMediaVolume >= 0) store.savedMediaVolume = -1
        }

        private fun restore(context: Context, stream: Int, previous: Int) {
            if (previous < 0) return
            runCatching {
                (context.getSystemService(Context.AUDIO_SERVICE) as AudioManager)
                    .setStreamVolume(stream, previous, 0)
            }
        }
    }
}

internal object Haptics {
    private val alarm: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ALARM).build()

    fun repeat(vibrator: Vibrator, pattern: LongArray) = play(vibrator, pattern, 0)
    fun buzz(vibrator: Vibrator, pattern: LongArray) = play(vibrator, pattern, -1)

    private fun play(vibrator: Vibrator, pattern: LongArray, loop: Int) {
        if (!vibrator.hasVibrator()) return
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(VibrationEffect.createWaveform(pattern, loop), alarm)
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(pattern, loop, alarm)
            }
        }
    }
}
