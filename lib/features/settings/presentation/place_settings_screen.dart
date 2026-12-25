import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../providers/app_providers.dart';
import '../../../services/permission_service.dart';
import '../../location/presentation/location_disclosure.dart';
import '../application/settings_controller.dart';
import '../domain/app_settings.dart';
import 'settings_widgets.dart';

/// What only alarms for places need: location, and how they ring.
class PlaceSettingsScreen extends ConsumerWidget {
  const PlaceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final AppSettings settings =
        ref.watch(settingsProvider).value ?? const AppSettings();
    final SettingsController controller = ref.watch(settingsControllerProvider);
    final double side = readableSide(context);
    return Scaffold(
      body: Stack(
        children: <Widget>[
          CustomScrollView(
            slivers: <Widget>[
              const TopBarSliver(fallbackRoute: AppRoutes.settings),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 22, side, 48),
                sliver: SliverList.list(
                  children: <Widget>[
                    Text('Place alarms', style: s.display(44)),
                    const SizedBox(height: 10),
                    Text(
                      'They ring when you arrive somewhere. Nothing here '
                      'changes your other alarms.',
                      style: s.sans(
                        15,
                        weight: FontWeight.w400,
                        color: s.inkMuted,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 26),
                    const SectionLabel('Ready to watch'),
                    const SizedBox(height: 14),
                    const _PlaceChecks(),
                    const SizedBox(height: 34),
                    const SectionLabel('When you arrive'),
                    const SizedBox(height: 6),
                    SwitchRow(
                      title: 'Ring through silent mode',
                      subtitle: 'Uses the full alarm volume even when the '
                          'phone is silenced.',
                      value: settings.overrideSilentMode,
                      onChanged: (bool v) =>
                          controller.setOverrideSilentMode(value: v),
                    ),
                    SwitchRow(
                      title: 'Wake the screen',
                      subtitle: 'Turns the display on and shows the alarm '
                          'over the lock screen.',
                      value: settings.wakeScreenOnAlarm,
                      last: true,
                      onChanged: (bool v) =>
                          controller.setWakeScreenOnAlarm(value: v),
                    ),
                    const SizedBox(height: 28),
                    const SectionLabel('Finding places'),
                    const SizedBox(height: 6),
                    SwitchRow(
                      title: 'Online place search',
                      subtitle: 'Search with Google. When off, tap the map or '
                          'paste coordinates; nothing you type leaves the '
                          'phone.',
                      value: settings.enableOnlineSearch,
                      last: true,
                      onChanged: (bool v) =>
                          controller.setEnableOnlineSearch(value: v),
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

class _PlaceChecks extends ConsumerWidget {
  const _PlaceChecks();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PermissionService service = ref.read(permissionServiceProvider);
    Future<void> fix(Future<void> Function() action) async {
      await action();
      ref.invalidate(permissionStatusProvider);
    }

    // Google Play: the explanation always comes before the system prompt.
    Future<void> askLocation(
      Permission permission, {
      bool background = false,
    }) async {
      if (!await ensureLocationDisclosure(
        context,
        ref,
        background: background,
      )) {
        return;
      }
      await service.fixPermission(permission);
    }

    return ref.watch(permissionStatusProvider).when(
          loading: () => const Panel(child: SizedBox(height: 120)),
          error: (Object e, _) =>
              Panel(child: Text('Could not read permissions: $e')),
          data: (PermissionStatusSnapshot p) => CheckList(
            checks: <Check>[
              Check(
                'Location services',
                'GPS must be on',
                p.locationServiceEnabled,
                // Google's in-place switch; system settings only as fallback.
                () => fix(() async {
                  await service.enableLocationService();
                }),
              ),
              Check(
                'Location access',
                'While using the app',
                p.locationWhenInUse,
                () => fix(() => askLocation(Permission.locationWhenInUse)),
              ),
              Check(
                'Background location',
                '"Allow all the time"',
                p.locationAlways,
                () => fix(
                  () => askLocation(
                    Permission.locationAlways,
                    background: true,
                  ),
                ),
              ),
              Check(
                'Battery exemption',
                'So the watcher is not closed',
                p.ignoringBatteryOptimizations,
                () => fix(service.requestIgnoreBatteryOptimizations),
              ),
            ],
          ),
        );
  }
}
