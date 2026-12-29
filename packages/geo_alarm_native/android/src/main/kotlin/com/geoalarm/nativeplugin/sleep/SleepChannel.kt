package com.geoalarm.nativeplugin.sleep

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.Executors
import kotlin.math.sqrt

/**
 * The Dart side of the sleep engine. `snapshot` returns the whole state, and
 * the event channel pings whenever it changed; commands return nothing.
 */
class SleepChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val methods = MethodChannel(messenger, "com.geoalarm.app/sleep")
    private val events = EventChannel(messenger, "com.geoalarm.app/sleep_events")
    private val shakes = EventChannel(messenger, "com.geoalarm.app/shakes")
    private var listener: (() -> Unit)? = null
    private val shakeStream = ShakeStream(context)
    private val main = Handler(Looper.getMainLooper())

    /** Names and icons of installed apps take too long for the main thread. */
    private val worker = Executors.newSingleThreadExecutor()

    init {
        methods.setMethodCallHandler(this)
        shakes.setStreamHandler(shakeStream)
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                listener = { sink.success(null) }.also { SleepHub.add(it) }
            }

            override fun onCancel(arguments: Any?) = unlisten()
        })
    }

    private fun unlisten() {
        listener?.let { SleepHub.remove(it) }
        listener = null
    }

    fun dispose() {
        unlisten()
        worker.shutdown()
        shakeStream.onCancel(null)
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        shakes.setStreamHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val store = SleepStore.of(context)
        fun id() = requireNotNull(call.argument<String>("id"))
        try {
            when (call.method) {
                "snapshot" -> return result.success(SleepHub.snapshot(context))
                // App start: pick up whatever a kill or reboot left behind.
                "restore" -> {
                    SleepTrackService.recover(context)
                    WakeScheduler.recoverMissed(context, mayRing = false)
                    WakeScheduler.sync(context)
                }
                "saveAlarm" -> {
                    val alarm = WakeAlarm(JSONObject(requireNotNull(call.argument<String>("alarm"))))
                    require(alarm.id.isNotEmpty())
                    store.saveAlarm(alarm)
                    // Just changed: the next notification counts.
                    if (alarm.isApp) {
                        store.setFired(alarm.id, 0)
                        NotifyListener.instance?.noteShowing()
                    }
                    if (!alarm.enabled) dropSnooze(store, alarm.id)
                    WakeScheduler.sync(context)
                }
                "deleteAlarm" -> {
                    dropSnooze(store, id())
                    store.deleteAlarm(id())
                    WakeScheduler.sync(context)
                }
                "saveSettings" -> {
                    store.settings = JSONObject(requireNotNull(call.argument<String>("settings")))
                    WakeScheduler.sync(context)
                }
                "skipNext" -> WakeController.skipNext(context, id())
                "snooze" -> return result.success(WakeController.snooze(context))
                "stop" -> WakeController.stop(context)
                "stopSnoozed" -> WakeController.stopSnoozed(context, id())
                "confirmUp" -> WakeController.confirmUp(context)
                "quiet" -> WakeRingService.quietFor((call.argument<Number>("ms") ?: 0).toLong())
                "startTracking" ->
                    SleepTrackService.start(context, call.argument<Boolean>("sound") ?: false)
                "stopTracking" -> SleepTrackService.stop(context, "user")
                "finishedNights" ->
                    return result.success(SleepTrackService.finished(store).toString())
                "forgetNight" -> SleepTrackService.forget(store, id())
                "deleteClips" -> store.sessionDir(id()).deleteRecursively()
                "deleteClip" -> {
                    // Only ever a file directly inside a night's own folder.
                    val file = java.io.File(requireNotNull(call.argument<String>("path"))).canonicalFile
                    val root = store.sessionsDir().canonicalFile
                    require(file.parentFile?.parentFile == root)
                    file.delete()
                }
                "dropOrphanClips" -> SleepTrackService.dropOrphans(
                    store, call.argument<List<String>>("keep").orEmpty().toSet(),
                )
                "playSound" -> SoundscapeService.play(
                    context,
                    call.argument<Map<String, Number>>("mix").orEmpty()
                        .mapValues { it.value.toFloat() },
                    call.argument<Number>("minutes")?.toInt(),
                )
                "stopSound" -> SoundscapeService.stop(context)
                "takeLaunchAction" -> {
                    val action = SleepHub.launchAction
                    SleepHub.launchAction = null
                    return result.success(action)
                }
                "setAppConsent" -> {
                    store.appConsent = call.argument<Boolean>("agreed") ?: false
                    WakeScheduler.sync(context)
                }
                "openAppAccess" -> return result.success(openAppAccess())
                "tryAppAlarm" -> return NotifyAccess.tryOut(
                    context,
                    WakeAlarm(JSONObject(requireNotNull(call.argument<String>("alarm")))),
                ) { result.success(it) }
                "installedApps" -> {
                    // Which apps somebody has is personal: not before they agreed.
                    require(store.appConsent)
                    return inBackground(result) { InstalledApps.list(context) }
                }
                "appIcon" -> {
                    val name = requireNotNull(call.argument<String>("package"))
                    return inBackground(result) { InstalledApps.icon(context, name) }
                }
                "eraseAll" -> {
                    if (store.ring != null) WakeController.stop(context)
                    store.tracking = null
                    context.stopService(
                        android.content.Intent(context, SleepTrackService::class.java),
                    )
                    SoundscapeService.stop(context)
                    WakeScheduler.cancelCheck(context)
                    for (snoozed in store.snoozedIds()) WakeScheduler.cancelSnooze(context, snoozed)
                    for (scheduled in store.scheduledIds()) WakeScheduler.cancelFire(context, scheduled)
                    WakeNotifications.cancelAll(context)
                    store.clear()
                    WakeScheduler.sync(context)
                }
                else -> return result.notImplemented()
            }
            result.success(null)
        } catch (error: Exception) {
            result.error("sleep", error.message, null)
        }
    }

    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            val answer = runCatching(work)
            main.post {
                answer.fold(result::success) { result.error("sleep", it.message, null) }
            }
        }
    }

    private fun openAppAccess(): Boolean =
        NotifyAccess.settingsIntents(context).any { intent ->
            runCatching {
                context.startActivity(intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
            }.isSuccess
        }

    private fun dropSnooze(store: SleepStore, id: String) {
        if (store.snooze(id) == null) return
        store.setSnooze(id, null)
        WakeScheduler.cancelSnooze(context, id)
        WakeNotifications.cancelSnoozed(context, id)
    }

    /** One event per firm shake, for the "shake it off" puzzle. */
    private class ShakeStream(private val context: Context) :
        EventChannel.StreamHandler, SensorEventListener {
        private var sink: EventChannel.EventSink? = null
        private var last = 0L

        private val manager get() =
            context.getSystemService(Context.SENSOR_SERVICE) as SensorManager

        override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
            sink = events
            val sensor = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            if (sensor == null) {
                events.error("no_sensor", "No accelerometer", null)
            } else {
                manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME)
            }
        }

        override fun onCancel(arguments: Any?) {
            manager.unregisterListener(this)
            sink = null
        }

        override fun onSensorChanged(e: SensorEvent) {
            val g = sqrt(
                e.values[0] * e.values[0] + e.values[1] * e.values[1] + e.values[2] * e.values[2],
            ) / SensorManager.GRAVITY_EARTH
            val now = System.currentTimeMillis()
            if (g > 2.2f && now - last > 250) {
                last = now
                sink?.success(null)
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
    }
}
