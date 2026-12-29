package com.geoalarm.nativeplugin.sleep

import android.Manifest
import android.annotation.SuppressLint
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import android.os.Vibrator
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileWriter
import java.util.Locale

/**
 * Records one night: movement (accelerometer, phone on the mattress) and, if
 * the user turned it on, sound (microphone).
 *
 * Every 30 s epoch is appended to a file at once, so a crash or an empty
 * battery loses at most half a minute, never the night. Audio is analysed in
 * memory; only short clips of detected sounds are written, and only if the
 * user asked for them. Nothing leaves the phone.
 */
class SleepTrackService : Service() {

    private lateinit var thread: HandlerThread
    private lateinit var handler: Handler
    private var wakeLock: PowerManager.WakeLock? = null
    private var listener: NightListener? = null

    private val meter = MotionMeter()
    private val detector = SleepDetector(EPOCH_SECONDS)
    private var id = ""
    private var startedAt = 0L
    private var soundWanted = false
    private var ignoreMotionUntil = 0L
    private var fadedSound = false
    private val snores = ArrayDeque<Long>()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val session = SleepStore.of(this).tracking
        id = session?.optString("id").orEmpty()
        startedAt = session?.optLong("startedAt") ?: System.currentTimeMillis()
        soundWanted = session?.optBoolean("sound") == true && canRecord()

        if (!goForeground() || session == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (instance === this) return START_STICKY
        instance = this
        activity.clear()
        val soFar = File(SleepStore.of(this).sessionDir(id), "epochs.csv")
        if (soFar.exists()) {
            try {
                soFar.useLines { detector.replay(it) }
                asleep = detector.asleep
                fadedSound = detector.asleep
            } catch (error: Exception) {
                Log.w(TAG, "Could not replay the night so far", error)
            }
        }

        thread = HandlerThread("sleep-tracker").apply { start() }
        handler = Handler(thread.looper)
        // No timeout: a night is as long as it is. Released in onDestroy.
        @SuppressLint("WakelockTimeout")
        wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "GeoAlarm::SleepTracker")
            .apply { acquire() }

