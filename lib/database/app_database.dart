import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/app_logger.dart';
import '../features/alarms/domain/alarm_enums.dart';

part 'app_database.g.dart';

/// Custom type converter for Enums that safely handles out-of-bounds index values
/// (e.g. when an isolate runs an older version or new enum values are saved).
class SafeEnumConverter<T extends Enum> extends TypeConverter<T, int> {
  const SafeEnumConverter(this.values, this.defaultValue);

  final List<T> values;
  final T defaultValue;

  @override
  T fromSql(int fromDb) {
    if (fromDb >= 0 && fromDb < values.length) {
      return values[fromDb];
    }
    return defaultValue;
  }

  @override
  int toSql(T value) => value.index;
}

/// Alarm rows.
///
/// The domain UUID is the primary key, so `insertOnConflictUpdate` is a true
/// upsert and there is no surrogate id to keep in sync.
@DataClassName('AlarmRow')
class Alarms extends Table {
  TextColumn get id => text()();

  TextColumn get title => text().withDefault(const Constant(''))();
  RealColumn get latitude => real()();
  RealColumn get longitude => real()();
  TextColumn get address => text().withDefault(const Constant(''))();

  RealColumn get triggerDistance =>
      real().withDefault(const Constant(AppConstants.defaultTriggerDistance))();

  BoolColumn get isEnabled => boolean().withDefault(const Constant(true))();

  IntColumn get ringtoneSource => integer()
      .map(
        const SafeEnumConverter<RingtoneSource>(
          RingtoneSource.values,
          RingtoneSource.bundled,
        ),
      )
      .withDefault(Constant(RingtoneSource.bundled.index))();
  TextColumn get ringtonePath => text().nullable()();
  TextColumn get ringtoneName =>
      text().withDefault(const Constant('Classic'))();

  IntColumn get vibrationPreset => integer()
      .map(
        const SafeEnumConverter<VibrationPreset>(
          VibrationPreset.values,
          VibrationPreset.long,
        ),
      )
      .withDefault(Constant(VibrationPreset.long.index))();

  // (A legacy snooze_minutes column may still exist in databases created
  // before v3; it has a default and is no longer read or written.)

  IntColumn get state => integer()
      .map(
        const SafeEnumConverter<AlarmState>(
          AlarmState.values,
          AlarmState.idle,
        ),
      )
      .withDefault(Constant(AlarmState.idle.index))();

  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get lastTriggeredAt => dateTime().nullable()();
  DateTimeColumn get snoozeUntil => dateTime().nullable()();

  // v3: distance snooze.
  RealColumn get snoozeFraction =>
      real().withDefault(const Constant(AppConstants.defaultSnoozeFraction))();
  RealColumn get snoozeTargetMetres => real().nullable()();
  RealColumn get ringDistanceMetres => real().nullable()();

  // v5.
  BoolColumn get ringInEarphones =>
      boolean().withDefault(const Constant(false))();

  IntColumn get scheduleType => integer()
      .map(
        const SafeEnumConverter<ScheduleType>(
          ScheduleType.values,
          ScheduleType.always,
        ),
      )
      .withDefault(Constant(ScheduleType.always.index))();
  DateTimeColumn get scheduledDate => dateTime().nullable()();
  IntColumn get repeatMode => integer()
      .map(
        const SafeEnumConverter<RepeatMode>(
          RepeatMode.values,
          RepeatMode.daily,
        ),
      )
      .withDefault(Constant(RepeatMode.daily.index))();
  TextColumn get repeatDays =>
      text().withDefault(const Constant('1,2,3,4,5,6,7'))();
  BoolColumn get hasTimeWindow =>
      boolean().withDefault(const Constant(false))();
  IntColumn get startTimeHour => integer().nullable()();
  IntColumn get startTimeMinute => integer().nullable()();
  IntColumn get endTimeHour => integer().nullable()();
  IntColumn get endTimeMinute => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// User preferences: exactly one row, id = 0.
@DataClassName('SettingsRow')
class SettingsTable extends Table {
  IntColumn get id => integer().withDefault(const Constant(0))();

  IntColumn get themeMode => integer()
      .map(
        const SafeEnumConverter<ThemeMode>(
          ThemeMode.values,
          ThemeMode.system,
        ),
      )
      .withDefault(Constant(ThemeMode.system.index))();
  BoolColumn get overrideSilentMode =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get wakeScreenOnAlarm =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get enableOnlineSearch =>
      boolean().withDefault(const Constant(true))();

  // v3.
  IntColumn get ringLimitMinutes => integer()
      .withDefault(const Constant(AppConstants.defaultRingLimitMinutes))();
  BoolColumn get locationDisclosureAccepted =>
      boolean().withDefault(const Constant(false))();

