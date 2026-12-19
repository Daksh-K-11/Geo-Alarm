import 'package:geo_alarm_native/geo_alarm_native.dart';

/// Wake lock + alarm stream control.
///
/// Delegates to the `geo_alarm_native` plugin, which is registered in **both**
/// Flutter engines. The previous implementation used a `MethodChannel` handler
/// installed by `MainActivity`, which does not exist in the background isolate
/// where the alarm actually rings: every call threw `MissingPluginException`,
/// so the CPU lock and the screen wake silently never happened.
class WakeLockService {
  const WakeLockService();

  /// [wakeScreen] false keeps only the CPU awake (PARTIAL_WAKE_LOCK).
  /// [timeout] should outlast the ring limit; the OS releases the lock then
  /// even if nothing else does.
  Future<void> acquire({bool wakeScreen = true, Duration? timeout}) =>
      GeoAlarmNative.acquireWakeLock(wakeScreen: wakeScreen, timeout: timeout);

  Future<void> release() => GeoAlarmNative.releaseWakeLock();
}
