import 'package:drift/drift.dart';
import 'package:flutter/material.dart' show ThemeMode;

import '../../../core/utils/app_logger.dart';
import '../../../database/app_database.dart';
import '../domain/app_settings.dart';
import '../domain/settings_repository.dart';

/// Drift backed implementation of [SettingsRepository] (single row, id = 0).
class DriftSettingsRepository implements SettingsRepository {
  const DriftSettingsRepository(this._db);

  final AppDatabase _db;
  static const AppLogger _log = AppLogger('DriftSettingsRepository');

  AppSettings _toDomain(SettingsRow row) => AppSettings(
        themeMode: row.themeMode,
        overrideSilentMode: row.overrideSilentMode,
        wakeScreenOnAlarm: row.wakeScreenOnAlarm,
        enableOnlineSearch: row.enableOnlineSearch,
        ringLimitMinutes: row.ringLimitMinutes,
        locationDisclosureAccepted: row.locationDisclosureAccepted,
        onboardingDone: row.onboardingDone,
      );

  SimpleSelectStatement<SettingsTable, SettingsRow> get _singleton =>
      _db.select(_db.settingsTable)..where((SettingsTable t) => t.id.equals(0));

  @override
  Future<AppSettings> load() async {
    try {
      final SettingsRow? row = await _singleton.getSingleOrNull();
      return row == null ? const AppSettings() : _toDomain(row);
    } catch (error, stack) {
      _log.e('load failed, using defaults', error, stack);
      return const AppSettings();
    }
  }

  @override
  Stream<AppSettings> watch() => _singleton
          .watchSingleOrNull()
          .map(
            (SettingsRow? row) =>
                row == null ? const AppSettings() : _toDomain(row),
          )
          .handleError((Object error, StackTrace stack) {
        _log.e('watch failed', error, stack);
      });

  @override
  Future<void> save(AppSettings settings) async {
    try {
      await _db.into(_db.settingsTable).insertOnConflictUpdate(
            SettingsTableCompanion(
              id: const Value<int>(0),
              themeMode: Value<ThemeMode>(settings.themeMode),
              overrideSilentMode: Value<bool>(settings.overrideSilentMode),
              wakeScreenOnAlarm: Value<bool>(settings.wakeScreenOnAlarm),
              enableOnlineSearch: Value<bool>(settings.enableOnlineSearch),
              ringLimitMinutes: Value<int>(settings.ringLimitMinutes),
              locationDisclosureAccepted:
                  Value<bool>(settings.locationDisclosureAccepted),
              onboardingDone: Value<bool>(settings.onboardingDone),
            ),
          );
    } catch (error, stack) {
      _log.e('save failed', error, stack);
    }
  }
}
