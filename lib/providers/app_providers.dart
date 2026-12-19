import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../features/alarms/data/drift_alarm_repository.dart';
import '../features/alarms/domain/alarm_repository.dart';
import '../features/settings/data/drift_settings_repository.dart';
import '../features/settings/domain/settings_repository.dart';
import '../services/audio_service.dart';
import '../services/background_location_service.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../services/permission_service.dart';
import '../services/vibration_service.dart';
import '../services/wake_lock_service.dart';

/// Dependency injection root for the **UI isolate**.
///
/// The background isolate builds its own graph by hand (it cannot see this
/// container), which is why every service here is constructor-injectable and
/// free of Riverpod imports.

/// Overridden in `main()` once the database is open. Reading it before that is
/// a programming error, hence the explicit throw.
final Provider<AppDatabase> databaseProvider = Provider<AppDatabase>(
  (Ref ref) => throw UnimplementedError('databaseProvider must be overridden'),
);

/// Set in `main()` if the app was cold-started by a notification tap.
/// Whether this launch starts with the introduction (first run). Overridden
/// in main() from the stored settings, so routing never waits on the DB.
final Provider<bool> showOnboardingProvider =
    Provider<bool>((Ref ref) => false);

final Provider<String?> initialAlarmIdProvider =
    Provider<String?>((Ref ref) => null);

final Provider<AlarmRepository> alarmRepositoryProvider =
    Provider<AlarmRepository>(
  (Ref ref) => DriftAlarmRepository(ref.watch(databaseProvider)),
);

final Provider<SettingsRepository> settingsRepositoryProvider =
    Provider<SettingsRepository>(
  (Ref ref) => DriftSettingsRepository(ref.watch(databaseProvider)),
);

final Provider<LocationService> locationServiceProvider =
    Provider<LocationService>((Ref ref) => const LocationService());

final Provider<PermissionService> permissionServiceProvider =
    Provider<PermissionService>((Ref ref) => const PermissionService());

final Provider<NotificationService> notificationServiceProvider =
    Provider<NotificationService>((Ref ref) => NotificationService());

final Provider<BackgroundLocationService> backgroundServiceProvider =
    Provider<BackgroundLocationService>(
  (Ref ref) => const BackgroundLocationService(),
);

final Provider<AudioService> audioServiceProvider =
    Provider<AudioService>((Ref ref) {
  final AudioService service = AudioService();
  ref.onDispose(service.stop);
  return service;
});

final Provider<VibrationService> vibrationServiceProvider =
    Provider<VibrationService>((Ref ref) => const VibrationService());

final Provider<WakeLockService> wakeLockServiceProvider =
    Provider<WakeLockService>((Ref ref) => const WakeLockService());
