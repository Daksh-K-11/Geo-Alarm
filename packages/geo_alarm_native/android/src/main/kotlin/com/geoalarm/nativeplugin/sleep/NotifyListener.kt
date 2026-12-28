package com.geoalarm.nativeplugin.sleep

import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.os.Process
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log

/**
 * Sets off app alarms. Rules it must keep, because users were promised them
 * (see the disclosure in app_access_screen.dart and the privacy policy):
 *
 *  - It does nothing without the user's consent, and disconnects from Android
 *    altogether while no app alarm is on.
 *  - From apps nobody picked, it looks at the package name and at nothing else.
 *  - What a notification says is compared here, in memory. It is never
 *    stored, logged, shown or passed on, and nothing is dismissed or answered.
 */
class NotifyListener : NotificationListenerService() {

    private val repeats = RepeatGuard()

    override fun onListenerConnected() {
        instance = this
        connected = true
        // Android binds it at boot; let go again if there is nothing to do.
        if (!NotifyAccess.wanted(SleepStore.of(this))) NotifyAccess.refresh(this)
        SleepHub.changed()
    }

    override fun onListenerDisconnected() {
        connected = false
        SleepHub.changed()
    }

    override fun onDestroy() {
        connected = false
        instance = null
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        sbn ?: return
        try {
            check(sbn)
        } catch (error: Exception) {
            // Other apps can put anything in a notification. The message of
            // an exception may quote it, so only its type is logged.
            Log.w(TAG, "Skipped a notification: ${error.javaClass.simpleName}")
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        sbn?.let { repeats.forget(it.key) }
    }

    private fun check(sbn: StatusBarNotification) {
        val store = SleepStore.of(this)
        if (!store.appConsent) return
        val alarms = store.alarms().filter { it.isApp && it.enabled && it.appPackage == sbn.packageName }
        if (alarms.isEmpty() || sbn.packageName == packageName) return
        // The same app in a work profile is a different app to the user.
        if (sbn.user != Process.myUserHandle()) return

        val n = sbn.notification
        // "5 messages from 2 chats": the messages come as their own.
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val title = titleOf(n.extras)
        val text = textOf(n.extras)
        if (repeats.isRepeat(sbn.key, title, text, n.`when`)) return

        val now = System.currentTimeMillis()
        val alarm = alarms
            .filter { it.rule.activeAt(now) && it.rule.matches(title, text, sbn.isOngoing) }
            // "From Mum" wins over "anything".
            .minByOrNull { if (it.rule.match == NotifyRule.ANY) 1 else 0 }
            ?: return
        val busy = store.snooze(alarm.id) != null ||
            store.ring?.optJSONObject("alarm")?.optString("id") == alarm.id
        if (busy || !alarm.rule.rested(store.fired(alarm.id), now)) return

        // The system may doze off again before the ring service holds a lock.
        (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "GeoAlarm::NotifyListener")
            .acquire(20_000L)
        Log.i(TAG, "App alarm rings")
        WakeController.fireForApp(applicationContext, alarm.id)
    }

    @Suppress("DEPRECATION")
    private fun titleOf(x: Bundle): String {
        // In a group chat the title is the group; the sender is in the message.
        val last = x.getParcelableArray(Notification.EXTRA_MESSAGES)?.lastOrNull() as? Bundle
        return join(
            x.getCharSequence(Notification.EXTRA_TITLE),
            x.getCharSequence(Notification.EXTRA_TITLE_BIG),
            x.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE),
            last?.getCharSequence("sender"),
        )
    }

    private fun textOf(x: Bundle): String {
        val text = join(
            x.getCharSequence(Notification.EXTRA_TEXT),
            x.getCharSequence(Notification.EXTRA_BIG_TEXT),
            x.getCharSequence(Notification.EXTRA_SUB_TEXT),
        )
        return text.ifEmpty {
            join(*(x.getCharSequenceArray(Notification.EXTRA_TEXT_LINES) ?: emptyArray()))
        }
    }

    private fun join(vararg parts: CharSequence?): String =
        parts.filterNotNull().map { it.toString() }.distinct().joinToString("\n").take(MAX_CHARS)

    companion object {
        private const val TAG = "GeoAlarmNotify"
        private const val MAX_CHARS = 8000

        @Volatile
        internal var instance: NotifyListener? = null

        @Volatile
        internal var connected = false
    }
}

/** Android's "Notification access", and when the app makes use of it. */
object NotifyAccess {
    private const val TAG = "GeoAlarmNotify"

    private fun component(context: Context) =
        ComponentName(context, NotifyListener::class.java)

    /** Phones with little memory have no notification access before Android 11. */
    fun supported(context: Context): Boolean =
        Build.VERSION.SDK_INT > Build.VERSION_CODES.Q ||
            !(context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).isLowRamDevice

    fun granted(context: Context): Boolean = runCatching {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .isNotificationListenerAccessGranted(component(context))
        } else {
            Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners")
                .orEmpty().split(':')
                .any { ComponentName.unflattenFromString(it) == component(context) }
        }
    }.getOrDefault(false)

    fun wanted(store: SleepStore): Boolean =
        store.appConsent && store.alarms().any { it.isApp && it.enabled }

    /**
     * Connects when an app alarm is on, disconnects when none is. Also repairs
     * the connection, which Android sometimes loses after an app update.
     */
    fun refresh(context: Context) {
        if (!SleepHub.userUnlocked(context)) return
        try {
            if (!wanted(SleepStore.of(context))) {
                if (NotifyListener.connected) NotifyListener.instance?.requestUnbind()
            } else if (!NotifyListener.connected && granted(context)) {
                NotificationListenerService.requestRebind(component(context))
            }
        } catch (error: Exception) {
            Log.w(TAG, "Could not change the connection", error)
        }
    }

    /** Our own switch on Android 11+, else the list of all apps. */
    fun settingsIntents(context: Context): List<Intent> = buildList {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            add(
                Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
                    Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                    component(context).flattenToString(),
                ),
            )
        }
        add(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
    }
}
