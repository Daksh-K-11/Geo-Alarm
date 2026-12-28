package com.geoalarm.nativeplugin.sleep

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log

/**
 * Hands every alarm and reminder to AlarmManager.setAlarmClock: exact, exempt from
 * Doze, shown in the status bar. No service has to stay alive for an alarm to
 * ring, and it is all restored after a reboot, update or clock change.
 */
object WakeScheduler {
    private const val TAG = "GeoAlarmWake"

    /** An alarm missed by less than this (phone was off) still rings. */
    private const val LATE_RING_MS = 30 * 60 * 1000L
    private const val UPCOMING_LEAD_MS = 60 * 60 * 1000L
    private const val FALL_ASLEEP_MS = 15 * 60 * 1000L

    fun nextRing(store: SleepStore, alarm: WakeAlarm, now: Long): Long? {
        if (!alarm.enabled) return null
        return alarm.nextAfter(
            WakeTime.searchFrom(
                now, store.handled(alarm.id), alarm.skipUntil, store.scheduled(alarm.id),
            )
        )
    }

    /** Re-derives every pending system alarm from the store. Idempotent. */
    fun sync(context: Context) {
        val store = SleepStore.of(context)
        val now = System.currentTimeMillis()
        val live = mutableSetOf<String>()
        for (alarm in store.alarms()) {
            val at = nextRing(store, alarm, now) ?: continue
            live += alarm.id
            store.setScheduled(alarm.id, at)
            exact(context, at, fireIntent(context, alarm.id, at))
        }
        for (id in store.scheduledIds() - live) {
            store.setScheduled(id, null)
            manager(context).cancel(fireIntent(context, id, 0))
        }
        for (id in store.snoozedIds()) {
            store.snooze(id)?.let {
                exact(context, it.getLong("until"), broadcast(context, WakeReceiver.SNOOZE_OVER, id))
            }
        }
        scheduleNotices(context, store, now)
        NotifyAccess.refresh(context)
        SleepWidget.refresh(context)
        SleepHub.changed()
    }

    /** "Alarm in an hour" for the next alarm, bedtime for the next wake-up. */
    private fun scheduleNotices(context: Context, store: SleepStore, now: Long) {
        val upcoming = broadcast(context, WakeReceiver.UPCOMING, "next")
        val bedtime = broadcast(context, WakeReceiver.BEDTIME, "next")
        manager(context).cancel(upcoming)
        manager(context).cancel(bedtime)
        val next = soonest(context)?.second
        if (next == null || next - UPCOMING_LEAD_MS > now) {
            // The shown one (if any) was for an alarm since changed or skipped.
            WakeNotifications.cancelUpcoming(context)
            if (next != null) inexact(context, next - UPCOMING_LEAD_MS, upcoming)
        }
        val wakeAt = soonest(context, wakeOnly = true)?.second ?: return
        if (store.settings.optBoolean("bedtimeReminder", true)) {
            val remindAt = bedtimeFor(store, wakeAt) -
                store.settings.optInt("bedtimeLead", 30) * 60_000L
            if (remindAt > now) inexact(context, remindAt, bedtime)
        }
    }

    /** When to be in bed to meet the sleep goal before a ring at [wakeAt]. */
    fun bedtimeFor(store: SleepStore, wakeAt: Long): Long =
        wakeAt - store.goalMinutes * 60_000L - FALL_ASLEEP_MS

    /** The next alarm; naps and reminders do not count. */
    fun soonest(context: Context, wakeOnly: Boolean = false): Pair<WakeAlarm, Long>? {
        val store = SleepStore.of(context)
        val now = System.currentTimeMillis()
        return store.alarms()
            .filter { !it.isNap && !it.isReminder && (it.isWake || !wakeOnly) }
            .mapNotNull { a -> nextRing(store, a, now)?.let { a to it } }
            .minByOrNull { it.second }
    }

