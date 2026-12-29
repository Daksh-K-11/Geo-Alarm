import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/about/help_screen.dart';
import '../../features/about/legal.dart';
import '../../features/about/legal_screen.dart';
import '../../features/about/licences_screen.dart';
import '../../features/alarms/application/ringing_alarm_provider.dart';
import '../../features/alarms/presentation/alarm_editor_screen.dart';
import '../../features/alarms/presentation/alarm_ring_screen.dart';
import '../../features/alarms/presentation/home_screen.dart';
import '../../features/location/presentation/map_picker_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/settings/application/readiness.dart';
import '../../features/settings/presentation/permissions_screen.dart';
import '../../features/settings/presentation/place_settings_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/sleep/application/sleep_controller.dart';
import '../../features/sleep/domain/sleep_state.dart';
import '../../features/sleep/domain/wake_alarm.dart';
import '../../features/sleep/presentation/alarms_screen.dart';
import '../../features/sleep/presentation/app_access_screen.dart';
import '../../features/sleep/presentation/journal_screen.dart';
import '../../features/sleep/presentation/night_clock_screen.dart';
import '../../features/sleep/presentation/night_editor_screen.dart';
import '../../features/sleep/presentation/night_screen.dart';
import '../../features/sleep/presentation/sleep_settings_screen.dart';
import '../../features/sleep/presentation/sleep_shell.dart';
import '../../features/sleep/presentation/sounds_screen.dart';
import '../../features/sleep/presentation/tonight_screen.dart';
import '../../features/sleep/presentation/wake_editor_screen.dart';
import '../../features/sleep/presentation/wake_ring_screen.dart';
import '../../providers/app_providers.dart';

/// Route names, so no screen ever hard-codes a path string.
class AppRoutes {
  const AppRoutes._();

  /// Tonight, the first tab.
  static const String home = '/';
  static const String alarms = '/alarms';
  static const String places = '/places';
  static const String journal = '/journal';
  static const String sounds = '/sounds';
  static const String newNight = '/night/new';
  static const String wakeRing = '/wake';
  static const String nightClock = '/night-clock';
  static const String sleepSettings = '/settings/sleep';
  static const String permissions = '/settings/permissions';
  static const String placeSettings = '/settings/places';
  static const String appAccess = '/app-access';
  static const String licences = '/legal/licences';
  static const String help = '/help';
  static const String newAlarm = '/alarm/new';
  static const String editAlarm = '/alarm/:id';
  static const String mapPicker = '/map';
  static const String settings = '/settings';
  static const String ring = '/ring/:id';
  static const String privacy = '/legal/privacy';
  static const String terms = '/legal/terms';
  static const String welcome = '/welcome';

  /// The tabs, which a ring may return to.
  static const Set<String> tabs = <String>{
    home,
    alarms,
    places,
    journal,
    sounds,
  };

  /// A new wake alarm, alarm or reminder; [minutes] from now if given.
  static String newTimer(AlarmKind kind, {int? minutes}) =>
      '/wake-alarm/new?kind=${kind.name}${minutes == null ? '' : '&in=$minutes'}';
  static String editNight(String id) => '/night/$id/edit';
  static String editWake(String id) => '/wake-alarm/$id';
  static String night(String id, {bool morning = false}) =>
      '/night/$id${morning ? '?morning=1' : ''}';
  static String puzzle(String name, int level) => '/puzzle/$name/$level';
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
      // Wake alarms are declarative: on the ring screen while one rings, off
      // it as soon as it does not. A ringing place comes first.
      if (id == null) {
        final bool onRing = state.uri.path == AppRoutes.wakeRing;
        if (ringing.wakeRinging) {
          if (onRing) return null;
          ringing.returnTo = state.uri.path;
          return AppRoutes.wakeRing;
        }
        if (!onRing) return null;
        // Getting up leads to Tonight; a reminder gives the screen back.
        if (ringing.wokeUp) return AppRoutes.home;
        return AppRoutes.tabs.contains(ringing.returnTo)
            ? ringing.returnTo
            : AppRoutes.alarms;
      }

      // Already on the correct ring screen — stay put.
      if (state.uri.path == AppRoutes.ringing(id)) return null;

