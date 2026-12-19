import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/about/legal.dart';
import '../../features/about/legal_screen.dart';
import '../../features/alarms/application/ringing_alarm_provider.dart';
import '../../features/alarms/presentation/alarm_editor_screen.dart';
import '../../features/alarms/presentation/alarm_ring_screen.dart';
import '../../features/alarms/presentation/home_screen.dart';
import '../../features/location/presentation/map_picker_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../providers/app_providers.dart';

/// Route names, so no screen ever hard-codes a path string.
class AppRoutes {
  const AppRoutes._();

  static const String home = '/';
  static const String newAlarm = '/alarm/new';
  static const String editAlarm = '/alarm/:id';
  static const String mapPicker = '/map';
  static const String settings = '/settings';
  static const String ring = '/ring/:id';
  static const String privacy = '/legal/privacy';
  static const String terms = '/legal/terms';
  static const String welcome = '/welcome';

  static String edit(String id) => '/alarm/$id';
  static String ringing(String id) => '/ring/$id';
}

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// GoRouter with automatic navigation to AlarmRingScreen whenever an alarm triggers.
final Provider<GoRouter> routerProvider = Provider<GoRouter>((Ref ref) {
  final _RingingListenable ringing = _RingingListenable(ref);
  ref.onDispose(ringing.dispose);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation:
        ref.read(showOnboardingProvider) ? AppRoutes.welcome : AppRoutes.home,
    refreshListenable: ringing,
    redirect: (BuildContext context, GoRouterState state) {
      final String? id = ringing.alarmId;

      // No ringing alarm: do NOT redirect here.
      // Dismiss navigation is handled imperatively via alarmStoppedSub in app.dart,
      // so redirecting here would race against / cancel our own go() calls.
      if (id == null) return null;

      // Already on the correct ring screen — stay put.
      if (state.uri.path == AppRoutes.ringing(id)) return null;

      // Cold-start / app-resume fallback: redirect to ring screen.
      // This fires when the app is relaunched by a full-screen intent and
      // ringingAlarmIdProvider reads a persisted AlarmState.ringing from the DB.
      return AppRoutes.ringing(id);
    },
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.home,
        builder: (_, __) => const HomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.newAlarm,
        builder: (_, __) => const AlarmEditorScreen(),
      ),
      GoRoute(
        path: AppRoutes.mapPicker,
        builder: (_, GoRouterState state) => MapPickerScreen(
          initial: state.extra as MapPickerArgs?,
        ),
      ),
      GoRoute(
        path: AppRoutes.settings,
        builder: (_, __) => const SettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.welcome,
        builder: (_, GoRouterState state) => OnboardingScreen(
          replay: state.uri.queryParameters['replay'] == '1',
        ),
      ),
      GoRoute(
        path: AppRoutes.privacy,
        builder: (_, __) => LegalScreen(document: privacyPolicy()),
      ),
      GoRoute(
        path: AppRoutes.terms,
        builder: (_, __) => LegalScreen(document: termsOfUse()),
      ),
      GoRoute(
        path: AppRoutes.ring,
        builder: (_, GoRouterState state) =>
            AlarmRingScreen(alarmId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.editAlarm,
        builder: (_, GoRouterState state) =>
            AlarmEditorScreen(alarmId: state.pathParameters['id']),
      ),
    ],
    errorBuilder: (_, __) => const HomeScreen(),
  );
});

/// Bridges `ringingAlarmIdProvider` into GoRouter's `refreshListenable` API.
class _RingingListenable extends ChangeNotifier {
  _RingingListenable(this._ref) {
    _subscription = _ref.listen<AsyncValue<String?>>(
      ringingAlarmIdProvider,
      (_, AsyncValue<String?> next) {
        alarmId = next.value;
        notifyListeners();
      },
      fireImmediately: true,
    );
  }

  final Ref _ref;
  late final ProviderSubscription<AsyncValue<String?>> _subscription;

  String? alarmId;

  @override
  void dispose() {
    _subscription.close();
    super.dispose();
  }
}
