import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/constants/app_constants.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/settings/application/settings_controller.dart';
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
      },
    );
    _subscribeToAlarmEvents();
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
        router.go(AppRoutes.home);
      }
    });
  }

  @override
  void dispose() {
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
