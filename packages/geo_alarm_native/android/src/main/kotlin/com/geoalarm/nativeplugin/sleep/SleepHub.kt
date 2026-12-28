package com.geoalarm.nativeplugin.sleep

import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.UserManager
import org.json.JSONArray
import org.json.JSONObject

/** Tells every attached Flutter engine that something changed. */
object SleepHub {
    private val main = Handler(Looper.getMainLooper())
    private val listeners = mutableSetOf<() -> Unit>()

    /** Set by a widget / notification tap, taken once by the UI. */
    @Volatile
    var launchAction: String? = null

    fun add(listener: () -> Unit) = main.post { listeners += listener }
    fun remove(listener: () -> Unit) = main.post { listeners -= listener }
    fun changed() = main.post { listeners.toList().forEach { it() } }

    /** The complete state the UI renders, as one JSON document. */
    fun snapshot(context: Context): String {
        val store = SleepStore.of(context)
        val now = System.currentTimeMillis()
        val alarms = JSONArray()
        for (alarm in store.alarms()) {
            alarms.put(JSONObject(alarm.json.toString()).apply {
                WakeScheduler.nextRing(store, alarm, now)?.let { put("nextAt", it) }
                if (alarm.isApp) {
                    store.fired(alarm.id).takeIf { it > 0 }?.let { put("rangAt", it) }
                    put("missing", !InstalledApps.installed(context, alarm.appPackage))
                }
                store.snooze(alarm.id)?.takeIf { !it.optBoolean("queued") }?.let { put("snoozedUntil", it.optLong("until")) }
            })
        }
        // Naps leave the list once they ring; their snooze still counts.
        val snoozes = JSONArray()
        for (id in store.snoozedIds()) {
            store.snooze(id)?.takeIf { !it.optBoolean("queued") }?.let { snoozes.put(it) }
        }
        return JSONObject().apply {
            put("alarms", alarms)
            put("snoozes", snoozes)
            put("settings", store.settings)
            put("ring", store.ring ?: JSONObject.NULL)
            put("check", store.check ?: JSONObject.NULL)
            put("tracking", SleepTrackService.status(store) ?: JSONObject.NULL)
            put("silenced", totalSilence(context))
            put("exact", exactAllowed(context))
            put(
                "appAccess",
                JSONObject()
                    .put("supported", NotifyAccess.supported(context))
                    .put("granted", NotifyAccess.granted(context))
                    .put("consent", store.appConsent),
            )
            put("sound", SoundscapeService.status() ?: JSONObject.NULL)
        }.toString()
    }

    /** "Total silence" is the one Do Not Disturb mode that mutes alarms too. */
    private fun totalSilence(context: Context): Boolean = runCatching {
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
            .currentInterruptionFilter == NotificationManager.INTERRUPTION_FILTER_NONE
    }.getOrDefault(false)

    /** Android 12 lets the user take "Alarms & reminders" access away. */
    private fun exactAllowed(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S || runCatching {
            (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager).canScheduleExactAlarms()
        }.getOrDefault(true)

    fun userUnlocked(context: Context): Boolean =
        (context.getSystemService(Context.USER_SERVICE) as UserManager).isUserUnlocked
}
