package com.geoalarm.nativeplugin

import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.view.WindowManager
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority
import com.geoalarm.nativeplugin.sleep.SleepChannel
import com.geoalarm.nativeplugin.sleep.SleepHub
import com.geoalarm.nativeplugin.sleep.WakeNotifications
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.security.MessageDigest

/**
 * Native glue of the app.
 *
 * Registered by GeneratedPluginRegistrant, which means it is attached to EVERY
 * FlutterEngine in the process: the UI engine, the background-service engine
 * and the notification-action engine. That has one important consequence:
 * **anything that must survive across engines is process-wide state**
 * (companion object / SharedPreferences), never a per-instance field.
 *
 * Example of the bug this prevents: the service engine raises the alarm volume
 * and takes the wake lock, then the user taps STOP in the UI engine. With
 * per-instance fields the UI engine's plugin instance had no saved volume and
 * no wake-lock handle, so the user's alarm volume stayed at maximum forever
 * and the screen wake lock was held until its timeout.
 */
class GeoAlarmNativePlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {

    private companion object {
        const val CHANNEL = "com.geoalarm.app/native"
        const val WAKE_LOCK_TAG = "GeoAlarm::AlarmWakeLock"

        /**
         * Safety net when the caller gives no timeout. The alarm passes its
         * own (ring limit + margin), clamped to [MAX_WAKE_LOCK_TIMEOUT_MS].
         */
        const val WAKE_LOCK_TIMEOUT_MS = 15 * 60 * 1000L
        const val MAX_WAKE_LOCK_TIMEOUT_MS = 35 * 60 * 1000L

        /** startResolutionForResult request code for the location dialog. */
        const val REQUEST_LOCATION_SETTINGS = 0x6A1E

        const val PREFS = "geo_alarm_native"
        const val KEY_PREVIOUS_ALARM_VOLUME = "previous_alarm_volume"
        const val KEY_PREVIOUS_MEDIA_VOLUME = "previous_media_volume"
        const val MAPS_KEY_META = "com.google.android.geo.API_KEY"

        private val lock = Any()

        /** Shared across engines so any engine can stop what another started. */
        @Volatile
        var sharedVibrator: Vibrator? = null

        /** Shared across engines; see class comment. Guarded by [lock]. */
        var sharedWakeLock: PowerManager.WakeLock? = null
    }

    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private var sleep: SleepChannel? = null

    /** Widget and notification taps that should land on the Tonight tab. */
    private val newIntentListener = PluginRegistry.NewIntentListener { intent ->
        noteLaunch(intent)
        false
    }

    private fun noteLaunch(intent: Intent?) {
        SleepHub.launchAction = when (intent?.action) {
            WakeNotifications.ACTION_TONIGHT -> "tonight"
            WakeNotifications.ACTION_ALARMS -> "alarms"
            else -> return
        }
        SleepHub.changed()
    }

    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null

    /** The Dart call waiting for the "turn on location" dialog's answer. */
    private var pendingLocationResult: MethodChannel.Result? = null

