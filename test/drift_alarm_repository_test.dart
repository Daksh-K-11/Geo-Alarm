import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/database/app_database.dart';
import 'package:geo_alarm/features/alarms/data/drift_alarm_repository.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_enums.dart';

/// These run against a real SQLite database held in memory: no mocks, no
/// platform channels, no file system. Swapping Isar for Drift is what made this
/// possible — the schema is plain SQL, so the repository can be tested exactly
/// as it runs in production.
void main() {
  late AppDatabase db;
  late DriftAlarmRepository repository;

  Alarm alarm(String id, {bool enabled = true, AlarmState? state}) => Alarm(
        id: id,
        title: 'Alarm $id',
        latitude: 12.9716,
        longitude: 77.5946,
        isEnabled: enabled,
        state: state ?? AlarmState.monitoring,
        createdAt: DateTime(2026, 7, 14),
      );

  setUp(() {
    db = AppDatabase.forTesting(DatabaseConnection(NativeDatabase.memory()));
    repository = DriftAlarmRepository(db);
  });

  tearDown(() => db.close());

  test('save is an upsert keyed by the domain UUID', () async {
    await repository.save(alarm('a'));
    await repository.save(alarm('a').copyWith(title: 'Renamed'));

    final List<Alarm> all = await repository.getAll();
    expect(all, hasLength(1));
    expect(all.single.title, 'Renamed');
  });

  test('enabled and state round-trip (what monitoring is decided on)',
      () async {
    await repository.save(alarm('a'));
    await repository.save(alarm('b', enabled: false));
    await repository.save(alarm('c', state: AlarmState.completed));

    final List<Alarm> all = await repository.getAll();
    expect(
      all.where((Alarm a) => a.needsMonitoring).map((Alarm a) => a.id),
      <String>['a'],
    );
  });

  test('delete removes only the target row', () async {
    await repository.save(alarm('a'));
    await repository.save(alarm('b'));
    await repository.delete('a');

    final List<Alarm> all = await repository.getAll();
    expect(all.map((Alarm a) => a.id), <String>['b']);
  });

  test('watchAll emits on every write', () async {
    final List<Alarm> initial = await repository.getAll();
    expect(initial, isEmpty);

    final Future<List<Alarm>> nextEmission =
        repository.watchAll().skip(1).first;
    await repository.save(alarm('a'));

    final List<Alarm> updated = await nextEmission;
    expect(updated, hasLength(1));
  });

  test('SafeEnumConverter handles out-of-bounds index values safely', () {
    const SafeEnumConverter<RingtoneSource> converter =
        SafeEnumConverter<RingtoneSource>(
      RingtoneSource.values,
      RingtoneSource.bundled,
    );
    expect(converter.fromSql(999), RingtoneSource.bundled);
    expect(converter.fromSql(-1), RingtoneSource.bundled);
    expect(converter.fromSql(RingtoneSource.none.index), RingtoneSource.none);
  });
}
