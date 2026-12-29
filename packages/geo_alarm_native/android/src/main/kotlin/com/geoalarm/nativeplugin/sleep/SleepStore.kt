package com.geoalarm.nativeplugin.sleep

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * One alarm, as edited in the app: a wake alarm, a plain alarm, a reminder or
 * one set off by another app's notification (see [kind]). Backed by the JSON the UI wrote.
 */
class WakeAlarm(val json: JSONObject) {
    val id: String get() = json.getString("id")
    val label: String get() = json.optString("label")
    val enabled: Boolean get() = json.optBoolean("enabled", true)
    val hour: Int get() = json.optInt("hour").coerceIn(0, 23)
    val minute: Int get() = json.optInt("minute").coerceIn(0, 59)
    val days: Set<Int>
        get() = json.optJSONArray("days")
            ?.let { a -> (0 until a.length()).map { a.getInt(it) }.toSet() } ?: emptySet()

    /** `wake` (also what older data means), `alarm`, `reminder` or `app`. */
    val kind: String get() = json.optString("kind", WAKE)

    /** Only these know about sleep: smart wake, bedtime, ending the night. */
    val isWake: Boolean get() = kind != ALARM && kind != REMINDER && kind != APP
    val isReminder: Boolean get() = kind == REMINDER
    val note: String get() = json.optString("note")

    /** Rings when another app shows a notification, never at a time. */
    val isApp: Boolean get() = kind == APP
    private val trigger: JSONObject get() = json.optJSONObject("trigger") ?: JSONObject()
    val appPackage: String get() = trigger.optString("package")
    val appName: String get() = trigger.optString("name")

    /** Switches itself off after it rang. */
    val ringsOnce: Boolean get() = trigger.optBoolean("once")
    val rule: NotifyRule
        get() = trigger.let { t ->
            fun words(key: String) = t.optJSONArray(key)
                ?.let { a -> (0 until a.length()).map { a.optString(it) } }.orEmpty()
            fun minute(key: String) = t.optInt(key, -1).takeIf { it in 0..1439 }
            NotifyRule(
                match = t.optString("match"),
                words = words("words"),
                except = words("except"),
                exceptFrom = words("exceptFrom"),
                days = days,
                from = minute("from"),
                to = minute("to"),
                gapMinutes = t.optInt("gap", 5).coerceIn(0, 1440),
                calls = t.optBoolean("calls"),
            )
        }

    /** `yyyy-MM-dd`: rings once, on that day. */
    val date: String? get() = json.optString("date").takeIf { it.isNotEmpty() }

    /** `speaker`, `earphones` (loud without them) or `earphonesOnly`. */
    val output: String get() = json.optString("output", SPEAKER)

    /** A reminder that comes back until somebody presses Done. */
    val insists: Boolean get() = !isReminder || json.optBoolean("insist")
    val dateMillis: Long? get() = json.optLong("dateMillis", 0).takeIf { it > 0 }
    val isNap: Boolean get() = json.optBoolean("nap")
    val repeats: Boolean get() = days.isNotEmpty() && dateMillis == null && date == null
    val skipUntil: Long get() = json.optLong("skipUntil", 0)
    val smartMinutes: Int get() = if (isWake) json.optInt("smartMinutes", 0) else 0

    /**
     * Rings only if light sleep shows in the window before the set time.
     * See [SmartWake.staysSilent] for when it rings all the same.
     */
    val smartOnly: Boolean get() = smartMinutes > 0 && json.optBoolean("smartOnly")
    val toneSource: String get() = json.optString("toneSource", "bundled")
    val tonePath: String? get() = json.optString("tonePath").takeIf { it.isNotEmpty() }
    val rampSeconds: Int get() = json.optInt("rampSeconds", 30)
    val volume: Int get() = json.optInt("volume", 80).coerceIn(10, 100)
    val vibration: LongArray
        get() = json.optJSONArray("vibration")
            ?.let { a -> LongArray(a.length()) { a.getLong(it) } } ?: longArrayOf()
    val snoozeMinutes: Int get() = json.optInt("snoozeMinutes", 9).coerceIn(1, 60)
    val maxSnoozes: Int get() = json.optInt("maxSnoozes", 3)
    val hasPuzzle: Boolean get() = json.optString("puzzle", "none") != "none"
    val wakeCheck: Boolean get() = isWake && json.optBoolean("wakeCheck")

    fun nextAfter(after: Long): Long? {
        if (isApp) return null
        val on = date
        return if (on != null && dateMillis == null) WakeTime.onDate(on, hour, minute, after)
        else WakeTime.next(hour, minute, days, dateMillis, after)
    }

    fun copyWith(key: String, value: Any): WakeAlarm =
        WakeAlarm(JSONObject(json.toString()).put(key, value))

    companion object {
        const val WAKE = "wake"
        const val ALARM = "alarm"
        const val REMINDER = "reminder"
        const val APP = "app"
        const val SPEAKER = "speaker"
        const val EARPHONES = "earphones"
        const val EARPHONES_ONLY = "earphonesOnly"
    }
}

/**
 * Everything the wake alarms need, readable without Flutter and, being in
 * device-protected storage, even after a reboot before the first unlock.
 *
 * This is the single source of truth for wake alarms: the UI reads and writes
 * it through the plugin, so there is nothing to keep in sync.
 */
class SleepStore private constructor(private val context: Context) {

