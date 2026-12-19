import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../providers/app_providers.dart';

/// A live snapshot of what the background monitor is actually doing.
///
/// This exists because "is my geofence being evaluated?" was previously
/// unanswerable from the UI: the home banner claimed to be monitoring purely
/// because an alarm row existed, even if the foreground service had never
/// started. Now the banner reports facts from the service itself.
class MonitorStatus {
  const MonitorStatus({
    required this.running,
    this.nearestMetres,
    this.intervalSeconds,
    this.speedMetresPerSecond,
    this.accuracyMetres,
    this.usingGps,
    this.distances = const <String, double>{},
    this.waitingForExit = const <String>{},
    this.idle = false,
    this.lastTick,
  });

  const MonitorStatus.stopped()
      : running = false,
        nearestMetres = null,
        intervalSeconds = null,
        speedMetresPerSecond = null,
        accuracyMetres = null,
        usingGps = null,
        distances = const <String, double>{},
        waitingForExit = const <String>{},
        idle = false,
        lastTick = null;

  /// True when the foreground service is alive.
  final bool running;

  /// Distance to the closest armed alarm at the last fix.
  final double? nearestMetres;

  /// The location interval the adaptive planner settled on.
  final int? intervalSeconds;

  final double? speedMetresPerSecond;

  /// Uncertainty of the last fix, metres.
  final double? accuracyMetres;

  /// GPS (true) or Wi-Fi/cell (false); null before the first plan.
  final bool? usingGps;

  /// Metres to every armed alarm, by id.
  final Map<String, double> distances;

  /// Armed alarms that contain the device and ring again only after it has
  /// left and come back.
  final Set<String> waitingForExit;

  /// Running, but no alarm is armed right now (all scheduled / done today).
  final bool idle;

  final DateTime? lastTick;

  bool get hasFix => nearestMetres != null;
}

/// Polls the service's liveness and merges in its heartbeat events.
final StreamProvider<MonitorStatus> monitorStatusProvider =
    StreamProvider<MonitorStatus>((Ref ref) {
  final background = ref.watch(backgroundServiceProvider);
  final StreamController<MonitorStatus> controller =
      StreamController<MonitorStatus>();

  MonitorStatus current = const MonitorStatus.stopped();

  void emit(MonitorStatus next) {
    current = next;
    if (!controller.isClosed) controller.add(next);
  }

  Future<void> refreshLiveness() async {
    final bool running = await background.isRunning;
    if (!running) {
      emit(const MonitorStatus.stopped());
    } else if (!current.running) {
      emit(const MonitorStatus(running: true));
      // Ask for the latest numbers instead of waiting for the next fix,
      // which can be minutes away when every fence is far.
      background.requestStatus();
    }
  }

  // The service can die outside our control (OEM killers), so liveness is
  // polled rather than assumed.
  final Timer liveness =
      Timer.periodic(const Duration(seconds: 5), (_) => refreshLiveness());
  refreshLiveness();

  final StreamSubscription<Map<String, dynamic>?> heartbeat =
      background.on(ServiceEvents.heartbeat).listen(
    (Map<String, dynamic>? data) {
      if (data == null) return;
      if (data['idle'] == true) {
        emit(
          MonitorStatus(running: true, idle: true, lastTick: DateTime.now()),
        );
        return;
      }
      final Object? rawDistances = data['distances'];
      final Object? rawWaiting = data['waiting'];
      final Object? power = data['power'];
      emit(
        MonitorStatus(
          running: true,
          nearestMetres: (data['nearest'] as num?)?.toDouble(),
          intervalSeconds: (data['interval'] as num?)?.toInt(),
          speedMetresPerSecond: (data['speed'] as num?)?.toDouble(),
          accuracyMetres: (data['accuracy'] as num?)?.toDouble(),
          usingGps: power == null ? null : power == 'gps',
          distances: rawDistances is Map
              ? <String, double>{
                  for (final MapEntry<dynamic, dynamic> e
                      in rawDistances.entries)
                    if (e.value is num) '${e.key}': (e.value as num).toDouble(),
                }
              : const <String, double>{},
          waitingForExit: rawWaiting is List
              ? <String>{for (final Object? id in rawWaiting) '$id'}
              : const <String>{},
          lastTick: DateTime.now(),
        ),
      );
    },
  );

  ref.onDispose(() {
    liveness.cancel();
    heartbeat.cancel();
    controller.close();
  });

  return controller.stream;
});
