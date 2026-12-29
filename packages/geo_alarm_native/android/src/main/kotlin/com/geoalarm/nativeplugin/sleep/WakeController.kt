package com.geoalarm.nativeplugin.sleep

import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import org.json.JSONObject

/**
 * One alarm rings at a time; another that falls due meanwhile waits in the
 * snooze list (marked `queued`) and rings as soon as the first is answered.
 *
 * The life of a ring: fire -> (snooze -> fire)* -> stop -> optional
 * "still up?" check. The only place that changes that state, whoever asks
 * (AlarmManager, the notification, the ring screen, the ring limit).
 */
object WakeController {
    private const val TAG = "GeoAlarmWake"
    private const val CHECK_AFTER_MS = 5 * 60 * 1000L
    private const val CHECK_ANSWER_MS = 3 * 60 * 1000L
    private const val MAX_CHECK_ROUNDS = 3
    private const val NEXT_IN_QUEUE_MS = 1500L
    private const val EARLY_MS = 30_000L

    /** The alarm [id] is due (or fired early) for its [occurrence]. */
    fun fire(context: Context, id: String, occurrence: Long) {
        val store = SleepStore.of(context)
        val alarm = store.alarm(id)
        if (alarm == null || !alarm.enabled) return
        if (occurrence <= store.handled(id) || occurrence <= alarm.skipUntil) return
        markDone(context, alarm, occurrence)
        val early = System.currentTimeMillis() < occurrence - EARLY_MS
        if (!early && SleepTrackService.staysSilent(alarm, occurrence)) {
            Log.i(TAG, "No light sleep in the window; staying silent as asked")
            WakeNotifications.showSleptThrough(context, alarm, occurrence)
        } else {
            startRing(context, alarm, snoozes = 0, checkRound = 0)
        }
        WakeScheduler.sync(context)
    }

    /** A notification matched the app alarm [id]. */
    fun fireForApp(context: Context, id: String) {
        val store = SleepStore.of(context)
        val alarm = store.alarm(id) ?: return
        if (!alarm.isApp || !alarm.enabled) return
        store.setFired(id, System.currentTimeMillis())
        if (alarm.ringsOnce) store.saveAlarm(alarm.copyWith("enabled", false))
        startRing(context, alarm, snoozes = 0, checkRound = 0)
        WakeScheduler.sync(context)
    }

    /** Consumes an occurrence: one-time alarms switch off, naps disappear. */
    fun markDone(context: Context, alarm: WakeAlarm, occurrence: Long) {
        val store = SleepStore.of(context)
        store.setHandled(alarm.id, occurrence)
        store.setScheduled(alarm.id, null)
        when {
            alarm.isNap -> store.deleteAlarm(alarm.id)
            !alarm.repeats -> store.saveAlarm(alarm.copyWith("enabled", false))
        }
    }

    fun snoozeOver(context: Context, id: String) {
        val store = SleepStore.of(context)
        val snooze = store.snooze(id) ?: return
        store.setSnooze(id, null)
        startRing(
            context,
            WakeAlarm(snooze.getJSONObject("alarm")),
            snoozes = snooze.optInt("count"),
            checkRound = snooze.optInt("checkRound"),
        )
        WakeScheduler.sync(context)
    }

    private fun startRing(context: Context, alarm: WakeAlarm, snoozes: Int, checkRound: Int) {
        val store = SleepStore.of(context)
        val ringing = store.ring
        val current = ringing?.optJSONObject("alarm")?.let { WakeAlarm(it) }
        if (ringing != null && current != null && current.id != alarm.id) {
            if (alarm.isReminder || !current.isReminder) {
                enqueue(store, alarm, snoozes, checkRound)
                return
            }
            // An alarm does not wait behind a reminder; the reminder waits.
            enqueue(store, current, ringing.optInt("snoozes"), 0)
        }
        // A ring supersedes whatever else was pending for the same alarm.
        store.setSnooze(alarm.id, null)
        WakeScheduler.cancelSnooze(context, alarm.id)
        WakeNotifications.cancelSnoozed(context, alarm.id)
        if (alarm.isWake) clearCheck(context)
        if (!alarm.isReminder) WakeNotifications.cancelUpcoming(context)
        store.ring = JSONObject()
            .put("alarm", alarm.json)
            .put("snoozes", snoozes)
            .put("checkRound", checkRound)
            .put("startedAt", System.currentTimeMillis())
        if (!alarm.isReminder) SoundscapeService.stop(context)
        launchService(context, alarm, snoozes)
        SleepHub.changed()
    }

