package com.geoalarm.nativeplugin.sleep

import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationManager
import android.app.Person
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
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

    private val seen = SeenParts()
    private val calls = CallWatch()
    private val main = Handler(Looper.getMainLooper())

    override fun onListenerConnected() {
        instance = this
        connected = true
        noteShowing()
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
        main.removeCallbacksAndMessages(null)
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
        sbn ?: return
        seen.forget(sbn.key)
        calls.ended(sbn.packageName, sbn.key, System.currentTimeMillis())
    }

    private fun check(sbn: StatusBarNotification) {
        if (alarmsFor(sbn).isEmpty()) return
        if (!isSummary(sbn)) return compare(sbn)
        // "5 messages from 2 chats": the messages usually come as their own,
        // right before or after it. Some apps post nothing but this.
        hold(SUMMARY_WAIT_MS + 3_000L)
        main.postDelayed({
            runCatching { if (isAlone(sbn)) compare(sbn) }
        }, SUMMARY_WAIT_MS)
    }

    /** Alarms waiting for the app that posted [sbn]; only its name is read. */
    private fun alarmsFor(sbn: StatusBarNotification): List<WakeAlarm> {
        val store = SleepStore.of(this)
        if (!store.appConsent || sbn.packageName == packageName) return emptyList()
        // The same app in a work profile is a different app to the user.
        if (sbn.user != Process.myUserHandle()) return emptyList()
        return store.alarms().filter { it.isApp && it.enabled && it.appPackage == sbn.packageName }
    }

    /** What is already showing is not news, also when it is refreshed later. */
    fun noteShowing() {
        runCatching {
            for (sbn in activeNotifications.orEmpty()) {
                if (alarmsFor(sbn).isEmpty()) continue
                seen.fresh(sbn.key, NotifyReader.parts(sbn.notification))
                noteCall(sbn, old = true)
            }
        }
    }

    private fun noteCall(sbn: StatusBarNotification, old: Boolean = false): Boolean = calls.note(
        app = sbn.packageName,
        key = sbn.key,
        kind = NotifyReader.call(sbn),
        now = System.currentTimeMillis(),
        showing = runCatching {
            activeNotifications.filter { it.packageName == sbn.packageName }.map { it.key }.toSet()
        }.getOrNull(),
        old = old,
    )

    private fun isSummary(sbn: StatusBarNotification) =
        sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0

    private fun isAlone(summary: StatusBarNotification) = activeNotifications.orEmpty().none {
        it.groupKey == summary.groupKey && !isSummary(it)
    }

    /**
     * For "Try it": how many notifications of the app are showing, and how
     * many of them [alarm] would ring for. Numbers only, never what they say.
     */
    fun tryOut(alarm: WakeAlarm): IntArray {
        val all = activeNotifications.orEmpty().filter {
            it.packageName == alarm.appPackage && it.user == Process.myUserHandle() &&
                (!isSummary(it) || isAlone(it))
        }
        val hits = all.count {
            val n = it.notification
            alarm.rule.matches(
                NotifyReader.from(n),
                NotifyReader.parts(n).joinToString("\n") { p -> p.text },
                NotifyReader.isStatus(it),
                NotifyReader.call(it).let { c -> c == CallKind.LIVE || c == CallKind.MISSED },
            )
        }
        return intArrayOf(all.size, hits)
    }

    /** The system may doze off again before the alarm rings. */
    private fun hold(ms: Long) = (getSystemService(Context.POWER_SERVICE) as PowerManager)
        .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "GeoAlarm::NotifyListener")
        .acquire(ms)

    private fun compare(sbn: StatusBarNotification) {
        val store = SleepStore.of(this)
        val n = sbn.notification
        val call = noteCall(sbn)
        val news = seen.fresh(sbn.key, NotifyReader.parts(n))
        if (news.isEmpty()) return
        val from = NotifyReader.from(n)
        val text = news.joinToString("\n")
        val status = NotifyReader.isStatus(sbn)

        val now = System.currentTimeMillis()
        val alarm = alarmsFor(sbn)
            .filter { it.rule.activeAt(now) && it.rule.matches(from, text, status, call) }
            // Once per call, not each time somebody joins or leaves.
            .filter { !call || calls.mayRing(sbn.packageName, it.id) }
            // "From Mum" wins over "anything".
            .minByOrNull { if (it.rule.match == NotifyRule.ANY) 1 else 0 }
            ?: return
        val busy = store.snooze(alarm.id) != null ||
            store.ring?.optJSONObject("alarm")?.optString("id") == alarm.id
        if (busy || !alarm.rule.rested(store.fired(alarm.id), now)) return

        hold(20_000L)
        Log.i(TAG, "App alarm rings")
        WakeController.fireForApp(applicationContext, alarm.id)
    }

    companion object {
        private const val TAG = "GeoAlarmNotify"
        private const val SUMMARY_WAIT_MS = 1_500L

        @Volatile
        internal var instance: NotifyListener? = null

        @Volatile
        internal var connected = false
    }
}

/**
 * Gathers what a notification says from the many places apps put it. Only
 * ever called for apps the user picked.
 */
