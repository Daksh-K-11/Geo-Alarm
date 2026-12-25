import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/constants/app_constants.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/app_logger.dart';
import 'features/settings/application/settings_controller.dart';
import 'features/sleep/application/sleep_controller.dart';
import 'features/sleep/domain/sleep_state.dart';
import 'providers/app_providers.dart';

/// The root widget: theme + router only. Automatically refreshes permission status when app resumes from OS settings.
class GeoAlarmApp extends ConsumerStatefulWidget {
  const GeoAlarmApp({super.key});

  @override
  ConsumerState<GeoAlarmApp> createState() => _GeoAlarmAppState();
}

class _GeoAlarmAppState extends ConsumerState<GeoAlarmApp> {
  late final AppLifecycleListener _lifecycleListener;
  StreamSubscription<Map<String, dynamic>?>? _alarmTriggeredSub;
  StreamSubscription<Map<String, dynamic>?>? _alarmStoppedSub;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        ref.invalidate(permissionStatusProvider);
        // A night may have been ended from the notification.
        _collectNights(open: false);
      },
    );
    _subscribeToAlarmEvents();
    _sleepSub = ref.listenManual<AsyncValue<SleepSnapshot>>(
      sleepSnapshotProvider,
      _onSleep,
      fireImmediately: true,
    );
    _collectNights(open: false);
  }

  static const AppLogger _log = AppLogger('GeoAlarmApp');
  ProviderSubscription<AsyncValue<SleepSnapshot>>? _sleepSub;

  void _onSleep(
    AsyncValue<SleepSnapshot>? before,
    AsyncValue<SleepSnapshot> now,
  ) {
    if (!now.hasValue) return;
    if (before?.value?.tracking != null && now.value!.tracking == null) {
      _collectNights(open: true);
    }
    _openRequestedTab();
  }

  /// A widget or notification asked for Tonight.
  Future<void> _openRequestedTab() async {
    try {
      final String? action =
          await ref.read(sleepEngineProvider).takeLaunchAction();
      if (action == null || !mounted) return;
      ref
          .read(routerProvider)
          .go(action == 'alarms' ? AppRoutes.alarms : AppRoutes.home);
    } catch (error) {
      _log.w('launch action: $error');
    }
  }

  /// Turns finished recordings into nights. [open] shows the new one: the
  /// user has just ended it.
  Future<void> _collectNights({required bool open}) async {
    try {
      final SleepController sleep = ref.read(sleepControllerProvider);
      final List<String> ids = await sleep.collectNights();
      if (!mounted || !open) return;
      final GoRouter router = ref.read(routerProvider);
      if (ids.isEmpty) {
        // Too short to be a night: nothing to show, do not stay on the clock.
        if (router.routerDelegate.currentConfiguration.uri.path ==
            AppRoutes.nightClock) {
          router.go(AppRoutes.home);
        }
        return;
      }
      router.go(AppRoutes.home);
      unawaited(router.push(AppRoutes.night(ids.last, morning: true)));
    } catch (error, stack) {
      _log.e('collecting nights failed', error, stack);
    }
  }

  /// Directly navigates to the ring screen the moment the background service
  /// fires [ServiceEvents.alarmTriggered]. This is intentionally imperative —
  /// the GoRouter redirect mechanism is kept only as a cold-start fallback,
  /// because redirect evaluations can race with provider invalidations and lose.
  void _subscribeToAlarmEvents() {
    final background = ref.read(backgroundServiceProvider);

    _alarmTriggeredSub = background
        .on(ServiceEvents.alarmTriggered)
        .listen((Map<String, dynamic>? data) {
      final String? id = data?['id'] as String?;
      if (id == null) return;
      final GoRouter router = ref.read(routerProvider);
      // Use go() so the back-stack is replaced; the ring screen has canPop:
      // false so the user cannot swipe back accidentally.
      router.go(AppRoutes.ringing(id));
    });

    _alarmStoppedSub = background
        .on(ServiceEvents.alarmStopped)
        .listen((Map<String, dynamic>? _) {
      final GoRouter router = ref.read(routerProvider);
      final String current =
          router.routerDelegate.currentConfiguration.uri.path;
      if (current.startsWith('/ring/')) {
        router.go(AppRoutes.places);
      }
    });
  }

  @override
  void dispose() {
    _sleepSub?.close();
    _alarmTriggeredSub?.cancel();
    _alarmStoppedSub?.cancel();
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final GoRouter router = ref.watch(routerProvider);
    final ThemeMode themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
    );
  }
}
