package com.geoalarm.app

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import com.geoalarm.nativeplugin.sleep.WakeRingService
import io.flutter.embedding.android.FlutterActivity

/**
 * The single Flutter activity.
 *
 * Lock-screen policy (security-relevant):
 *  * The activity may appear over the keyguard ONLY when it was launched by a
 *    ringing alarm's full-screen intent (place alarm or wake alarm). Every other launch (launcher icon,
 *    monitoring notification, Dismiss action button) stays behind the
 *    keyguard, so a locked phone never exposes the user's saved places.
 *  * The keyguard is NOT dismissed: like the stock Clock app the alarm is shown
 *    on top of the lock screen and can be stopped without unlocking. Calling
 *    requestDismissKeyguard() here would pop the PIN bouncer over the STOP
 *    button.
 *  * Once the alarm is stopped, the Dart ring screen switches the flags off
 *    again via the geo_alarm_native plugin (setShowOverLockScreen).
 *
 * All other native work lives in the `geo_alarm_native` plugin, because the
 * background service runs in a separate FlutterEngine that never sees an
 * Activity-scoped MethodChannel.
 */
class MainActivity : FlutterActivity() {

    private companion object {
        /** Intent action flutter_local_notifications uses for a body / full-screen tap. */
        const val SELECT_NOTIFICATION = "SELECT_NOTIFICATION"

        /** Extra flutter_local_notifications stores the payload under. */
        const val PAYLOAD = "payload"

        /** Payload of non-alarm notifications (monitoring card, warnings). */
        const val HOME_PAYLOAD = "home"

        /** A ringing wake alarm's full-screen intent (geo_alarm_native). */
        const val ACTION_WAKE = "com.geoalarm.app.WAKE"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyLockScreenPolicy(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        applyLockScreenPolicy(intent)
    }

    private fun applyLockScreenPolicy(intent: Intent?) {
        val payload = intent?.getStringExtra(PAYLOAD)
        val isPlaceAlarm = intent?.action == SELECT_NOTIFICATION &&
            !payload.isNullOrEmpty() &&
            payload != HOME_PAYLOAD
        // This activity is exported, so another app could send ACTION_WAKE:
        // believe it only while a wake alarm really rings.
        val isAlarmLaunch = isPlaceAlarm ||
            (intent?.action == ACTION_WAKE && WakeRingService.running)
        setShowOverLockScreen(isAlarmLaunch)
    }

    private fun setShowOverLockScreen(enabled: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(enabled)
            setTurnScreenOn(enabled)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (enabled) window.addFlags(flags) else window.clearFlags(flags)
        }
        if (enabled) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }
}
