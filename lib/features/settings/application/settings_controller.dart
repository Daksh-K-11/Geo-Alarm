import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/app_providers.dart';
import '../../../services/permission_service.dart';
import '../domain/app_settings.dart';
import '../domain/settings_repository.dart';

/// Reactive settings. Defaults are used while loading, so the app never blocks
/// on the database at startup.
final StreamProvider<AppSettings> settingsProvider =
    StreamProvider<AppSettings>(
  (Ref ref) => ref.watch(settingsRepositoryProvider).watch(),
);

final Provider<ThemeMode> themeModeProvider = Provider<ThemeMode>(
  (Ref ref) => ref.watch(settingsProvider).value?.themeMode ?? ThemeMode.system,
);

final Provider<SettingsController> settingsControllerProvider =
    Provider<SettingsController>(
  (Ref ref) => SettingsController(ref.watch(settingsRepositoryProvider)),
);

/// Write path for user preferences.
class SettingsController {
  const SettingsController(this._repository);

  final SettingsRepository _repository;

  Future<void> setThemeMode(ThemeMode mode) => _update(
        (AppSettings s) => s.copyWith(themeMode: mode),
      );

  Future<void> setOverrideSilentMode({required bool value}) => _update(
        (AppSettings s) => s.copyWith(overrideSilentMode: value),
      );

  Future<void> setWakeScreenOnAlarm({required bool value}) => _update(
        (AppSettings s) => s.copyWith(wakeScreenOnAlarm: value),
      );

  Future<void> setEnableOnlineSearch({required bool value}) => _update(
        (AppSettings s) => s.copyWith(enableOnlineSearch: value),
      );

  Future<void> setRingLimitMinutes(int minutes) => _update(
        (AppSettings s) => s.copyWith(ringLimitMinutes: minutes),
      );

  Future<void> acceptLocationDisclosure() => _update(
        (AppSettings s) => s.copyWith(locationDisclosureAccepted: true),
      );

  /// The introduction ends with the location explanation: "Get started"
  /// accepts it, "Maybe later" only closes the introduction.
  Future<void> completeOnboarding({required bool acceptedDisclosure}) =>
      _update(
        (AppSettings s) => s.copyWith(
          onboardingDone: true,
          locationDisclosureAccepted:
              s.locationDisclosureAccepted || acceptedDisclosure,
        ),
      );

  Future<void> _update(AppSettings Function(AppSettings) transform) async {
    final AppSettings current = await _repository.load();
    await _repository.save(transform(current));
  }
}

/// Live view of every permission the app depends on.
final FutureProvider<PermissionStatusSnapshot> permissionStatusProvider =
    FutureProvider<PermissionStatusSnapshot>(
  (Ref ref) => ref.watch(permissionServiceProvider).check(),
);
