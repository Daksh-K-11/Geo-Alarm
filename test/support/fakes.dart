import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_repository.dart';
import 'package:geo_alarm/features/settings/domain/app_settings.dart';
import 'package:geo_alarm/features/settings/domain/settings_repository.dart';

/// In-memory stand-ins for the repositories, shared by the tests.
class MemoryAlarms implements AlarmRepository {
  final Map<String, Alarm> _rows = <String, Alarm>{};

  @override
  Future<List<Alarm>> getAll() async => _rows.values.toList();
  @override
  Stream<List<Alarm>> watchAll() =>
      Stream<List<Alarm>>.value(_rows.values.toList());
  @override
  Future<Alarm?> getById(String id) async => _rows[id];
  @override
  Future<void> save(Alarm alarm) async => _rows[alarm.id] = alarm;
  @override
  Future<void> delete(String id) async => _rows.remove(id);
}

class MemorySettings implements SettingsRepository {
  MemorySettings([this.value = const AppSettings()]);
  AppSettings value;
  @override
  Future<AppSettings> load() async => value;
  @override
  Stream<AppSettings> watch() => Stream<AppSettings>.value(value);
  @override
  Future<void> save(AppSettings settings) async => value = settings;
}
