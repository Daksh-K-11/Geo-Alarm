package com.geoalarm.nativeplugin.sleep

import android.app.AlarmManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.util.Log

/** AlarmManager deliveries, notification buttons, boot and clock changes. */
class WakeReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        // AlarmManager's own wake lock ends with this method; bridge the gap
        // until the ring service holds one.
        (context.getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "GeoAlarm::WakeReceiver")
            .acquire(20_000L)

        val id = intent.data?.lastPathSegment.orEmpty()
        val store = SleepStore.of(context)
        try {
            when (intent.action) {
                FIRE -> WakeController.fire(context, id, intent.getLongExtra(EXTRA_AT, 0))
                SNOOZE_OVER -> WakeController.snoozeOver(context, id)
                ACTION_SNOOZE -> WakeController.snooze(context)
                ACTION_STOP -> {
                    val alarm = store.ring?.optJSONObject("alarm")?.let { WakeAlarm(it) }
                    // The puzzle needs the app, which cannot open before the
                    // first unlock after a reboot.
                    if (alarm != null && (!alarm.hasPuzzle || !SleepHub.userUnlocked(context))) {
                        WakeController.stop(context)
                    }
                }
                ACTION_UP -> WakeController.stopSnoozed(context, id)
                ACTION_SKIP -> WakeController.skipNext(context, id)
                RESUME -> WakeController.resumeRing(context, retry = false)
                CHECK_ASK -> WakeController.askStillUp(context)
                CHECK_FAIL -> WakeController.checkFailed(context)
                ACTION_CHECK_OK -> WakeController.confirmUp(context)
                ACTION_STOP_SOUND -> SoundscapeService.stop(context)
                UPCOMING -> WakeScheduler.soonest(context)?.let { (alarm, at) ->
                    WakeNotifications.showUpcoming(context, alarm, at)
                }
                BEDTIME -> WakeScheduler.soonest(context, wakeOnly = true)?.let { (_, at) ->
                    if (store.tracking == null) WakeNotifications.showBedtime(context, at)
                }
                Intent.ACTION_LOCKED_BOOT_COMPLETED,
                Intent.ACTION_BOOT_COMPLETED,
                Intent.ACTION_MY_PACKAGE_REPLACED -> {
                    // A ring cut off by the reboot counts as a snooze over.
                    WakeScheduler.recoverMissed(context, mayRing = true)
                    WakeScheduler.sync(context)
                }
                // The clock may have jumped over an alarm.
                Intent.ACTION_TIME_CHANGED -> {
                    WakeScheduler.recoverMissed(context, mayRing = true)
                    WakeScheduler.sync(context)
                }
                Intent.ACTION_TIMEZONE_CHANGED,
                AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED ->
                    WakeScheduler.sync(context)
            }
        } catch (error: Exception) {
            Log.e("GeoAlarmWake", "${intent.action} failed", error)
        }
    }

    companion object {
        private const val P = "com.geoalarm.sleep."
        const val EXTRA_AT = "at"
        const val FIRE = P + "FIRE"
        const val SNOOZE_OVER = P + "SNOOZE_OVER"
        const val RESUME = P + "RESUME"
        const val UPCOMING = P + "UPCOMING"
        const val BEDTIME = P + "BEDTIME"
        const val CHECK_ASK = P + "CHECK_ASK"
        const val CHECK_FAIL = P + "CHECK_FAIL"
        const val ACTION_SNOOZE = P + "ACTION_SNOOZE"
        const val ACTION_STOP = P + "ACTION_STOP"
        const val ACTION_UP = P + "ACTION_UP"
        const val ACTION_SKIP = P + "ACTION_SKIP"
        const val ACTION_CHECK_OK = P + "ACTION_CHECK_OK"
        const val ACTION_STOP_SOUND = P + "ACTION_STOP_SOUND"
    }
}
