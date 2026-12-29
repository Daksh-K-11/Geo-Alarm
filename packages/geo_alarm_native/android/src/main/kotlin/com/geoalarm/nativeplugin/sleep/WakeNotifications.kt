package com.geoalarm.nativeplugin.sleep

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.text.format.DateFormat
import java.util.Date

/** Every notification of alarms, reminders and sleep. Ids 6001+ (places: 1001-5001). */
object WakeNotifications {
    const val ID_RING = 6001
    const val ID_TRACKING = 6002
    const val ID_SOUND = 6003
    private const val ID_UPCOMING = 6005
    private const val ID_BEDTIME = 6006
    private const val ID_CHECK = 6007
    private const val ID_MISSED = 6100 // .. 6163, one per alarm
    private const val ID_SNOOZED = 6200 // .. 6263

    private const val CH_WAKE = "geo_alarm_wake"
    private const val CH_REMIND = "geo_alarm_reminders"
    private const val CH_INFO = "geo_alarm_sleep_info"
    private const val CH_ONGOING = "geo_alarm_sleep"

    /** Launches MainActivity; over the lock screen only for a ring. */
    const val ACTION_WAKE = "com.geoalarm.app.WAKE"
    const val ACTION_TONIGHT = "com.geoalarm.app.TONIGHT"
    const val ACTION_ALARMS = "com.geoalarm.app.ALARMS"

    /** The tab where [alarm] lives. */
    private fun openFor(context: Context, alarm: WakeAlarm) =
        openApp(context, if (alarm.isWake) ACTION_TONIGHT else ACTION_ALARMS)

    private fun perAlarm(base: Int, id: String) = base + (id.hashCode() and 0x3F)

    private fun title(alarm: WakeAlarm): String = alarm.label.ifBlank {
        when {
            alarm.isReminder -> "Reminder"
            alarm.isApp -> "${alarm.appName} notified you"
            alarm.isNap -> "Nap is over"
            alarm.isWake -> "Time to wake up"
            else -> "Alarm"
        }
    }