    private fun enqueue(store: SleepStore, alarm: WakeAlarm, snoozes: Int, checkRound: Int) =
        store.setSnooze(
            alarm.id,
            JSONObject()
                .put("alarm", alarm.json)
                .put("count", snoozes)
                .put("checkRound", checkRound)
                .put("queued", true)
                // Only if the phone dies meanwhile; normally ringNext() is sooner.
                .put("until", System.currentTimeMillis() + (store.ringMinutes + 1) * 60_000L),
        )

    /** The ring has ended: brings whatever waited behind it forward. */
    private fun ringNext(store: SleepStore) {
        val next = store.snoozedIds()
            .mapNotNull { id -> store.snooze(id)?.takeIf { it.optBoolean("queued") }?.let { id to it } }
            .minByOrNull { (_, s) -> if (WakeAlarm(s.getJSONObject("alarm")).isReminder) 1 else 0 }
            ?: return
        store.setSnooze(
            next.first,
            next.second.put("until", System.currentTimeMillis() + NEXT_IN_QUEUE_MS),
        )
    }

    /** A ring whose process died (reboot, killed): resume it, or call it missed. */
    fun resumeRing(context: Context, retry: Boolean = true) {
        val store = SleepStore.of(context)
        if (WakeRingService.running) return
        WakeRingService.restoreVolume(context)
        val ring = store.ring ?: return
        val alarm = WakeAlarm(ring.getJSONObject("alarm"))
        val startedAt = ring.optLong("startedAt")
        if (System.currentTimeMillis() - startedAt < limitMs(store, alarm)) {
            launchService(context, alarm, ring.optInt("snoozes"), retry)
        } else {
            endRing(context)
            WakeNotifications.showMissed(context, alarm, startedAt)
        }
    }

    /** How long [alarm] rings unanswered. A reminder only taps you on the shoulder. */
    fun limitMs(store: SleepStore, alarm: WakeAlarm): Long =
        (if (alarm.isReminder) 1 else store.ringMinutes) * 60_000L

    private fun launchService(
        context: Context, alarm: WakeAlarm, snoozes: Int, retry: Boolean = true,
    ) {
        val intent = Intent(context, WakeRingService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        } catch (error: Exception) {
            // Android may refuse a service started from the background, as for
            // an app alarm. Show the full-screen notification at once, and try
            // again from an exact alarm, which is allowed to.
            Log.e(TAG, "Could not start the ring service", error)
            WakeNotifications.postRinging(context, alarm, snoozes)
            if (retry) WakeScheduler.resumeSoon(context)
        }
    }

    /** Snoozes the ring; false if none are left (it keeps ringing). */
    fun snooze(context: Context): Boolean {
        val store = SleepStore.of(context)
        val ring = store.ring ?: return false
        val alarm = WakeAlarm(ring.getJSONObject("alarm"))
        val used = ring.optInt("snoozes")
        if (used >= alarm.maxSnoozes) return false
        val until = System.currentTimeMillis() + alarm.snoozeMinutes * 60_000L
        store.setSnooze(
            alarm.id,
            JSONObject()
                .put("alarm", alarm.json)
                .put("count", used + 1)
                .put("checkRound", ring.optInt("checkRound"))
                .put("until", until),
        )
        endRing(context)
        ringNext(store)
        WakeNotifications.showSnoozed(context, alarm, until)
        WakeScheduler.sync(context)
        return true
    }