        val sensors = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
            sensors.registerListener(motion, it, 100_000, handler)
        }
        if (soundWanted) {
            listener = NightListener(this, SleepStore.of(this).sessionDir(id), ::onSound)
                .also { it.start() }
        }
        handler.postDelayed(epoch, EPOCH_MS)
        SleepHub.changed()
        return START_STICKY
    }

    private fun canRecord() =
        checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun goForeground(): Boolean {
        val notification = WakeNotifications.tracking(this, startedAt, soundWanted)
        fun start(type: Int) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(WakeNotifications.ID_TRACKING, notification, type)
            } else {
                startForeground(WakeNotifications.ID_TRACKING, notification)
            }
        }
        val mic = if (soundWanted && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
        } else 0
        val base = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH
        } else 0
        return try {
            start(base or mic)
            true
        } catch (error: Exception) {
            // Restarted by the system in the background: Android forbids the
            // microphone there. Movement alone still gives a night.
            Log.w(TAG, "Foreground start without microphone", error)
            soundWanted = false
            try {
                start(base)
                true
            } catch (again: Exception) {
                Log.e(TAG, "Cannot track", again)
                false
            }
        }
    }

    private val motion = object : SensorEventListener {
        override fun onSensorChanged(e: SensorEvent) {
            val now = SystemClock.elapsedRealtime()
            if (now < ignoreMotionUntil) return // our own vibration
            meter.sample(
                e.timestamp / 1_000_000,
                e.values[0].toDouble(), e.values[1].toDouble(), e.values[2].toDouble(),
            )
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
    }

    private val epoch = object : Runnable {
        override fun run() {
            handler.postDelayed(this, EPOCH_MS)
            val (sum, peak) = meter.take()
            val level = listener?.takeLevel()
            append(
                "epochs.csv",
                String.format(
                    Locale.US, "%d,%.2f,%.2f,%s,%s", System.currentTimeMillis(), sum, peak,
                    level?.first?.let { "%.0f".format(Locale.US, it) } ?: "",
                    level?.second?.let { "%.0f".format(Locale.US, it) } ?: "",
                ),
            )
            detector.add(sum)
            asleep = detector.asleep
            synchronized(activity) {
                activity.addLast(sum)
                while (activity.size > 120) activity.removeFirst()
            }
            if (detector.asleep && !fadedSound &&
                SleepStore.of(this@SleepTrackService).settings.optBoolean("fadeOnSleep", true)
            ) {
                fadedSound = true
                SoundscapeService.fadeOut()
            }
            smartWake()
            if (batteryCritical()) {
                Log.w(TAG, "Battery nearly empty; saving it for the alarm")
                stop(applicationContext, "battery")
                return
            }
            SleepHub.changed()
        }
    }

    /** Inside an alarm's smart window, rings at the first sign of stirring. */
    private fun smartWake() {
        val store = SleepStore.of(this)
        if (store.ring != null) return
        val light = detector.isLightNow()
        val now = System.currentTimeMillis()
        for (alarm in store.alarms()) {
            if (alarm.smartMinutes <= 0) continue
            val at = WakeScheduler.nextRing(store, alarm, now) ?: continue
            if (now < at - alarm.smartMinutes * 60_000L || at - now < 45_000L) continue
            // The window must not open on someone who has just gone to bed.
            if (now - startedAt < MIN_SLEEP_BEFORE_SMART_MS) continue
            if (!light) {
                watched.merge("${alarm.id}@$at", 1, Int::plus)
                continue
            }
            // Found: whatever delays the ring now, it must not be silenced.
            watched.remove("${alarm.id}@$at")
            Log.i(TAG, "Light sleep in the smart window; ringing early")
            WakeScheduler.fireEarly(this, alarm.id, at)
            return
        }
    }

    /** Epochs without light sleep, per alarm and the time it is set for. */
    private val watched = java.util.concurrent.ConcurrentHashMap<String, Int>()

    private fun onSound(event: SoundClassifier.Event, clip: String?) {
        append(
            "events.csv",
            "${event.startMs},${event.endMs - event.startMs},${event.kind.name.lowercase()}," +
                "${"%.0f".format(Locale.US, event.peakDb)},${clip.orEmpty()}",
        )
        if (event.kind != SoundClassifier.Kind.SNORE) return
        // Steady snoring for a while: a short buzz often makes people turn.
        snores.addLast(event.endMs)
        while (snores.isNotEmpty() && event.endMs - snores.first() > 5 * 60_000L) snores.removeFirst()
        if (snores.size >= 4 && SleepStore.of(this).settings.optBoolean("snoreNudge")) {
            snores.clear()
            ignoreMotionUntil = SystemClock.elapsedRealtime() + 3_000
            @Suppress("DEPRECATION")
            (getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator)
                ?.let { Haptics.buzz(it, longArrayOf(0, 250, 150, 250)) }
        }
    }

    private fun batteryCritical(): Boolean {
        val state = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return false
        val level = state.getIntExtra(BatteryManager.EXTRA_LEVEL, 100) * 100 /
            state.getIntExtra(BatteryManager.EXTRA_SCALE, 100).coerceAtLeast(1)
        return level <= 7 && state.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) == 0
    }

    private fun append(name: String, line: String) {
        try {
            val dir = SleepStore.of(this).sessionDir(id).apply { mkdirs() }
            synchronized(FILE_LOCK) {
                FileWriter(File(dir, name), true).use { it.append(line).append('\n') }
            }
        } catch (error: Exception) {
            Log.e(TAG, "Could not write $name", error)
        }
    }

    override fun onDestroy() {
        (getSystemService(Context.SENSOR_SERVICE) as SensorManager).unregisterListener(motion)
        listener?.stop()
        if (::handler.isInitialized) handler.removeCallbacksAndMessages(null)
        if (::thread.isInitialized) thread.quitSafely()
        wakeLock?.let { if (it.isHeld) it.release() }
        if (instance === this) instance = null
        SleepHub.changed()
        super.onDestroy()
    }

    companion object {
        private const val TAG = "GeoAlarmSleep"
        const val EPOCH_SECONDS = 30
        private const val EPOCH_MS = EPOCH_SECONDS * 1000L
        private const val MIN_SLEEP_BEFORE_SMART_MS = 90 * 60_000L
        private val FILE_LOCK = Any()

        @Volatile
        private var instance: SleepTrackService? = null

        @Volatile
        private var asleep = false
        private val activity = ArrayDeque<Double>()

        /** "Only in light sleep", and there was none: see [SmartWake]. */
        fun staysSilent(alarm: WakeAlarm, occurrence: Long): Boolean {
            val live = instance ?: return false
            return alarm.smartOnly && SmartWake.staysSilent(
                live.watched["${alarm.id}@$occurrence"] ?: 0,
                alarm.smartMinutes, live.detector.seesMovement,
            )
        }

        /** Starts a night. Call with the app on screen (microphone rules). */
        fun start(context: Context, sound: Boolean) {
            val store = SleepStore.of(context)
            if (store.tracking != null && instance != null) return
            recover(context)
            val now = System.currentTimeMillis()
            asleep = false
            store.tracking = JSONObject()
                .put("id", "night-$now").put("startedAt", now).put("sound", sound)
            try {
                val intent = Intent(context, SleepTrackService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (error: Exception) {
                store.tracking = null
                throw error
            }
            WakeNotifications.cancelBedtime(context)
            SleepHub.changed()
        }

        /** Ends the night and leaves it for the app to analyse. */
        fun stop(context: Context, reason: String) {
            val store = SleepStore.of(context)
            val session = store.tracking ?: return
            store.tracking = null
            finish(store, session, System.currentTimeMillis(), reason)
            context.stopService(Intent(context, SleepTrackService::class.java))
            SoundscapeService.stop(context)
            SleepHub.changed()
        }

        /** Closes a night whose service died and was not restarted. */
        fun recover(context: Context) {
            val store = SleepStore.of(context)
            val session = store.tracking ?: return
            if (instance != null) return
            store.tracking = null
            val last = File(store.sessionDir(session.getString("id")), "epochs.csv")
                .takeIf { it.exists() }?.useLines { it.lastOrNull() }
                ?.substringBefore(',')?.toLongOrNull()
            finish(store, session, last ?: session.getLong("startedAt"), "interrupted")
        }

        private fun finish(store: SleepStore, session: JSONObject, end: Long, reason: String) {
            val dir = store.sessionDir(session.getString("id")).apply { mkdirs() }
            File(dir, "meta.json").writeText(
                JSONObject()
                    .put("id", session.getString("id"))
                    .put("startedAt", session.getLong("startedAt"))
                    .put("endedAt", end)
                    .put("sound", session.optBoolean("sound"))
                    .put("reason", reason).toString(),
            )
        }

        fun status(store: SleepStore): JSONObject? {
            val session = store.tracking ?: return null
            return JSONObject(session.toString())
                .put("running", instance != null)
                .put("asleep", asleep)
                .put("listening", instance?.listener != null)
                .put("activity", synchronized(activity) { JSONArray(activity.toList()) })
        }

        /** Finished nights not yet taken over by the app. */
        fun finished(store: SleepStore): JSONArray {
            val out = JSONArray()
            store.sessionsDir().listFiles().orEmpty().sorted().forEach { dir ->
                val meta = File(dir, "meta.json").takeIf { it.exists() } ?: return@forEach
                runCatching {
                    fun text(name: String) =
                        File(dir, name).takeIf { it.exists() }?.readText().orEmpty()
                    out.put(
                        JSONObject(meta.readText())
                            .put("dir", dir.absolutePath)
                            .put("epochs", text("epochs.csv"))
                            .put("events", text("events.csv")),
                    )
                }
            }
            return out
        }

        /**
         * Clips whose night was deleted from the journal (the app may have been
         * closed before it could delete them). Folders touched in the last hour,
         * being recorded or not yet collected are left alone.
         */
        fun dropOrphans(store: SleepStore, keep: Set<String>) {
            val running = store.tracking?.optString("id")
            val recent = System.currentTimeMillis() - 60 * 60_000L
            for (dir in store.sessionsDir().listFiles().orEmpty()) {
                if (!dir.isDirectory || dir.name == running || dir.name in keep) continue
                if (File(dir, "meta.json").exists() || File(dir, "epochs.csv").exists()) continue
                if (dir.lastModified() < recent) dir.deleteRecursively()
            }
        }

        /** The app has saved the night; only its sound clips stay on disk. */
        fun forget(store: SleepStore, id: String) {
            val dir = store.sessionDir(id)
            for (name in listOf("meta.json", "epochs.csv", "events.csv")) File(dir, name).delete()
            if (dir.list().isNullOrEmpty()) dir.delete()
        }
    }

    // ---- microphone -------------------------------------------------------

    private class NightListener(
        private val context: Context,
        private val dir: File,
        private val onEvent: (SoundClassifier.Event, String?) -> Unit,
    ) {
        @Volatile
        private var running = false
        private var worker: Thread? = null
        private var sum = 0.0
        private var count = 0
        private var loudest = -90.0

        /** (average, loudest) dB since the last call. */
        fun takeLevel(): Pair<Double, Double>? = synchronized(this) {
            if (count == 0) return null
            val result = sum / count to loudest
            sum = 0.0; count = 0; loudest = -90.0
            result
        }

        fun start() {
            running = true
            worker = Thread(::loop, "sleep-listener").apply { start() }
        }

        fun stop() {
            running = false
            worker?.join(1500)
        }

        @SuppressLint("MissingPermission") // checked in onStartCommand
        private fun loop() {
            val min = AudioRecord.getMinBufferSize(
                RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
            )
            val record = try {
                AudioRecord(
                    MediaRecorder.AudioSource.MIC, RATE, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT, maxOf(min, RATE * 2),
                ).also {
                    check(it.state == AudioRecord.STATE_INITIALIZED) { "not initialised" }
                    it.startRecording()
                }
            } catch (error: Exception) {
                Log.e(TAG, "Microphone unavailable", error)
                return
            }
            val classifier = SoundClassifier(RATE)
            val keep = SleepStore.of(context).settings.optBoolean("keepClips", true)
            val clip = ClipBuffer(RATE)
            var saved = 0
            val frame = ShortArray(RATE / 10)

            fun close(event: SoundClassifier.Event?) {
                if (event != null) {
                    var name: String? = null
                    if (keep && saved < MAX_CLIPS) {
                        name = "clip_${event.startMs}.wav"
                        runCatching {
                            dir.mkdirs()
                            clip.writeWav(File(dir, name!!))
                            saved++
                        }.onFailure { name = null }
                    }
                    onEvent(event, name)
                }
                if (!classifier.active) clip.reset()
            }

            try {
                while (running) {
                    val n = record.read(frame, 0, frame.size)
                    if (n <= 0) {
                        if (n < 0) break
                        continue
                    }
                    val closed = classifier.frame(System.currentTimeMillis(), frame, n)
                    synchronized(this) {
                        sum += classifier.levelDb
                        count++
                        if (classifier.levelDb > loudest) loudest = classifier.levelDb
                    }
                    clip.add(frame, n, classifier.active)
                    if (closed != null || !classifier.active) close(closed)
                }
                close(classifier.finish())
            } finally {
                runCatching { record.stop() }
                record.release()
            }
        }

        private companion object {
            const val RATE = 16_000
            const val MAX_CLIPS = 40
        }
    }

    /** Keeps the start of the current sound: at most 12 s per clip. */
    private class ClipBuffer(private val rate: Int) {
        private val data = ShortArray(rate * 12)
        private var size = 0

        fun add(frame: ShortArray, n: Int, active: Boolean) {
            if (!active || size + n > data.size) return
            frame.copyInto(data, size, 0, n)
            size += n
        }

        fun reset() {
            size = 0
        }

        fun writeWav(file: File) {
            val bytes = java.nio.ByteBuffer.allocate(44 + size * 2)
                .order(java.nio.ByteOrder.LITTLE_ENDIAN)
            bytes.put("RIFF".toByteArray()).putInt(36 + size * 2).put("WAVEfmt ".toByteArray())
                .putInt(16).putShort(1).putShort(1).putInt(rate).putInt(rate * 2)
                .putShort(2).putShort(16).put("data".toByteArray()).putInt(size * 2)
            for (i in 0 until size) bytes.putShort(data[i])
            file.writeBytes(bytes.array())
        }
    }
}
