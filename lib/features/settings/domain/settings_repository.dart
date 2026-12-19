import 'app_settings.dart';

/// Contract for user preference persistence.
abstract interface class SettingsRepository {
  Future<AppSettings> load();
  Stream<AppSettings> watch();
  Future<void> save(AppSettings settings);
}
