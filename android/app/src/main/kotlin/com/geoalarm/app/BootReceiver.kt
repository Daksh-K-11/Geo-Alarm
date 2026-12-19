package com.geoalarm.app

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log

/**
 * Restarts location monitoring after the device reboots (or after the app is
 * updated in place).
 *
 * The receiver deliberately does **not** decide whether monitoring is needed:
 * it cannot read the Drift/SQLite database from Kotlin. It simply starts the
 * foreground service, whose Dart entry point opens the database, counts the
 * enabled alarms and immediately stops itself again if there are none. That
 * keeps a single source of truth for the "run only when there is at least one
 * enabled alarm" rule.
 *
 * Declared android:exported="false": BOOT_COMPLETED and MY_PACKAGE_REPLACED
 * are delivered by the system regardless, and no other app may trigger it.
 */
class BootReceiver : BroadcastReceiver() {

    private companion object {
        const val TAG = "GeoAlarmBootReceiver"
        const val SERVICE = "id.flutter.flutter_background_service.BackgroundService"

        val BOOT_ACTIONS = setOf(
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.QUICKBOOT_POWERON",
            "com.htc.intent.action.QUICKBOOT_POWERON"
        )
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action !in BOOT_ACTIONS) return

        // A location-type foreground service started from the background
        // (which a boot broadcast is) requires the location runtime permission
        // and, on Android 10+, "Allow all the time". Without them Android 14+
        // throws inside startForeground() and then kills the app with
        // ForegroundServiceDidNotStartInTimeException. Skip instead: the user
        // gets monitoring back the next time they open the app.
        if (!hasLocationPermissionForBackgroundStart(context)) {
            Log.w(TAG, "Location permission missing; not restarting monitoring")
            return
        }

        try {
            val serviceIntent = Intent().setClassName(context.packageName, SERVICE)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(serviceIntent)
            } else {
                context.startService(serviceIntent)
            }
            Log.i(TAG, "Monitoring service restarted after ${intent.action}")
        } catch (error: Exception) {
            // Never crash the boot broadcast: the user can still reopen the app,
            // which restores monitoring through AlarmController.restoreMonitoring().
            Log.e(TAG, "Could not restart the monitoring service", error)
        }
    }

    private fun hasLocationPermissionForBackgroundStart(context: Context): Boolean {
        fun granted(permission: String) =
            context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

        val foreground = granted(Manifest.permission.ACCESS_FINE_LOCATION) ||
            granted(Manifest.permission.ACCESS_COARSE_LOCATION)
        val background = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            granted(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        return foreground && background
    }
}
