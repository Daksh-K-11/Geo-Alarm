import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'app.dart';
import 'core/utils/app_foreground.dart';
import 'core/utils/app_logger.dart';
import 'database/app_database.dart';
import 'features/settings/data/drift_settings_repository.dart';
import 'features/settings/domain/app_settings.dart';
import 'features/alarms/application/alarm_controller.dart';
import 'providers/app_providers.dart';
import 'services/background_location_service.dart';
import 'services/notification_service.dart';

import 'core/router/app_router.dart';

/// Application entry point.
///
/// Bootstrapping order matters:
///  1. the database must be open before any provider reads it;
///  2. the notification channels must exist before the service can post to them;
///  3. the background service must be *configured* (entry point registered) on
///     every launch, including the one triggered by BOOT_COMPLETED;
///  4. only then do we restore monitoring, which re-starts the foreground
///     service if the database still contains at least one enabled alarm.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppForeground.instance.init();
  _registerFontLicenses();

  const AppLogger log = AppLogger('bootstrap');

  // A failure here is unrecoverable, but it must still not be a raw crash.
  AppDatabase? db;
  for (int attempt = 1; attempt <= 3; attempt++) {
    try {
      db = AppDatabase();
      await db.customSelect('SELECT 1').get();
      break;
    } catch (error, stack) {
      log.w('Database open attempt $attempt failed: $error');
      if (attempt == 3) {
        log.e('Database failed to open after 3 attempts', error, stack);
        runApp(const _FatalErrorApp());
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }
  final AppDatabase database = db!;
  final AppSettings settings = await DriftSettingsRepository(database).load();
  final NotificationService notifications = NotificationService();

  late final ProviderContainer container;

  // Permission is asked during the introduction (and from Settings), not
  // the instant the app first opens.
  await notifications.init(
    requestPermission: false,
    onSelect: (String alarmId) {
      if (alarmId.isNotEmpty && alarmId != homePayload) {
        try {
          final GoRouter router = container.read(routerProvider);
          router.go(AppRoutes.ringing(alarmId));
        } catch (error) {
          log.e('onSelect navigation failed', error);
        }
      } else {
        try {
          final GoRouter router = container.read(routerProvider);
          router.go(AppRoutes.home);
        } catch (_) {}
      }
    },
    onSelectHome: () {
      try {
        final GoRouter router = container.read(routerProvider);
        router.go(AppRoutes.home);
      } catch (error) {
        log.e('onSelectHome navigation failed', error);
      }
    },
  );

  // Did a notification cold-start us? Normally only the body / full-screen
  // intent can (open the ringing screen): Stop and Snooze run without the UI.
  // An action launch is still honoured, without showing the ringing screen.
  final NotificationResponse? launch = await notifications.launchResponse();
  final String? launchPayload = launch?.payload;
  final bool launchedForAlarm = launchPayload != null &&
      launchPayload.isNotEmpty &&
      launchPayload != homePayload;
  final String? launchAction = launch?.actionId;
  final bool launchedByAction = launchedForAlarm &&
      (launchAction == NotificationActions.dismiss ||
          launchAction == NotificationActions.snooze);
  final String? launchAlarmId =
      launchedForAlarm && !launchedByAction ? launchPayload : null;

  await BackgroundLocationService.configure();

  container = ProviderContainer(
    overrides: <Override>[
      databaseProvider.overrideWithValue(database),
      initialAlarmIdProvider.overrideWithValue(launchAlarmId),
      showOnboardingProvider.overrideWithValue(!settings.onboardingDone),
      notificationServiceProvider.overrideWithValue(notifications),
    ],
  );

  if (launchedByAction) {
    // Before runApp, so the ringing screen never flashes up.
    try {
      final AlarmController alarms = container.read(alarmControllerProvider);
      if (launchAction == NotificationActions.snooze) {
        await alarms.snoozeRinging(launchPayload);
      } else {
        await alarms.dismissRinging(launchPayload);
      }
    } catch (error, stack) {
      log.e('Cold-start $launchAction failed', error, stack);
    }
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const GeoAlarmApp(),
    ),
  );

  // Reboot / cold start: bring the foreground service back if needed asynchronously
  // after runApp has mounted the widget tree so app startup is never blocked.
  unawaited(
    container.read(alarmControllerProvider).restoreMonitoring().catchError(
      (dynamic error, StackTrace stack) {
        log.e('Async restoreMonitoring failed', error, stack);
      },
    ),
  );
}

/// Shown only when the local database cannot be opened at all.
class _FatalErrorApp extends StatelessWidget {
  const _FatalErrorApp();

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.storage_rounded, size: 48),
                SizedBox(height: 16),
                Text(
                  'Geo Alarm could not open its local database.\n'
                  'Free up some storage and reopen the app.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The bundled typefaces are SIL OFL 1.1; the licence must ship with the app
/// and is shown on the "Open source licences" page.
void _registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (String file, List<String> packages) in <(String, List<String>)>[
      ('OFL-instrumentsans.txt', <String>['Instrument Sans']),
      ('OFL-bigshouldersdisplay.txt', <String>['Big Shoulders Display']),
      ('OFL-jetbrainsmono.txt', <String>['JetBrains Mono']),
    ]) {
      final String text = await rootBundle.loadString('assets/fonts/$file');
      yield LicenseEntryWithLineBreaks(packages, text);
    }
  });
}