    /** The user is up: ends the ring, and the night if one is tracked. */
    fun stop(context: Context) {
        val store = SleepStore.of(context)
        val ring = store.ring ?: return
        endRing(context)
        ringNext(store)
        awake(context, WakeAlarm(ring.getJSONObject("alarm")), ring.optInt("checkRound"))
    }

    /** "I'm up" on a snoozed alarm, before it rings again. */
    fun stopSnoozed(context: Context, id: String) {
        val store = SleepStore.of(context)
        val snooze = store.snooze(id) ?: return
        store.setSnooze(id, null)
        WakeScheduler.cancelSnooze(context, id)
        WakeNotifications.cancelSnoozed(context, id)
        awake(context, WakeAlarm(snooze.getJSONObject("alarm")), snooze.optInt("checkRound"))
    }

    private fun awake(context: Context, alarm: WakeAlarm, checkRound: Int) {
        // "Quiet for 5 minutes" counts from the answer, not from the first tone.
        if (alarm.isApp) SleepStore.of(context).setFired(alarm.id, System.currentTimeMillis())
        // Only getting up ends the night; a reminder at 23:00 does not.
        if (alarm.isWake) SleepTrackService.stop(context, "alarm")
        if (alarm.wakeCheck && checkRound < MAX_CHECK_ROUNDS) {
            val askAt = System.currentTimeMillis() + CHECK_AFTER_MS
            SleepStore.of(context).check = JSONObject()
                .put("alarm", alarm.json)
                .put("round", checkRound + 1)
                .put("askAt", askAt)
                .put("asked", false)
            WakeScheduler.askStillUp(context, askAt)
        }
        WakeScheduler.sync(context)
    }

    /** Nobody answered for the whole ring limit. */
    fun timedOut(context: Context) {
        val store = SleepStore.of(context)
        val ring = store.ring ?: return
        val alarm = WakeAlarm(ring.getJSONObject("alarm"))
        if (alarm.insists && snooze(context)) return
        endRing(context)
        ringNext(store)
        WakeNotifications.showMissed(context, alarm, ring.optLong("startedAt"))
        WakeScheduler.sync(context)
    }

    private fun endRing(context: Context) {
        SleepStore.of(context).ring = null
        context.stopService(Intent(context, WakeRingService::class.java))
        WakeNotifications.cancelRinging(context)
        SleepHub.changed()
    }

    // ---- "still up?" ------------------------------------------------------

    fun askStillUp(context: Context) {
        val store = SleepStore.of(context)
        val check = store.check ?: return
        val answerBy = System.currentTimeMillis() + CHECK_ANSWER_MS
        store.check = check.put("asked", true).put("answerBy", answerBy)
        WakeNotifications.showStillUp(context)
        WakeScheduler.failCheckAt(context, answerBy)
        SleepHub.changed()
    }

    fun confirmUp(context: Context) {
        clearCheck(context)
        SleepHub.changed()
    }

    fun checkFailed(context: Context) {
        val check = SleepStore.of(context).check ?: return
        clearCheck(context)
        startRing(
            context,
            WakeAlarm(check.getJSONObject("alarm")),
            snoozes = Int.MAX_VALUE, // fell back asleep: no more snoozing
            checkRound = check.optInt("round"),
        )
        WakeScheduler.sync(context)
    }

    private fun clearCheck(context: Context) {
        SleepStore.of(context).check = null
        WakeScheduler.cancelCheck(context)
        WakeNotifications.cancelStillUp(context)
    }

    /** Skips the next occurrence of [id] only. */
    fun skipNext(context: Context, id: String) {
        val store = SleepStore.of(context)
        val alarm = store.alarm(id) ?: return
        val next = WakeScheduler.nextRing(store, alarm, System.currentTimeMillis()) ?: return
        store.saveAlarm(
            if (alarm.repeats) alarm.copyWith("skipUntil", next)
            else alarm.copyWith("enabled", false),
        )
        WakeNotifications.cancelUpcoming(context)
        WakeScheduler.sync(context)
    }
}
