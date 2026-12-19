import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../providers/app_providers.dart';
import '../domain/alarm.dart';
import '../domain/alarm_enums.dart';
import 'alarm_controller.dart';

/// Which alarm (if any) is ringing right now.
///
/// Three independent signals feed this, because an alarm can surface in three
/// different ways and the UI must react to all of them:
///
///  1. a live `alarm_triggered` event from the background isolate (app open);
///  2. the persisted `AlarmState.ringing` row in SQLite (app was killed and the
///     full-screen intent just relaunched it);
///  3. the notification payload that cold-started the app.
final StreamProvider<String?> ringingAlarmIdProvider =
    StreamProvider<String?>((Ref ref) {
  final background = ref.watch(backgroundServiceProvider);
  final controller = StreamController<String?>();
  String? currentRingingId;

  void emit(String? id) {
    if (currentRingingId != id) {
      currentRingingId = id;
      controller.add(id);
    }
  }

  // (3) Cold start via notification tap or full-screen intent.
  final String? initial = ref.watch(initialAlarmIdProvider);
  if (initial != null) {
    emit(initial);
  }

  // (2) Persisted state — survives process death.
  ref.listen<AsyncValue<List<Alarm>>>(
    alarmListProvider,
    (_, AsyncValue<List<Alarm>> next) {
      if (!next.hasValue) return;
      final Alarm? ringing = next.value!
          .where((Alarm a) => a.state == AlarmState.ringing)
          .firstOrNull;

      if (ringing != null) {
        emit(ringing.id);
      } else {
        emit(null);
      }
    },
    fireImmediately: true,
  );

  // (1) Live events from background service.
  final StreamSubscription<Map<String, dynamic>?> triggered = background
      .on(ServiceEvents.alarmTriggered)
      .listen((Map<String, dynamic>? data) {
    final String? id = data?['id'] as String?;
    if (id != null) emit(id);
  });

  final StreamSubscription<Map<String, dynamic>?> stopped =
      background.on(ServiceEvents.alarmStopped).listen((_) {
    emit(null);
  });

  ref.onDispose(() {
    triggered.cancel();
    stopped.cancel();
    controller.close();
  });

  return controller.stream;
});