    fun openApp(context: Context, action: String?): PendingIntent {
        val intent = (context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent()).apply {
            if (action != null) this.action = action
            setPackage(context.packageName)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return PendingIntent.getActivity(
            context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun time(context: Context, at: Long): String =
        DateFormat.getTimeFormat(context).format(Date(at))

    // ---- ringing ----------------------------------------------------------

    fun ringing(context: Context, alarm: WakeAlarm, snoozes: Int): Notification {
        val open = openApp(context, ACTION_WAKE)
        val now = time(context, System.currentTimeMillis())
        val private = alarm.isApp || (alarm.isReminder && alarm.label.isNotBlank())
        return builder(context, if (alarm.isReminder) CH_REMIND else CH_WAKE)
            .setContentTitle(title(alarm))
            .setContentText(
                when {
                    alarm.hasPuzzle -> "Tap to solve the puzzle and stop"
                    alarm.note.isNotBlank() -> alarm.note
                    else -> now
                }
            )
            .setCategory(
                if (alarm.isReminder) Notification.CATEGORY_REMINDER else Notification.CATEGORY_ALARM,
            )
            .setVisibility(
                if (private) Notification.VISIBILITY_PRIVATE else Notification.VISIBILITY_PUBLIC,
            )
            .apply {
                // "Hide sensitive content" then hides what the reminder says,
                // and which app it is about.
                if (private) {
                    setPublicVersion(
                        builder(context, if (alarm.isReminder) CH_REMIND else CH_WAKE)
                            .setContentTitle(if (alarm.isReminder) "Reminder" else "Alarm")
                            .setContentText(now).build(),
                    )
                }
            }
            .setOngoing(true)
            .setContentIntent(open)
            .setFullScreenIntent(open, true)
            .apply {
                if (snoozes < alarm.maxSnoozes) {
                    addAction(action(context, "Snooze ${alarm.snoozeMinutes} min", WakeReceiver.ACTION_SNOOZE, alarm.id))
                }
                if (!alarm.hasPuzzle || !SleepHub.userUnlocked(context)) {
                    addAction(
                        action(
                            context, if (alarm.isReminder) "Done" else "Stop",
                            WakeReceiver.ACTION_STOP, alarm.id,
                        ),
                    )
                }
            }
            .build()
    }

    fun postRinging(context: Context, alarm: WakeAlarm, snoozes: Int) =
        post(context, ID_RING, ringing(context, alarm, snoozes))

    fun showSnoozed(context: Context, alarm: WakeAlarm, until: Long) = post(
        context, perAlarm(ID_SNOOZED, alarm.id),
        builder(context, CH_INFO)
            .setContentTitle("Snoozed until ${time(context, until)}")
            .setContentText(title(alarm))
            .setOngoing(true)
            .setContentIntent(openFor(context, alarm))
            .apply {
                if (!alarm.hasPuzzle) {
                    val done = when {
                        alarm.isReminder -> "Done"
                        alarm.isWake -> "I'm up"
                        else -> "Stop"
                    }
                    addAction(action(context, done, WakeReceiver.ACTION_UP, alarm.id))
                }
            }
            .build(),
    )

    fun showMissed(context: Context, alarm: WakeAlarm, at: Long) = post(
        context, perAlarm(ID_MISSED, alarm.id),
        builder(context, CH_INFO)
            .setContentTitle(
                if (alarm.isReminder) "${title(alarm)}, ${time(context, at)}"
                else "Missed alarm: ${time(context, at)}",
            )
            .setContentText(
                when {
                    alarm.isReminder -> alarm.note.ifBlank { "Not marked as done" }
                    else -> if (alarm.isApp) title(alarm) else alarm.label.ifBlank { "Nobody stopped it, or the phone was off" }
                },
            )
            .setAutoCancel(true)
            .setContentIntent(openFor(context, alarm))
            .build(),
    )

    /** An alarm must never stay silent without a word, not even as asked. */
    fun showSleptThrough(context: Context, alarm: WakeAlarm, at: Long) = post(
        context, perAlarm(ID_MISSED, alarm.id),
        builder(context, CH_INFO)
            .setContentTitle("Let you sleep at ${time(context, at)}")
            .setContentText("No light sleep before it, and it is set to ring only then")
            .setAutoCancel(true)
            .setContentIntent(openFor(context, alarm))
            .build(),
    )

    fun showUpcoming(context: Context, alarm: WakeAlarm, at: Long) = post(
        context, ID_UPCOMING,
        builder(context, CH_ONGOING)
            .setContentTitle("Alarm at ${time(context, at)}")
            .setContentText(alarm.label.ifBlank { if (alarm.isWake) "Already awake? Skip it" else "Not needed? Skip it" })
            .setContentIntent(openFor(context, alarm))
            .addAction(
                action(context, if (alarm.repeats) "Skip this one" else "Turn off", WakeReceiver.ACTION_SKIP, alarm.id),
            )
            .build(),
    )

    fun showBedtime(context: Context, wakeAt: Long) {
        val store = SleepStore.of(context)
        val goal = store.goalMinutes
        val hours = if (goal % 60 == 0) "${goal / 60} h" else "${goal / 60} h ${goal % 60} min"
        post(
            context, ID_BEDTIME,
            builder(context, CH_INFO)
                .setContentTitle("Bedtime at ${time(context, WakeScheduler.bedtimeFor(store, wakeAt))}")
                .setContentText("$hours of sleep before your ${time(context, wakeAt)} alarm")
                .setAutoCancel(true)
                .setContentIntent(openApp(context, ACTION_TONIGHT))
                .build(),
        )
    }

    fun showStillUp(context: Context) = post(
        context, ID_CHECK,
        builder(context, CH_WAKE)
            .setContentTitle("Still up?")
            .setContentText("Answer within 3 minutes or the alarm rings again")
            .setCategory(Notification.CATEGORY_ALARM)
            .setOngoing(true)
            .setContentIntent(openApp(context, ACTION_TONIGHT))
            .addAction(action(context, "I'm up", WakeReceiver.ACTION_CHECK_OK, "check"))
            .apply {
                // The channel is silent (the ring service owns the sound).
                (context.getSystemService(Context.VIBRATOR_SERVICE) as? android.os.Vibrator)
                    ?.let { Haptics.buzz(it, longArrayOf(0, 300, 200, 300)) }
            }
            .build(),
    )

    // ---- ongoing services -------------------------------------------------

    fun tracking(context: Context, startedAt: Long, sound: Boolean): Notification =
        builder(context, CH_ONGOING)
            .setContentTitle("Tracking your sleep")
            .setContentText(
                (if (sound) "Movement and sound" else "Movement") +
                    " since ${time(context, startedAt)}, kept on this phone"
            )
            .setOngoing(true)
            .setContentIntent(openApp(context, ACTION_TONIGHT))
            .immediate()
            .build()

    fun soundscape(context: Context, names: String): Notification =
        builder(context, CH_ONGOING)
            .setContentTitle("Playing sleep sounds")
            .setContentText(names)
            .setOngoing(true)
            .setContentIntent(openApp(context, ACTION_TONIGHT))
            .addAction(action(context, "Stop", WakeReceiver.ACTION_STOP_SOUND, "sound"))
            .immediate()
            .build()

    fun cancelRinging(context: Context) = manager(context).cancel(ID_RING)
    fun cancelSnoozed(context: Context, id: String) =
        manager(context).cancel(perAlarm(ID_SNOOZED, id))
    fun cancelUpcoming(context: Context) = manager(context).cancel(ID_UPCOMING)
    fun cancelStillUp(context: Context) = manager(context).cancel(ID_CHECK)
    fun cancelBedtime(context: Context) = manager(context).cancel(ID_BEDTIME)
    fun cancelAll(context: Context) {
        for (id in ID_RING..ID_CHECK) manager(context).cancel(id)
        for (id in ID_MISSED..ID_MISSED + 0x3F) manager(context).cancel(id)
        for (id in ID_SNOOZED..ID_SNOOZED + 0x3F) manager(context).cancel(id)
    }

    // -----------------------------------------------------------------------

    private fun manager(context: Context) =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun post(context: Context, id: Int, notification: Notification) =
        manager(context).notify(id, notification)

    private fun builder(context: Context, channel: String): Notification.Builder {
        val icon = context.resources
            .getIdentifier("ic_stat_geoalarm", "drawable", context.packageName)
            .takeIf { it != 0 } ?: android.R.drawable.ic_lock_idle_alarm
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            createChannels(context)
            Notification.Builder(context, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(
                if (channel == CH_WAKE || channel == CH_REMIND) Notification.PRIORITY_MAX else Notification.PRIORITY_LOW,
            )
        }
        return builder.setSmallIcon(icon).setShowWhen(false).setOnlyAlertOnce(true)
    }

    private fun createChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        fun channel(id: String, name: String, about: String, importance: Int) =
            NotificationChannel(id, name, importance).apply {
                description = about
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            }
        manager(context).createNotificationChannels(
            listOf(
                channel(CH_WAKE, "Alarms", "Wake alarms, naps, app alarms and other alarms.", NotificationManager.IMPORTANCE_HIGH),
                channel(CH_REMIND, "Reminders", "Your reminders, at the time you set.", NotificationManager.IMPORTANCE_HIGH),
                channel(CH_INFO, "Bedtime & missed alarms", "Bedtime reminders, snoozed and missed alarms.", NotificationManager.IMPORTANCE_DEFAULT),
                channel(CH_ONGOING, "Sleep tracking & sounds", "Shown while tracking or playing sounds.", NotificationManager.IMPORTANCE_LOW),
            ),
        )
    }

    /** Android 12+ may hold back a service notification for 10 seconds. */
    private fun Notification.Builder.immediate(): Notification.Builder = apply {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
    }

    private fun action(context: Context, title: String, action: String, id: String) =
        Notification.Action.Builder(
            null, title, WakeScheduler.broadcast(context, action, id),
        ).build()
}
