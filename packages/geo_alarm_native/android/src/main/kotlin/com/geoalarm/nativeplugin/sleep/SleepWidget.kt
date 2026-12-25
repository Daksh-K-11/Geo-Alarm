package com.geoalarm.nativeplugin.sleep

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.text.format.DateFormat
import android.widget.RemoteViews
import com.geoalarm.nativeplugin.R
import android.util.Log
import java.util.Date

/** Home screen widget: the next wake alarm, and a tap into Tonight. */
class SleepWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        refresh(context)

    companion object {
        /** Never throws: a widget must not get in the way of an alarm. */
        fun refresh(context: Context) {
            // Widgets do not exist before the first unlock after a reboot.
            if (!SleepHub.userUnlocked(context)) return
            try {
                draw(context)
            } catch (error: Exception) {
                Log.w("GeoAlarmWidget", "Could not refresh", error)
            }
        }

        private fun draw(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, SleepWidget::class.java))
            if (ids.isEmpty()) return
            val next = WakeScheduler.soonest(context)
            val views = RemoteViews(context.packageName, R.layout.geo_alarm_sleep_widget).apply {
                setTextViewText(
                    R.id.widget_time,
                    next?.let { WakeNotifications.time(context, it.second) } ?: "Off",
                )
                setTextViewText(
                    R.id.widget_day,
                    next?.let { DateFormat.format("EEEE", Date(it.second)) } ?: "No alarm set",
                )
                setOnClickPendingIntent(
                    R.id.widget_root,
                    WakeNotifications.openApp(context, WakeNotifications.ACTION_TONIGHT),
                )
            }
            manager.updateAppWidget(ids, views)
        }
    }
}
