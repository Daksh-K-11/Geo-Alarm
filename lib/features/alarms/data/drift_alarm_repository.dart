import 'package:drift/drift.dart';

import '../../../core/utils/app_logger.dart';
import '../../../database/app_database.dart';
import '../domain/alarm.dart';
import '../domain/alarm_enums.dart';
import '../domain/alarm_repository.dart';

/// Drift backed implementation of [AlarmRepository].
///
/// Reads are defensive: a corrupted or locked database returns an empty list
/// rather than throwing into the widget tree, because the product requirement
/// is "no crashes".
class DriftAlarmRepository implements AlarmRepository {
  const DriftAlarmRepository(this._db);

  final AppDatabase _db;
  static const AppLogger _log = AppLogger('DriftAlarmRepository');

  /// Row -> domain.
  Alarm _toDomain(AlarmRow row) {
    List<int> parsedRepeatDays = const <int>[1, 2, 3, 4, 5, 6, 7];
    if (row.repeatDays.isNotEmpty) {
      parsedRepeatDays = row.repeatDays
          .split(',')
          .map((String s) => int.tryParse(s.trim()))
          .whereType<int>()
          .where((int d) => d >= 1 && d <= 7)
          .toList();
      if (parsedRepeatDays.isEmpty) {
        parsedRepeatDays = const <int>[1, 2, 3, 4, 5, 6, 7];
      }
    }

    return Alarm(
      id: row.id,
      title: row.title,
      latitude: row.latitude,
      longitude: row.longitude,
      address: row.address,
      triggerDistance: row.triggerDistance,
      isEnabled: row.isEnabled,
      ringtoneSource: row.ringtoneSource,
      ringtonePath: row.ringtonePath,
      ringtoneName: row.ringtoneName,
      vibrationPreset: row.vibrationPreset,
      ringInEarphones: row.ringInEarphones,
      state: row.state,
      createdAt: row.createdAt,
      lastTriggeredAt: row.lastTriggeredAt,
      snoozeUntil: row.snoozeUntil,
      snoozeFraction: row.snoozeFraction,
      snoozeTargetMetres: row.snoozeTargetMetres,
      ringDistanceMetres: row.ringDistanceMetres,
      scheduleType: row.scheduleType,
      scheduledDate: row.scheduledDate,
      repeatMode: row.repeatMode,
      repeatDays: parsedRepeatDays,
      hasTimeWindow: row.hasTimeWindow,
      startTimeHour: row.startTimeHour,
      startTimeMinute: row.startTimeMinute,
      endTimeHour: row.endTimeHour,
      endTimeMinute: row.endTimeMinute,
    );
  }

  /// Domain -> row.
  AlarmsCompanion _toCompanion(Alarm alarm) => AlarmsCompanion(
        id: Value<String>(alarm.id),
        title: Value<String>(alarm.title),
        latitude: Value<double>(alarm.latitude),
        longitude: Value<double>(alarm.longitude),
        address: Value<String>(alarm.address),
        triggerDistance: Value<double>(alarm.triggerDistance),
        isEnabled: Value<bool>(alarm.isEnabled),
        ringtoneSource: Value<RingtoneSource>(alarm.ringtoneSource),
        ringtonePath: Value<String?>(alarm.ringtonePath),
        ringtoneName: Value<String>(alarm.ringtoneName),
        vibrationPreset: Value<VibrationPreset>(alarm.vibrationPreset),
        ringInEarphones: Value<bool>(alarm.ringInEarphones),
        state: Value<AlarmState>(alarm.state),
        createdAt: Value<DateTime>(alarm.createdAt),
        lastTriggeredAt: Value<DateTime?>(alarm.lastTriggeredAt),
        snoozeUntil: Value<DateTime?>(alarm.snoozeUntil),
        snoozeFraction: Value<double>(alarm.snoozeFraction),
        snoozeTargetMetres: Value<double?>(alarm.snoozeTargetMetres),
        ringDistanceMetres: Value<double?>(alarm.ringDistanceMetres),
        scheduleType: Value<ScheduleType>(alarm.scheduleType),
        scheduledDate: Value<DateTime?>(alarm.scheduledDate),
        repeatMode: Value<RepeatMode>(alarm.repeatMode),
        repeatDays: Value<String>(alarm.repeatDays.join(',')),
        hasTimeWindow: Value<bool>(alarm.hasTimeWindow),
        startTimeHour: Value<int?>(alarm.startTimeHour),
        startTimeMinute: Value<int?>(alarm.startTimeMinute),
        endTimeHour: Value<int?>(alarm.endTimeHour),
        endTimeMinute: Value<int?>(alarm.endTimeMinute),
      );

  SimpleSelectStatement<Alarms, AlarmRow> get _newestFirst =>
      _db.select(_db.alarms)
        ..orderBy(<OrderClauseGenerator<Alarms>>[
          (Alarms t) => OrderingTerm.desc(t.createdAt),
        ]);

  @override
  Future<List<Alarm>> getAll() async {
    try {
      final List<AlarmRow> rows = await _newestFirst.get();
      return rows.map(_toDomain).toList();
    } catch (error, stack) {
      _log.e('getAll failed', error, stack);
      return const <Alarm>[];
    }
  }

  @override
  Stream<List<Alarm>> watchAll() => _newestFirst
          .watch()
          .map((List<AlarmRow> rows) => rows.map(_toDomain).toList())
          .handleError((Object error, StackTrace stack) {
        _log.e('watchAll failed', error, stack);
      });

  @override
  Future<Alarm?> getById(String id) async {
    try {
      final AlarmRow? row = await (_db.select(_db.alarms)
            ..where((Alarms t) => t.id.equals(id)))
          .getSingleOrNull();
      return row == null ? null : _toDomain(row);
    } catch (error, stack) {
      _log.e('getById failed', error, stack);
      return null;
    }
  }

  /// "Armed" is a domain predicate (it depends on the current time and the
  /// weekday), so it is evaluated in Dart rather than smeared across SQL.
  @override
  Future<void> save(Alarm alarm) async {
    try {
      // The UUID is the primary key, so this is a genuine upsert: no read of
      // the existing row is needed first.
      await _db.into(_db.alarms).insertOnConflictUpdate(_toCompanion(alarm));
    } catch (error, stack) {
      _log.e('save failed', error, stack);
      rethrow;
    }
  }

  @override
  Future<void> delete(String id) async {
    try {
      await (_db.delete(_db.alarms)..where((Alarms t) => t.id.equals(id))).go();
    } catch (error, stack) {
      _log.e('delete failed', error, stack);
    }
  }
}