    /**
     * After a reboot or app start: alarms whose moment passed while nothing
     * could run. A recent one rings now (if [mayRing]); older ones leave a
     * notice instead of vanishing silently.
     */
    fun recoverMissed(context: Context, mayRing: Boolean) {
        val store = SleepStore.of(context)
        val now = System.currentTimeMillis()
        for (a in store.alarms()) {
            val handled = store.handled(a.id)
            if (WakeTime.believable(handled, now, WakeTime.HANDLED_REACH_MS) != handled) {
                store.setHandled(a.id, 0)
            }
            if (WakeTime.believable(a.skipUntil, now, WakeTime.SKIP_REACH_MS) != a.skipUntil) {
                store.saveAlarm(a.copyWith("skipUntil", 0L))
            }
        }
        val late = store.alarms().filter { a ->
            val at = store.scheduled(a.id)
            a.enabled && at != null && at > store.handled(a.id) &&
                at > a.skipUntil && now - at >= WakeTime.DUE_GRACE_MS
        }
        WakeController.resumeRing(context)
        var rang = store.ring != null
        for (alarm in late.sortedByDescending { store.scheduled(it.id) }) {
            val at = store.scheduled(alarm.id) ?: continue
            Log.w(TAG, "Alarm ${alarm.id} missed by ${(now - at) / 1000}s")
            if (mayRing && !rang && now - at <= LATE_RING_MS) {
                WakeController.fire(context, alarm.id, at)
                rang = true
            } else {
                WakeController.markDone(context, alarm, at)
                WakeNotifications.showMissed(context, alarm, at)
            }
        }
        for (id in store.snoozedIds()) {
            val until = store.snooze(id)?.optLong("until") ?: continue
            if (now - until <= LATE_RING_MS) continue
            val alarm = store.snooze(id)?.optJSONObject("alarm")?.let { WakeAlarm(it) }
            store.setSnooze(id, null)
            WakeNotifications.cancelSnoozed(context, id)
            if (alarm != null) WakeNotifications.showMissed(context, alarm, until)
        }
        // AlarmManager forgets everything on reboot, the check included.
        store.check?.let { check ->
            val askAt = check.optLong("askAt")
            if (now - askAt > LATE_RING_MS) store.check = null
            else if (!check.optBoolean("asked")) askStillUp(context, maxOf(askAt, now + 1000))
            else failCheckAt(context, maxOf(check.optLong("answerBy"), now + 1000))
        }
    }

    /**
     * Rings [id] for its occurrence [occurrence] right now, ahead of time.
     * Goes through AlarmManager because only an exact alarm may start a
     * foreground service from the background.
     */
    fun fireEarly(context: Context, id: String, occurrence: Long) =
        exact(context, System.currentTimeMillis() + 200, fireIntent(context, id, occurrence))

    /** Makes sure the current ring is heard; see [WakeController.resumeRing]. */
    fun resumeSoon(context: Context) =
        exact(context, System.currentTimeMillis() + 200, broadcast(context, WakeReceiver.RESUME, "ring"))

    fun askStillUp(context: Context, at: Long) =
        exact(context, at, broadcast(context, WakeReceiver.CHECK_ASK, "check"))

    fun failCheckAt(context: Context, at: Long) =
        exact(context, at, broadcast(context, WakeReceiver.CHECK_FAIL, "check"))

    fun cancelCheck(context: Context) {
        manager(context).cancel(broadcast(context, WakeReceiver.CHECK_ASK, "check"))
        manager(context).cancel(broadcast(context, WakeReceiver.CHECK_FAIL, "check"))
    }

    fun cancelSnooze(context: Context, id: String) =
        manager(context).cancel(broadcast(context, WakeReceiver.SNOOZE_OVER, id))

    fun cancelFire(context: Context, id: String) =
        manager(context).cancel(fireIntent(context, id, 0))

    // -----------------------------------------------------------------------

    private fun manager(context: Context) =
        context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    private fun exact(context: Context, at: Long, intent: PendingIntent) {
        try {
            manager(context).setAlarmClock(
                AlarmManager.AlarmClockInfo(at, WakeNotifications.openApp(context, null)), intent,
            )
        } catch (error: SecurityException) {
            // "Alarms & reminders" access was revoked (Android 12): the best
            // that is left is a Doze-piercing inexact alarm.
            Log.e(TAG, "Exact alarms not allowed", error)
            inexact(context, at, intent)
        }
    }

    private fun inexact(context: Context, at: Long, intent: PendingIntent) =
        manager(context).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)

    private fun fireIntent(context: Context, id: String, occurrence: Long): PendingIntent =
        broadcast(context, WakeReceiver.FIRE, id, occurrence)

    /** The data URI makes each (action, id) its own PendingIntent. */
    fun broadcast(context: Context, action: String, id: String, at: Long = 0): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, WakeReceiver::class.java)
                .setAction(action)
                .setData(Uri.Builder().scheme("geoalarm").authority("wake").appendPath(id).build())
                .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
                .putExtra(WakeReceiver.EXTRA_AT, at),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
}
