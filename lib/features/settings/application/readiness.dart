import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/permission_service.dart';
import '../../alarms/application/alarm_controller.dart';
import '../../alarms/domain/alarm.dart';
import '../../sleep/application/sleep_controller.dart';
import '../../sleep/domain/sleep_state.dart';
import '../../sleep/domain/wake_alarm.dart';
import 'settings_controller.dart';

/// Everything the user may have to allow, and what it is good for.
enum Need {
  notifications('Notifications', 'To show the alarm and its Stop button'),
  fullScreen('Full-screen alarms', 'To open over the lock screen'),
  exact('Exact timing', 'To ring at the very minute'),
  gps('Location services', 'GPS must be on'),
  location('Location access', 'While using the app'),
  background('Background location', 'Choose "Allow all the time"'),
  battery('Battery exemption', 'So Android does not close the watcher'),
  appAccess('Notification access', 'To notice the apps you picked');

  const Need(this.label, this.why);
  final String label;
  final String why;
}

/// What somebody is about to use.
enum Feature {
  alarm(<Need>[Need.notifications, Need.fullScreen, Need.exact]),
  sleep(<Need>[Need.notifications, Need.fullScreen, Need.exact]),
  place(<Need>[
    Need.gps,
    Need.location,
    Need.background,
    Need.battery,
    Need.notifications,
    Need.fullScreen,
  ]),
  app(<Need>[Need.appAccess, Need.notifications, Need.fullScreen]);

  const Feature(this.needs);
  final List<Need> needs;

  static Feature? parse(String? name) => values.asNameMap()[name];
}

class Readiness {
  const Readiness({
    this.missing = const <Need>{},
    this.used = const <Feature>{Feature.alarm},
  });

  /// Not allowed yet, whether or not it matters to this user.
  final Set<Need> missing;

  /// What this user has switched on.
  final Set<Feature> used;

  bool has(Need need) => !missing.contains(need);

  List<Need> missingFor(Feature f) => <Need>[
        for (final Need n in f.needs)
          if (missing.contains(n)) n,
      ];

  /// Missing, and needed by something that is on.
  List<Need> get urgent => <Need>[
        for (final Need n in Need.values)
          if (missing.contains(n) &&
              used.any((Feature f) => f.needs.contains(n)))
            n,
      ];
}

/// Unknown counts as allowed: no false alarm while the app starts.
final Provider<Readiness> readinessProvider = Provider<Readiness>((Ref ref) {
  final PermissionStatusSnapshot? p = ref.watch(permissionStatusProvider).value;
  final SleepSnapshot? snap = ref.watch(sleepSnapshotProvider).value;
  final List<Alarm> places =
      ref.watch(alarmListProvider).value ?? const <Alarm>[];
  return Readiness(
    missing: <Need>{
      if (p != null) ...<Need>{
        if (!p.notifications) Need.notifications,
        if (!p.fullScreenIntent) Need.fullScreen,
        if (!p.locationServiceEnabled) Need.gps,
        if (!p.locationWhenInUse) Need.location,
        if (!p.locationAlways) Need.background,
        if (!p.ignoringBatteryOptimizations) Need.battery,
      },
      if (snap != null && !snap.exact) Need.exact,
      if (snap != null && snap.appAccess.supported && !snap.appAccess.ready)
        Need.appAccess,
    },
    used: <Feature>{
      Feature.alarm,
      if (places.any((Alarm a) => a.isEnabled)) Feature.place,
      if (snap?.alarms.any((WakeAlarm a) => a.isApp && a.enabled) ?? false)
        Feature.app,
    },
  );
});

/// What [guideToPermissions] has already asked for since the app started.
final Provider<Set<String>> guidedProvider =
    Provider<Set<String>>((Ref ref) => <String>{});