    private val prefs: SharedPreferences =
        context.createDeviceProtectedStorageContext()
            .getSharedPreferences("geo_alarm_sleep", Context.MODE_PRIVATE)

    // ---- alarms -----------------------------------------------------------

    fun alarms(): List<WakeAlarm> = synchronized(LOCK) {
        // One unreadable entry must not take the other alarms down with it.
        val raw = runCatching { JSONArray(prefs.getString("alarms", "[]")) }
            .getOrElse { JSONArray() }
        (0 until raw.length()).mapNotNull { i ->
            raw.optJSONObject(i)?.takeIf { it.optString("id").isNotEmpty() }?.let { WakeAlarm(it) }
        }
    }

    fun alarm(id: String): WakeAlarm? = alarms().firstOrNull { it.id == id }

    fun saveAlarm(alarm: WakeAlarm) = synchronized(LOCK) {
        val list = alarms().toMutableList()
        val at = list.indexOfFirst { it.id == alarm.id }
        if (at >= 0) list[at] = alarm else list += alarm
        write(list)
    }

    fun deleteAlarm(id: String) = synchronized(LOCK) {
        write(alarms().filter { it.id != id })
        prefs.edit().remove("handled_$id").remove("fired_$id").commit()
        setSnooze(id, null)
    }

    private fun write(list: List<WakeAlarm>) {
        put("alarms", JSONArray(list.map { it.json }).toString())
    }

    // ---- scheduling state -------------------------------------------------

    fun handled(id: String): Long = prefs.getLong("handled_$id", 0)
    fun setHandled(id: String, occurrence: Long) {
        prefs.edit().putLong("handled_$id", occurrence).commit()
    }

    fun scheduled(id: String): Long? =
        prefs.getLong("sched_$id", 0).takeIf { it > 0 }

    fun setScheduled(id: String, at: Long?) {
        prefs.edit().apply {
            if (at == null) remove("sched_$id") else putLong("sched_$id", at)
        }.commit()
    }

    fun scheduledIds(): List<String> = idsWith("sched_")

    /** When an app alarm last rang or was answered. */
    fun fired(id: String): Long = prefs.getLong("fired_$id", 0)
    fun setFired(id: String, at: Long) {
        prefs.edit().apply {
            if (at <= 0) remove("fired_$id") else putLong("fired_$id", at)
        }.commit()
    }

    /**
     * The user agreed, on the disclosure screen, that notifications are read
     * for app alarms. Not part of [settings]: a backup must not carry it over.
     */
    var appConsent: Boolean
        get() = prefs.getBoolean("appConsent", false)
        set(value) {
            prefs.edit().putBoolean("appConsent", value).commit()
        }

    /** Snoozed ring, or one waiting its turn: `{until, count, alarm, queued}`. */
    fun snooze(id: String): JSONObject? = read("snooze_$id")
    fun setSnooze(id: String, value: JSONObject?) = putJson("snooze_$id", value)
    fun snoozedIds(): List<String> = idsWith("snooze_")

    /** What is ringing now: `{alarm, snoozes, startedAt, kind}`. */
    var ring: JSONObject?
        get() = read("ring")
        set(value) = putJson("ring", value)

    /** "Still up?" check after a dismissal: `{alarm, askAt, round, asked}`. */
    var check: JSONObject?
        get() = read("check")
        set(value) = putJson("check", value)

    /** Running sleep session: `{id, startedAt, sound}`. */
    var tracking: JSONObject?
        get() = read("tracking")
        set(value) = putJson("tracking", value)

    var settings: JSONObject
        get() = read("settings") ?: JSONObject()
        set(value) = putJson("settings", value)

    /** Alarm-stream volume to put back after ringing. */
    var savedVolume: Int
        get() = prefs.getInt("volume", -1)
        set(value) {
            prefs.edit().putInt("volume", value).commit()
        }

    /** The same for the media stream, when ringing in earphones. */
    var savedMediaVolume: Int
        get() = prefs.getInt("mediaVolume", -1)
        set(value) {
            prefs.edit().putInt("mediaVolume", value).commit()
        }

    val goalMinutes: Int get() = settings.optInt("goalMinutes", 480)
    val ringMinutes: Int get() = settings.optInt("ringMinutes", 10).coerceIn(1, 30)

    fun clear() {
        prefs.edit().clear().commit()
        runCatching { sessionsDir().deleteRecursively() }
    }

    // ---- session files ----------------------------------------------------

    fun sessionsDir(): File = File(context.filesDir, "sleep")
    fun sessionDir(id: String): File =
        File(sessionsDir(), id.filter { it.isLetterOrDigit() || it == '-' })

    // -----------------------------------------------------------------------

    private fun idsWith(prefix: String): List<String> =
        prefs.all.keys.filter { it.startsWith(prefix) }.map { it.removePrefix(prefix) }

    private fun read(key: String): JSONObject? =
        prefs.getString(key, null)?.let { runCatching { JSONObject(it) }.getOrNull() }

    private fun putJson(key: String, value: JSONObject?) {
        if (value == null) prefs.edit().remove(key).commit() else put(key, value.toString())
    }

    // commit(), not apply(): the process may be killed right after.
    private fun put(key: String, value: String) {
        prefs.edit().putString(key, value).commit()
    }

    companion object {
        private val LOCK = Any()

        @Volatile
        private var instance: SleepStore? = null

        fun of(context: Context): SleepStore = instance ?: synchronized(LOCK) {
            instance ?: SleepStore(context.applicationContext).also { instance = it }
        }
    }
}
