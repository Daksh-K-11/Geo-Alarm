import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../providers/app_providers.dart';
import '../../../services/permission_service.dart';
import '../../location/presentation/location_disclosure.dart';
import '../../sleep/application/sleep_controller.dart';
import '../application/readiness.dart';
import '../application/settings_controller.dart';
import 'settings_widgets.dart';

/// Opens what is missing for [feature], if anything is. Asks once per start
/// of the app for the same things: "Not now" is an answer. With [replace] it
/// takes the place of the screen that called it. True if it opened.
Future<bool> guideToPermissions(
  BuildContext context,
  WidgetRef ref,
  Feature feature, {
  bool replace = false,
}) async {
  ref.invalidate(permissionStatusProvider);
  try {
    await ref.read(permissionStatusProvider.future);
  } catch (_) {
    return false;
  }
  if (!context.mounted) return false;
  final List<Need> missing = ref.read(readinessProvider).missingFor(feature);
  if (missing.isEmpty) return false;
  final String key = missing.map((Need n) => n.name).join(',');
  if (!ref.read(guidedProvider).add(key)) return false;
  final String route = '${AppRoutes.permissions}?for=${feature.name}';
  if (replace) {
    context.pushReplacement(route);
  } else {
    await context.push(route);
  }
  return true;
}

/// Puts one [need] right: Android's question, or the screen with the switch.
Future<void> fixNeed(BuildContext context, WidgetRef ref, Need need) async {
  final PermissionService service = ref.read(permissionServiceProvider);
  // Google Play: the explanation always comes before the system prompt.
  Future<void> askLocation(Permission p, {bool background = false}) async {
    if (await ensureLocationDisclosure(context, ref, background: background)) {
      await service.fixPermission(p);
    }
  }

  switch (need) {
    case Need.notifications:
      await service.fixPermission(Permission.notification);
    case Need.fullScreen:
      await service.requestFullScreenIntentPermission();
    case Need.exact:
      await service.fixPermission(Permission.scheduleExactAlarm);
    case Need.gps:
      // Google's in-place switch; system settings only as fallback.
      await service.enableLocationService();
    case Need.location:
      await askLocation(Permission.locationWhenInUse);
    case Need.background:
      await askLocation(Permission.locationAlways, background: true);
    case Need.battery:
      await service.requestIgnoreBatteryOptimizations();
    case Need.appAccess:
      await context.push(AppRoutes.appAccess);
  }
  if (!context.mounted) return;
  ref
    ..invalidate(permissionStatusProvider)
    ..invalidate(sleepSnapshotProvider);
}

/// The [needs] as a checklist, each with its own Fix.
class NeedList extends ConsumerWidget {
  const NeedList(this.needs, {this.guiding = false, super.key});
  final List<Need> needs;

  /// Shown as the step after setting something up, so it does matter now.
  final bool guiding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Readiness ready = ref.watch(readinessProvider);
    return CheckList(
      optional: !guiding && !needs.any(ready.urgent.contains),
      checks: <Check>[
        for (final Need n in needs)
          Check(n.label, n.why, ready.has(n), () => fixNeed(context, ref, n)),
      ],
    );
  }
}

/// Every permission in one place. With [feature], only what that needs, as
/// the step after setting it up.
class PermissionsScreen extends ConsumerStatefulWidget {
  const PermissionsScreen({this.feature, super.key});
  final Feature? feature;