    private val activityResultListener =
        PluginRegistry.ActivityResultListener { requestCode, resultCode, _ ->
            if (requestCode != REQUEST_LOCATION_SETTINGS) return@ActivityResultListener false
            val pending = pendingLocationResult
            pendingLocationResult = null
            pending?.success(if (resultCode == Activity.RESULT_OK) "enabled" else "declined")
            true
        }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
        sleep = SleepChannel(context, binding.binaryMessenger)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        // Deliberately does NOT release the wake lock or stop vibration: they
        // are process-wide and may belong to a different, still running engine
        // (e.g. the user swipes the UI away while the service engine rings).
        channel.setMethodCallHandler(null)
        sleep?.dispose()
        sleep = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        attach(binding)
        noteLaunch(binding.activity.intent)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        attach(binding)
    }

    override fun onDetachedFromActivity() {
        detach()
    }

    override fun onDetachedFromActivityForConfigChanges() {
        detach()
    }

    private fun attach(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(activityResultListener)
        binding.addOnNewIntentListener(newIntentListener)
        activity = binding.activity
        activity?.volumeControlStream = AudioManager.STREAM_ALARM
    }

    private fun detach() {
        activityBinding?.removeActivityResultListener(activityResultListener)
        activityBinding?.removeOnNewIntentListener(newIntentListener)
        activityBinding = null
        activity = null
        // The dialog's answer can no longer arrive: never leave Dart waiting.
        pendingLocationResult?.success("unavailable")
        pendingLocationResult = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "acquireWakeLock" -> {
                    acquireWakeLock(
                        call.argument<Boolean>("wakeScreen") ?: true,
                        call.argument<Number>("timeoutMs")?.toLong(),
                    )
                    result.success(null)
                }
                "moveTaskToBack" -> {
                    // Back to whatever the user was doing (or the lock screen),
                    // keeping the app warm in Recents.
                    result.success(activity?.moveTaskToBack(true) ?: false)
                }
                // Answers asynchronously, from the dialog.
                "requestLocationService" -> requestLocationService(result)
                "releaseWakeLock" -> {
                    releaseWakeLock()
                    result.success(null)
                }
                "maximiseAlarmVolume" -> {
                    maximiseAlarmVolume()
                    result.success(null)
                }
                "restoreAlarmVolume" -> {
                    restoreVolumes()
                    result.success(null)
                }
                "setVolumeControlStreamToAlarm" -> {
                    activity?.volumeControlStream = AudioManager.STREAM_ALARM
                    result.success(null)
                }
                "setVolumeControlStreamToMedia" -> {
                    activity?.volumeControlStream = AudioManager.STREAM_MUSIC
                    result.success(null)
                }
                "isHeadsetConnected" -> result.success(isHeadsetConnected())
                "ensureMediaVolume" -> {
                    ensureMediaVolume(call.argument<Double>("minFraction") ?: 0.4)
                    result.success(null)
                }
                "resetVolumeControlStream" -> {
                    activity?.volumeControlStream = AudioManager.USE_DEFAULT_STREAM_TYPE
                    result.success(null)
                }
                "setShowOverLockScreen" -> {
                    setShowOverLockScreen(call.argument<Boolean>("enabled") ?: false)
                    result.success(null)
                }
                "setBrightness" -> {
                    // 0..1, or negative for the user's own brightness.
                    val level = call.argument<Double>("level") ?: -1.0
                    activity?.window?.let { window ->
                        window.attributes = window.attributes.apply {
                            screenBrightness =
                                if (level < 0) -1f else level.toFloat().coerceIn(0.01f, 1f)
                        }
                    }
                    result.success(null)
                }
                "keepScreenOn" -> {
                    val on = call.argument<Boolean>("enabled") ?: false
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    activity?.window?.let { if (on) it.addFlags(flag) else it.clearFlags(flag) }
                    result.success(null)
                }
                "defaultAlarmUri" -> result.success(defaultAlarmUri())
                "isIgnoringBatteryOptimizations" ->
                    result.success(isIgnoringBatteryOptimizations())
                "requestIgnoreBatteryOptimizations" -> {
                    requestIgnoreBatteryOptimizations()
                    result.success(null)
                }
                "canUseFullScreenIntent" -> result.success(canUseFullScreenIntent())
                "requestFullScreenIntentPermission" -> {
                    requestFullScreenIntentPermission()
                    result.success(null)
                }
                "openOemAutoStartSettings" -> {
                    openOemAutoStartSettings()
                    result.success(null)
                }
                "appIdentity" -> result.success(appIdentity())
                "startVibration" -> {
                    val rawPattern = call.argument<List<Number>>("pattern")
                    startVibration(rawPattern?.map { it.toLong() })
                    result.success(null)
                }
                "stopVibration" -> {
                    stopVibration()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            // Never let native glue break the alarm: report and carry on.
            result.error("geo_alarm_native", error.message, null)
        }
    }

    /**
     * Lets the Activity appear over the keyguard (and keeps the screen on)
     * ONLY while an alarm is ringing. Enabling this permanently would expose
     * the whole app — including saved home/work locations — on a locked phone.
     */
    private fun setShowOverLockScreen(enabled: Boolean) {
        val host = activity ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            host.setShowWhenLocked(enabled)
            host.setTurnScreenOn(enabled)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (enabled) host.window.addFlags(flags) else host.window.clearFlags(flags)
        }
        if (enabled) {
            host.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            host.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    /**
     * Package name, SHA-1 of the certificate this APK is *currently* signed
     * with (Google Play's app-signing key in production, your debug key during
     * development) and the Maps API key from the manifest.
     *
     * Used to call Google REST APIs (Places) with an Android-restricted key:
     * Google checks the X-Android-Package / X-Android-Cert headers against the
     * key's allowed apps. Reading the key from the manifest keeps
     * local.properties the single source of truth for it.
     */
    private fun appIdentity(): Map<String, String?> {
        val pm = context.packageManager
        val pkg = context.packageName

        val apiKey: String? = try {
            @Suppress("DEPRECATION")
            pm.getApplicationInfo(pkg, PackageManager.GET_META_DATA)
                .metaData?.getString(MAPS_KEY_META)
        } catch (_: Exception) {
            null
        }

        val signatures: Array<Signature>? = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(pkg, PackageManager.GET_SIGNING_CERTIFICATES)
                    .signingInfo?.apkContentsSigners
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(pkg, PackageManager.GET_SIGNATURES).signatures
            }
        } catch (_: Exception) {
            null
        }

        val sha1 = signatures?.firstOrNull()?.let { signature ->
            MessageDigest.getInstance("SHA-1")
                .digest(signature.toByteArray())
                .joinToString("") { byte -> "%02X".format(byte) }
        }

        val (versionName, versionCode) = try {
            val info = pm.getPackageInfo(pkg, 0)
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
            info.versionName to code.toString()
        } catch (_: Exception) {
            null to null
        }

        return mapOf(
            "packageName" to pkg,
            "sha1" to sha1,
            "mapsApiKey" to apiKey,
            "versionName" to versionName,
            "versionCode" to versionCode,
        )
    }

    private fun startVibration(pattern: List<Long>?) {
        stopVibration()

        val vib: Vibrator? = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val manager =
                    context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                manager?.defaultVibrator
                    ?: (context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator)
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
        } catch (_: Exception) {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

        if (vib == null || !vib.hasVibrator()) return
        sharedVibrator = vib

        val timings = if (pattern.isNullOrEmpty()) longArrayOf(0, 800, 600) else pattern.toLongArray()

        val attributes = AudioAttributes.Builder()
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .setUsage(AudioAttributes.USAGE_ALARM)
            .build()

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vib.vibrate(VibrationEffect.createWaveform(timings, 0), attributes)
            } else {
                @Suppress("DEPRECATION")
                vib.vibrate(timings, 0, attributes)
            }
        } catch (_: Exception) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vib.vibrate(VibrationEffect.createWaveform(timings, 0))
                } else {
                    @Suppress("DEPRECATION")
                    vib.vibrate(timings, 0)
                }
            } catch (_: Exception) {
            }
        }
    }

    private fun stopVibration() {
        try {
            sharedVibrator?.cancel()
        } catch (_: Exception) {
        }
        sharedVibrator = null
    }

    /**
     * SCREEN_BRIGHT_WAKE_LOCK + ACQUIRE_CAUSES_WAKEUP lights the display from a
     * headless service; PARTIAL keeps only the CPU.
     */
    /**
     * Turns location on in place, the way Google Maps does: Google Play
     * services' "For a better experience, turn on device location" dialog.
     *
     * Answers "enabled" (it is on, now or already), "declined" (the user said
     * no) or "unavailable" (no Play services, no Activity, or the device
     * cannot show the dialog). Only "unavailable" should fall back to the
     * system Location settings screen; a "no" is respected.
     */
    private fun requestLocationService(result: MethodChannel.Result) {
        val host = activity
        if (host == null) {
            result.success("unavailable")
            return
        }
        if (pendingLocationResult != null) {
            // A dialog is already up; never stack a second one.
            result.success("declined")
            return
        }
        try {
            val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 10_000L).build()
            val settings = LocationSettingsRequest.Builder()
                .addLocationRequest(request)
                .setAlwaysShow(true) // no "Never" option: this is the user's own tap
                .build()
            LocationServices.getSettingsClient(host)
                .checkLocationSettings(settings)
                .addOnSuccessListener { result.success("enabled") }
                .addOnFailureListener { error ->
                    if (error is ResolvableApiException) {
                        try {
                            pendingLocationResult = result
                            error.startResolutionForResult(host, REQUEST_LOCATION_SETTINGS)
                        } catch (_: Exception) {
                            pendingLocationResult = null
                            result.success("unavailable")
                        }
                    } else {
                        // SETTINGS_CHANGE_UNAVAILABLE (e.g. airplane mode) or no
                        // Play services.
                        result.success("unavailable")
                    }
                }
        } catch (_: Throwable) {
            // Devices without Google Play services.
            pendingLocationResult = null
            result.success("unavailable")
        }
    }

    private fun acquireWakeLock(wakeScreen: Boolean, timeoutMs: Long?) {
        synchronized(lock) {
            if (sharedWakeLock?.isHeld == true) return

            val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager

            @Suppress("DEPRECATION")
            val flags = if (wakeScreen) {
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                    PowerManager.ACQUIRE_CAUSES_WAKEUP or
                    PowerManager.ON_AFTER_RELEASE
            } else {
                PowerManager.PARTIAL_WAKE_LOCK
            }

            sharedWakeLock = power.newWakeLock(flags, WAKE_LOCK_TAG).apply {
                setReferenceCounted(false)
                acquire(
                    (timeoutMs ?: WAKE_LOCK_TIMEOUT_MS)
                        .coerceIn(60_000L, MAX_WAKE_LOCK_TIMEOUT_MS),
                )
            }
        }
    }

    private fun releaseWakeLock() {
        synchronized(lock) {
            sharedWakeLock?.let { if (it.isHeld) it.release() }
            sharedWakeLock = null
        }
    }

    /**
     * The alarm stream is not silenced by the ringer's silent/vibrate switch,
     * so maxing it is how Android "permits" ignoring silent mode.
     *
     * The user's previous volume is persisted in SharedPreferences (not a
     * field) so it is restored correctly even if a different engine — or a
     * fresh process after a crash — performs the restore.
     */
    private fun maximiseAlarmVolume() =
        raiseStreamVolume(AudioManager.STREAM_ALARM, KEY_PREVIOUS_ALARM_VOLUME, 1.0)

    /**
     * Earphone ringing plays on the media stream. If its volume is so low
     * the alarm could go unheard, lift it to [minFraction] of maximum (never
     * higher: these are earphones, and 0.4 stays under Android's hearing
     * safety threshold), remembering the old level for [restoreVolumes].
     */
    private fun ensureMediaVolume(minFraction: Double) =
        raiseStreamVolume(AudioManager.STREAM_MUSIC, KEY_PREVIOUS_MEDIA_VOLUME, minFraction)

    /** Puts back every volume an alarm changed (alarm and media streams). */
    private fun restoreVolumes() {
        restoreStreamVolume(AudioManager.STREAM_ALARM, KEY_PREVIOUS_ALARM_VOLUME)
        restoreStreamVolume(AudioManager.STREAM_MUSIC, KEY_PREVIOUS_MEDIA_VOLUME)
    }

    /** Raises [stream] to at least [fraction] of its maximum, saving the old level. */
    private fun raiseStreamVolume(stream: Int, key: String, fraction: Double) {
        synchronized(lock) {
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = audio.getStreamMaxVolume(stream)
            val target = kotlin.math.ceil(max * fraction).toInt().coerceIn(1, max)
            val current = audio.getStreamVolume(stream)
            if (current >= target) return
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (!prefs.contains(key)) prefs.edit().putInt(key, current).commit()
            audio.setStreamVolume(stream, target, 0)
        }
    }

    private fun restoreStreamVolume(stream: Int, key: String) {
        synchronized(lock) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (!prefs.contains(key)) return
            val previous = prefs.getInt(key, -1)
            if (previous >= 0) {
                val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                audio.setStreamVolume(stream, previous, 0)
            }
            prefs.edit().remove(key).commit()
        }
    }

    private fun isHeadsetConnected(): Boolean = Headset.find(context) != null

    /**
     * The system default alarm tone, falling back to the ringtone and then to
     * the notification sound.
     */
    private fun defaultAlarmUri(): String? {
        val uri: Uri? = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getActualDefaultRingtoneUri(context, RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        return uri?.toString()
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return power.isIgnoringBatteryOptimizations(context.packageName)
    }

    @Suppress("BatteryLife") // The app is an alarm clock. This is the use case.
    private fun requestIgnoreBatteryOptimizations() {
        if (isIgnoringBatteryOptimizations()) return
        val intent = Intent(
            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
            Uri.parse("package:${context.packageName}")
        )
        if (!launch(intent)) openAppSettings()
    }

    /** Android 14 (API 34) gates full-screen intents behind a user grant. */
    private fun canUseFullScreenIntent(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return true
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return manager.canUseFullScreenIntent()
    }

    private fun requestFullScreenIntentPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return
        val intent = Intent(
            Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
            Uri.parse("package:${context.packageName}")
        )
        if (!launch(intent)) openAppSettings()
    }

    /**
     * Vendor autostart screens are undocumented and move between ROM versions,
     * so every candidate is probed and we fall back to the standard app page.
     */
    private fun openOemAutoStartSettings() {
        val candidates = listOf(
            "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.startupapp.StartupAppListActivity",
            "com.oppo.safe" to "com.oppo.safe.permission.startup.StartupAppListActivity",
            "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
            "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity",
            "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            "com.samsung.android.lool" to "com.samsung.android.sm.battery.ui.BatteryActivity",
            "com.letv.android.letvsafe" to "com.letv.android.letvsafe.AutobootManageActivity"
        )

        for ((pkg, cls) in candidates) {
            val intent = Intent().setClassName(pkg, cls)
            if (context.packageManager.resolveActivity(intent, 0) != null && launch(intent)) {
                return
            }
        }
        openAppSettings()
    }

    private fun openAppSettings() {
        launch(
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:${context.packageName}")
            )
        )
    }

    /** Prefers the Activity; falls back to a NEW_TASK launch from the service. */
    private fun launch(intent: Intent): Boolean = try {
        val host = activity
        if (host != null) {
            host.startActivity(intent)
        } else {
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
        true
    } catch (_: Exception) {
        false
    }
}
