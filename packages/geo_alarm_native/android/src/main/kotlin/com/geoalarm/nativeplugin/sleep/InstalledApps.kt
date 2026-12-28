package com.geoalarm.nativeplugin.sleep

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import java.io.ByteArrayOutputStream

/** The apps an app alarm can be set for: those with an icon in the launcher. */
object InstalledApps {
    private const val ICON_PX = 120

    fun list(context: Context): List<Map<String, String>> {
        val packages = context.packageManager
        return packages
            .queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
            .map { it.activityInfo.applicationInfo }
            .distinctBy { it.packageName }
            .filter { it.packageName != context.packageName }
            .map { mapOf("package" to it.packageName, "name" to it.loadLabel(packages).toString()) }
    }

    /** PNG, or null if the app is gone. */
    fun icon(context: Context, name: String): ByteArray? = runCatching {
        val drawable = context.packageManager.getApplicationIcon(name)
        val bitmap = Bitmap.createBitmap(ICON_PX, ICON_PX, Bitmap.Config.ARGB_8888)
        drawable.setBounds(0, 0, ICON_PX, ICON_PX)
        drawable.draw(Canvas(bitmap))
        ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            .toByteArray().also { bitmap.recycle() }
    }.getOrNull()

    fun installed(context: Context, name: String): Boolean =
        runCatching { context.packageManager.getApplicationInfo(name, 0).enabled }.getOrDefault(false)
}
