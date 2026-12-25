import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// File locations shared by the three isolates (UI, foreground service and
/// notification-action handler).
///
/// Paths come from `path_provider`, which resolves the *current user's*
/// sandbox. The previous code hard-coded `/data/user/0/<package>/...`, which
/// is wrong for work profiles and secondary users (`/data/user/10/...`), so
/// the dismiss / snooze markers silently never matched there.
class AppPaths {
  const AppPaths._();

  /// Only used if `path_provider` itself fails (very rare OEM bugs); it is the
  /// value `getTemporaryDirectory()` returns for the primary user anyway, so
  /// behaviour is never worse than before.
  static const String _legacyCacheDir = '/data/user/0/com.vigilalarm.app/cache';

  /// Cross-isolate marker written when the user taps *Dismiss* on the alarm
  /// notification while the UI is not running.
  static const String dismissMarker = 'dismissed_alarm.txt';

  /// Same, for the *Snooze* action.
  static const String snoozeMarker = 'snoozed_alarm.txt';

  /// Marker written by the "Snooze for 2 hrs" action on the location warning.
  static const String snoozeLocationWarningMarker =
      'snooze_location_warning.txt';

  /// Marker written by the "Check location" action.
  static const String checkLocationMarker = 'check_location.txt';

  /// Prefix of the "alarm done" markers older versions left in the cache
  /// (cleaned up by Erase all data).
  static const String doneNotificationPrefix = 'done_notif_';

  static Future<Directory> cacheDir() async {
    try {
      return await getTemporaryDirectory().timeout(const Duration(seconds: 3));
    } catch (_) {
      if (Platform.isAndroid) return Directory(_legacyCacheDir);
      return Directory.systemTemp;
    }
  }

  static Future<File> cacheFile(String name) async =>
      File(p.join((await cacheDir()).path, name));

  /// Persistent (non-cache) folder for user-picked ringtones. The cache dir is
  /// NOT safe for these: Android clears it under storage pressure, which made
  /// custom ringtones silently fall back to the bundled tone.
  static Future<Directory> ringtonesDir() async {
    final Directory support = await getApplicationSupportDirectory();
    final Directory dir = Directory(p.join(support.path, 'ringtones'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }
}