      // Cold-start / app-resume fallback: redirect to ring screen.
      // This fires when the app is relaunched by a full-screen intent and
      // ringingAlarmIdProvider reads a persisted AlarmState.ringing from the DB.
      return AppRoutes.ringing(id);
    },
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (_, __, StatefulNavigationShell shell) =>
            SleepShell(shell: shell),
        branches: <StatefulShellBranch>[
          for (final (String path, Widget screen) in const <(String, Widget)>[
            (AppRoutes.home, TonightScreen()),
            (AppRoutes.alarms, AlarmsScreen()),
            (AppRoutes.places, HomeScreen()),
            (AppRoutes.journal, JournalScreen()),
            (AppRoutes.sounds, SoundsScreen()),
          ])
            StatefulShellBranch(
              routes: <RouteBase>[
                GoRoute(path: path, builder: (_, __) => screen),
              ],
            ),
        ],
      ),
      GoRoute(
        path: '/wake-alarm/new',
        builder: (_, GoRouterState state) => WakeEditorScreen(
          kind: AlarmKind.parse(state.uri.queryParameters['kind']),
          minutes: int.tryParse(state.uri.queryParameters['in'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/wake-alarm/:id',
        builder: (_, GoRouterState state) =>
            WakeEditorScreen(alarmId: state.pathParameters['id']),
      ),
      GoRoute(
        path: AppRoutes.appAccess,
        builder: (_, GoRouterState state) => AppAccessScreen(
          manage: state.uri.queryParameters['manage'] == '1',
        ),
      ),
      GoRoute(
        path: AppRoutes.wakeRing,
        builder: (_, __) => const WakeRingScreen(),
      ),
      GoRoute(
        path: '/puzzle/:name/:level',
        builder: (_, GoRouterState state) => PuzzleScreen(
          puzzle: WakePuzzle.parse(state.pathParameters['name']),
          level: (int.tryParse(state.pathParameters['level'] ?? '') ?? 1)
              .clamp(0, 2),
        ),
      ),
      GoRoute(
        path: AppRoutes.nightClock,
        builder: (_, __) => const NightClockScreen(),
      ),
      GoRoute(
        path: AppRoutes.newNight,
        builder: (_, __) => const NightEditorScreen(),
      ),
      GoRoute(
        path: '/night/:id/edit',
        builder: (_, GoRouterState state) =>
            NightEditorScreen(id: state.pathParameters['id']),
      ),
      GoRoute(
        path: '/night/:id',
        builder: (_, GoRouterState state) => NightScreen(
          id: state.pathParameters['id']!,
          morning: state.uri.queryParameters['morning'] == '1',
        ),
      ),
      GoRoute(
        path: AppRoutes.sleepSettings,
        builder: (_, __) => const SleepSettingsScreen(),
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
        path: AppRoutes.licences,
        builder: (_, __) => const LicencesScreen(),
      ),
      GoRoute(
        path: AppRoutes.help,
        builder: (_, __) => const HelpScreen(),
      ),
      GoRoute(
        path: AppRoutes.permissions,
        builder: (_, GoRouterState state) => PermissionsScreen(
          feature: Feature.parse(state.uri.queryParameters['for']),
        ),
      ),
      GoRoute(
        path: AppRoutes.placeSettings,
        builder: (_, __) => const PlaceSettingsScreen(),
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
    errorBuilder: (_, __) => const TonightScreen(),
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
    _wake = _ref.listen<AsyncValue<SleepSnapshot>>(
      sleepSnapshotProvider,
      (_, AsyncValue<SleepSnapshot> next) {
        final RingState? ring = next.value?.ring;
        final bool now = ring != null;
        if (ring != null) wokeUp = ring.alarm.isWake;
        if (now == wakeRinging) return;
        wakeRinging = now;
        notifyListeners();
      },
      fireImmediately: true,
    );
  }

  final Ref _ref;
  late final ProviderSubscription<AsyncValue<String?>> _subscription;
  late final ProviderSubscription<AsyncValue<SleepSnapshot>> _wake;

  String? alarmId;
  bool wakeRinging = false;

  /// The last ring was a wake alarm, not a plain alarm or reminder.
  bool wokeUp = true;

  /// Where the app was when the ring took over.
  String? returnTo;

  @override
  void dispose() {
    _subscription.close();
    _wake.close();
    super.dispose();
  }
}