  @override
  ConsumerState<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends ConsumerState<PermissionsScreen> {
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // Back from Android's settings: exact timing is known by the engine.
    _life = AppLifecycleListener(
      onResume: () => ref.invalidate(sleepSnapshotProvider),
    );
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  void _close() => context.canPop()
      ? context.pop()
      : context.go(
          switch (widget.feature) {
            Feature.place => AppRoutes.places,
            Feature.alarm || Feature.app => AppRoutes.alarms,
            _ => AppRoutes.home,
          },
        );

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final double side = readableSide(context);
    final Feature? f = widget.feature;
    final Readiness ready = ref.watch(readinessProvider);
    final bool done = f != null && ready.missingFor(f).isEmpty;
    final TextStyle body = s.sans(
      15.5,
      weight: FontWeight.w400,
      color: s.inkMuted,
      height: 1.45,
    );

    List<Widget> group(String title, String about, List<Need> needs) =>
        <Widget>[
          SectionLabel(title),
          const SizedBox(height: 10),
          Text(about, style: body.copyWith(fontSize: 14)),
          const SizedBox(height: 12),
          NeedList(needs),
          const SizedBox(height: 32),
        ];

    return Scaffold(
      body: Stack(
        children: <Widget>[
          CustomScrollView(
            slivers: <Widget>[
              TopBarSliver(
                fallbackRoute: AppRoutes.settings,
                onBack: f == null ? null : _close,
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 22, side, 48),
                sliver: SliverList.list(
                  children: f == null
                      ? <Widget>[
                          Text('Permissions', style: s.display(48)),
                          const SizedBox(height: 10),
                          Text(
                            'What Android has to allow so that your alarms '
                            'ring. Tap Fix, and you land in the right place.',
                            style: body,
                          ),
                          const SizedBox(height: 26),
                          ...group(
                            'For every alarm',
                            'Without these an alarm can be late, or ring '
                                'without a Stop button in sight.',
                            Feature.alarm.needs,
                          ),
                          ...group(
                            'Only for places',
                            'Leave these off if you do not use Places.',
                            const <Need>[
                              Need.gps,
                              Need.location,
                              Need.background,
                              Need.battery,
                            ],
                          ),
                          ...group(
                            'Only for app alarms',
                            'Leave this off if no app should ring an alarm.',
                            const <Need>[Need.appAccess],
                          ),
                          const SectionLabel('If your phone closes apps'),
                          const SizedBox(height: 14),
                          const _Reliability(),
                        ]
                      : <Widget>[
                          Text(
                            done ? 'All set.' : 'Almost ready.',
                            style: s.display(48),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            done
                                ? 'Nothing is missing any more.'
                                : switch (f) {
                                    Feature.place =>
                                      'To ring when you arrive, even with the '
                                          'phone in your pocket, it still '
                                          'needs this:',
                                    Feature.sleep =>
                                      'Before you sleep: so that you hear and '
                                          'see your alarm, allow this:',
                                    Feature.app ||
                                    Feature.alarm =>
                                      'So that you hear and see the alarm, '
                                          'even on the lock screen, allow '
                                          'this:',
                                  },
                            style: body,
                          ),
                          const SizedBox(height: 22),
                          NeedList(f.needs, guiding: true),
                          const SizedBox(height: 22),
                          SignalButton(
                            label: done ? 'Done' : 'Not now',
                            tone: done
                                ? SignalButtonTone.signal
                                : SignalButtonTone.ghost,
                            onPressed: _close,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'You find all of this again in Settings, '
                            'Permissions.',
                            textAlign: TextAlign.center,
                            style: s.sans(13, color: s.inkMuted),
                          ),
                        ],
                ),
              ),
            ],
          ),
          const StatusBarScrim(),
        ],
      ),
    );
  }
}

class _Reliability extends ConsumerWidget {
  const _Reliability();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final PermissionService permissions = ref.read(permissionServiceProvider);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Some phones stop background apps.', style: s.display(26)),
          const SizedBox(height: 10),
          Text(
            'Xiaomi, Oppo, Vivo, Samsung, Huawei and others can close apps to '
            'save battery. That can stop place alarms and sleep tracking, and '
            'on some phones any alarm. Allow autostart, set battery use to '
            '"No restrictions", and lock ${AppConstants.appName} in recent '
            'apps. "Force stop" switches every alarm off until you open the '
            'app again.',
            style: s.sans(
              14,
              weight: FontWeight.w400,
              color: s.inkMuted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              Expanded(
                child: SignalButton(
                  label: 'Autostart',
                  tone: SignalButtonTone.ghost,
                  height: 50,
                  onPressed: permissions.openOemAutoStartSettings,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SignalButton(
                  label: 'App info',
                  tone: SignalButtonTone.ghost,
                  height: 50,
                  onPressed: permissions.openSystemSettings,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