  // v4.
  BoolColumn get onboardingDone =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// Finished nights.
///
/// `summary` is all that lists and trends need; `detail` (stages, movement
/// and sounds per minute) is only read for a single night. Both are JSON,
/// written and read by `SleepNight`.
@DataClassName('SleepNightRow')
class SleepNights extends Table {
  TextColumn get id => text()();
  DateTimeColumn get startAt => dateTime()();
  DateTimeColumn get endAt => dateTime()();
  TextColumn get summary => text()();
  TextColumn get detail => text().withDefault(const Constant('{}'))();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// The app's SQLite database.
///
/// **Multi-isolate access.** The UI isolate and the foreground-service isolate
/// each open their own connection to the *same file*. That is safe because the
/// database runs in WAL mode (see [_open]), which allows one writer and many
/// concurrent readers across connections.
///
/// The one thing it does **not** give you is cross-isolate stream invalidation:
/// unlike Isar, a Drift `watch()` only fires for writes made through the same
/// instance. So when the background isolate marks an alarm as ringing, the UI's
/// stream will not notice on its own. `alarmListProvider` closes that gap by
/// re-reading whenever the service emits an event — see its comment.
@DriftDatabase(tables: <Type>[Alarms, SettingsTable, SleepNights])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_open());

  /// Test seam: an in-memory database with no file and no platform channels.
  AppDatabase.forTesting(super.connection);

  static const AppLogger _log = AppLogger('AppDatabase');

  @override
  int get schemaVersion => 7;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
          // Seed the settings singleton so `load()` never has to special-case
          // an empty table.
          await into(settingsTable).insert(
            const SettingsTableCompanion(id: Value<int>(0)),
            mode: InsertMode.insertOrIgnore,
          );
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await m.addColumn(alarms, alarms.scheduleType);
            await m.addColumn(alarms, alarms.scheduledDate);
            await m.addColumn(alarms, alarms.repeatMode);
            await m.addColumn(alarms, alarms.repeatDays);
            await m.addColumn(alarms, alarms.hasTimeWindow);
            await m.addColumn(alarms, alarms.startTimeHour);
            await m.addColumn(alarms, alarms.startTimeMinute);
            await m.addColumn(alarms, alarms.endTimeHour);
            await m.addColumn(alarms, alarms.endTimeMinute);
          }
          if (from < 3) {
            await m.addColumn(alarms, alarms.snoozeFraction);
            await m.addColumn(alarms, alarms.snoozeTargetMetres);
            await m.addColumn(alarms, alarms.ringDistanceMetres);
            await m.addColumn(settingsTable, settingsTable.ringLimitMinutes);
            await m.addColumn(
              settingsTable,
              settingsTable.locationDisclosureAccepted,
            );
            // Radar, Siren and Chime were placeholder copies of Classic; the
            // real recordings are .wav files.
            for (final String tone in const <String>[
              'radar',
              'siren',
              'chime',
            ]) {
              await customStatement(
                'UPDATE alarms SET ringtone_path = ? WHERE ringtone_path = ?',
                <Object>['assets/sounds/$tone.wav', 'assets/sounds/$tone.mp3'],
              );
            }
          }
          if (from < 4) {
            await m.addColumn(settingsTable, settingsTable.onboardingDone);
          }
          if (from < 5) {
            await m.addColumn(alarms, alarms.ringInEarphones);
          }
          if (from < 6) {
            await m.createTable(sleepNights);
          }
          if (from < 7) {
            // Classic is synthesised like the other tones now.
            await customStatement(
              'UPDATE alarms SET ringtone_path = ? WHERE ringtone_path = ?',
              <Object>[
                'assets/sounds/classic.wav',
                'assets/sounds/classic.mp3'
              ],
            );
          }
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  static QueryExecutor _open() {
    return LazyDatabase(() async {
      Directory dir;
      try {
        dir = await getApplicationDocumentsDirectory()
            .timeout(const Duration(seconds: 3));
      } catch (e) {
        _log.w(
          'getApplicationDocumentsDirectory failed or timed out ($e), using fallback path',
        );
        if (Platform.isAndroid) {
          dir = Directory('/data/user/0/com.vigilalarm.app/app_flutter');
          if (!dir.existsSync()) {
            dir.createSync(recursive: true);
          }
        } else {
          rethrow;
        }
      }
      final File file =
          File(p.join(dir.path, '${AppConstants.databaseName}.sqlite'));
      _log.i('Opening SQLite at ${file.path}');

      try {
        sqlite3.tempDirectory =
            (await getTemporaryDirectory().timeout(const Duration(seconds: 3)))
                .path;
      } catch (_) {
        if (Platform.isAndroid) {
          sqlite3.tempDirectory = '/data/user/0/com.vigilalarm.app/cache';
        }
      }

      return NativeDatabase(
        file,
        setup: (Database db) {
          // WAL is what makes the two isolates able to share this file.
          db.execute('PRAGMA journal_mode = WAL;');
          // Wait up to 30 seconds rather than fail if the other isolate holds the write lock.
          db.execute('PRAGMA busy_timeout = 30000;');
        },
      );
    });
  }
}
