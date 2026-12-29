import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../../../core/utils/app_logger.dart';
import '../domain/app_trigger.dart';
import '../domain/sleep_engine.dart';
import '../domain/sleep_state.dart';
import '../domain/wake_alarm.dart';

/// [SleepEngine] over the `geo_alarm_native` plugin (SleepChannel.kt).
///
/// Failures of a command are thrown, not swallowed: an alarm the user
/// believes is set must never be lost silently.
class NativeSleepEngine implements SleepEngine {
  const NativeSleepEngine();

  static const MethodChannel _methods = MethodChannel('com.geoalarm.app/sleep');
  static const EventChannel _events =
      EventChannel('com.geoalarm.app/sleep_events');
  static const EventChannel _shakes = EventChannel('com.geoalarm.app/shakes');
  static const AppLogger _log = AppLogger('NativeSleepEngine');

  Future<void> _do(String method, [Map<String, dynamic>? args]) =>
      _methods.invokeMethod<void>(method, args);

  Future<SleepSnapshot> _snapshot() async {
    final String raw = await _methods.invokeMethod<String>('snapshot') ?? '{}';
    return SleepSnapshot.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  @override
  Stream<SleepSnapshot> watch() {
    late final StreamController<SleepSnapshot> out;
    StreamSubscription<dynamic>? pings;
    bool reading = false;
    bool again = false;

    // Pings can arrive faster than snapshots are read: collapse them, but
    // always read once more after the last one.
    Future<void> refresh() async {
      if (reading) {
        again = true;
        return;
      }
      reading = true;
      do {
        again = false;
        try {
          final SleepSnapshot s = await _snapshot();
          if (!out.isClosed) out.add(s);
        } catch (error, stack) {
          _log.e('snapshot failed', error, stack);
          if (!out.isClosed) out.addError(error, stack);
        }
      } while (again && !out.isClosed);
      reading = false;
    }

    out = StreamController<SleepSnapshot>(
      onListen: () {
        pings = _events.receiveBroadcastStream().listen(
              (_) => refresh(),
              onError: (Object e) => _log.w('sleep events: $e'),
            );
        refresh();
      },
      onCancel: () => pings?.cancel(),
    );
    return out.stream;
  }

  @override
  Future<void> restore() => _do('restore');

  @override
  Future<void> saveAlarm(WakeAlarm alarm) => _do(
        'saveAlarm',
        <String, dynamic>{'alarm': jsonEncode(alarm.toJson())},
      );

  @override
  Future<void> deleteAlarm(String id) =>
      _do('deleteAlarm', <String, dynamic>{'id': id});

  @override
  Future<void> skipNext(String id) =>
      _do('skipNext', <String, dynamic>{'id': id});

  @override
  Future<void> saveSettings(SleepSettings settings) => _do(
        'saveSettings',
        <String, dynamic>{'settings': jsonEncode(settings.toJson())},
      );

  @override
  Future<bool> snooze() async =>
      await _methods.invokeMethod<bool>('snooze') ?? false;

  @override
  Future<void> stop() => _do('stop');

  @override
  Future<void> stopSnoozed(String id) =>
      _do('stopSnoozed', <String, dynamic>{'id': id});

  @override
  Future<void> confirmUp() => _do('confirmUp');

  @override
  Future<void> quiet(Duration time) =>
      _do('quiet', <String, dynamic>{'ms': time.inMilliseconds});

  @override
  Stream<void> shakes() => _shakes.receiveBroadcastStream();

  @override
  Future<void> startTracking({required bool sound}) =>
      _do('startTracking', <String, dynamic>{'sound': sound});

  @override
  Future<void> stopTracking() => _do('stopTracking');

  @override
  Future<List<Map<String, dynamic>>> finishedNights() async {
    final String raw =
        await _methods.invokeMethod<String>('finishedNights') ?? '[]';
    return (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
  }

  @override
  Future<void> forgetNight(String id) =>
      _do('forgetNight', <String, dynamic>{'id': id});

  @override
  Future<void> deleteClips(String id) =>
      _do('deleteClips', <String, dynamic>{'id': id});

  @override
  Future<void> deleteClip(String path) =>
      _do('deleteClip', <String, dynamic>{'path': path});

  @override
  Future<void> dropOrphanClips(List<String> keep) =>
      _do('dropOrphanClips', <String, dynamic>{'keep': keep});

  @override
  Future<void> playSound(Map<String, double> mix, {int? minutes}) => _do(
        'playSound',
        <String, dynamic>{
          'mix': mix,
          if (minutes != null) 'minutes': minutes,
        },
      );

  @override
  Future<void> stopSound() => _do('stopSound');

  @override
  Future<String?> takeLaunchAction() =>
      _methods.invokeMethod<String>('takeLaunchAction');

  @override
  Future<void> eraseAll() => _do('eraseAll');

  @override
  Future<void> setAppConsent({required bool agreed}) =>
      _do('setAppConsent', <String, dynamic>{'agreed': agreed});

  @override
  Future<bool> openAppAccess() async =>
      await _methods.invokeMethod<bool>('openAppAccess') ?? false;

  @override
  Future<List<InstalledApp>> installedApps() async {
    final List<Map<dynamic, dynamic>> raw = await _methods
            .invokeListMethod<Map<dynamic, dynamic>>('installedApps') ??
        const <Map<dynamic, dynamic>>[];
    return <InstalledApp>[
      for (final Map<dynamic, dynamic> a in raw)
        InstalledApp(a['package'] as String, a['name'] as String),
    ]..sort(
        (InstalledApp a, InstalledApp b) =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
  }

  @override
  Future<(int, int)?> tryAppAlarm(WakeAlarm alarm) async {
    final List<int>? found = await _methods.invokeMethod<List<int>>(
      'tryAppAlarm',
      <String, dynamic>{'alarm': jsonEncode(alarm.toJson())},
    );
    return found == null ? null : (found[0], found[1]);
  }

  @override
  Future<Uint8List?> appIcon(String package) =>
      _methods.invokeMethod<Uint8List>(
          'appIcon', <String, dynamic>{'package': package});
}