object NotifyReader {
    private const val MAX_CHARS = 8000

    /** Bars, players and "running" notices: a state, not a message. */
    fun isStatus(sbn: StatusBarNotification): Boolean =
        (sbn.isOngoing && messages(sbn.notification.extras).isEmpty()) ||
            sbn.notification.category in statuses

    private val statuses = setOf(
        Notification.CATEGORY_PROGRESS,
        Notification.CATEGORY_SERVICE,
        Notification.CATEGORY_TRANSPORT,
    )

    /** A call or a message? */
    fun call(sbn: StatusBarNotification): CallKind {
        val n = sbn.notification
        val x = n.extras
        return CallSigns.kind(
            category = n.category,
            channel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) n.channelId else null,
            chat = messages(x).isNotEmpty(),
            callStyle = x.getString(Notification.EXTRA_TEMPLATE).orEmpty().endsWith("\$CallStyle"),
            fullScreen = n.fullScreenIntent != null,
            ongoing = sbn.isOngoing,
            lines = listOfNotNull(
                x.getCharSequence(Notification.EXTRA_TITLE),
                x.getCharSequence(Notification.EXTRA_TEXT),
            ).map { it.toString() },
        )
    }

    /** Who or what it is from. */
    @Suppress("DEPRECATION")
    fun from(n: Notification): String {
        val x = n.extras
        // In a group chat the title is the group; the sender is in the message.
        val last = messages(x).lastOrNull()
        val sender = last?.getCharSequence("sender")
            ?: if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                (last?.getParcelable("sender_person") as? Person)?.name
            } else null
        return join(
            x.getCharSequence(Notification.EXTRA_TITLE),
            x.getCharSequence(Notification.EXTRA_TITLE_BIG),
            x.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE),
            sender,
            address(x),
        )
    }

    /** The mail address of a single sender, as mail apps attach it. */
    @Suppress("DEPRECATION")
    private fun address(x: Bundle): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return null
        val people = x.getParcelableArrayList<Person>(Notification.EXTRA_PEOPLE_LIST)
        return people?.singleOrNull()?.uri?.takeIf { it.startsWith("mailto:") }
            ?.removePrefix("mailto:")
    }

    /** Everything it says, piece by piece. */
    @Suppress("DEPRECATION")
    fun parts(n: Notification): List<NotifyPart> {
        val x = n.extras
        val at = n.`when`
        val parts = mutableListOf<NotifyPart>()
        fun add(text: CharSequence?, stamp: Long = at) {
            if (!text.isNullOrBlank()) parts += NotifyPart(text.toString().take(MAX_CHARS), stamp)
        }
        for (m in messages(x)) add(m.getCharSequence("text"), m.getLong("time"))
        add(x.getCharSequence(Notification.EXTRA_TITLE))
        add(x.getCharSequence(Notification.EXTRA_TEXT))
        add(x.getCharSequence(Notification.EXTRA_BIG_TEXT))
        // Lists of the latest messages: the old ones come along every time.
        x.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.forEach { add(it, 0) }
        add(x.getCharSequence(Notification.EXTRA_SUB_TEXT), 0)
        add(x.getCharSequence(Notification.EXTRA_SUMMARY_TEXT), 0)
        add(x.getCharSequence(Notification.EXTRA_INFO_TEXT), 0)
        // For apps that draw their own notification, often the only text.
        add(n.tickerText)
        // Longer versions meant for watches.
        runCatching {
            for (page in Notification.WearableExtender(n).pages) {
                add(page.extras.getCharSequence(Notification.EXTRA_TEXT), 0)
                add(page.extras.getCharSequence(Notification.EXTRA_BIG_TEXT), 0)
            }
        }
        return parts
    }

    @Suppress("DEPRECATION")
    private fun messages(x: Bundle): List<Bundle> =
        x.getParcelableArray(Notification.EXTRA_MESSAGES)?.filterIsInstance<Bundle>().orEmpty()

    private fun join(vararg parts: CharSequence?): String =
        parts.filterNotNull().map { it.toString() }.distinct().joinToString("\n").take(MAX_CHARS)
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
        store.appConsent && (trying || store.alarms().any { it.isApp && it.enabled })

    /** "Try it" was tapped: stay connected for a moment. */
    @Volatile
    private var trying = false

    /**
     * Compares [alarm] with what its app is showing right now; see
     * [NotifyListener.tryOut]. Null if Android did not connect in time.
     */
    fun tryOut(context: Context, alarm: WakeAlarm, answer: (IntArray?) -> Unit) {
        if (!SleepStore.of(context).appConsent || !granted(context)) return answer(null)
        val main = Handler(Looper.getMainLooper())
        val until = System.currentTimeMillis() + 4_000
        trying = true
        refresh(context)
        fun look() {
            val live = NotifyListener.instance?.takeIf { NotifyListener.connected }
            if (live == null && System.currentTimeMillis() < until) {
                main.postDelayed(::look, 150)
                return
            }
            val found = live?.let { runCatching { it.tryOut(alarm) }.getOrNull() }
            trying = false
            refresh(context)
            answer(found)
        }
        look()
    }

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
