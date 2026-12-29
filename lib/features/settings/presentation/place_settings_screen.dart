import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../application/readiness.dart';
import '../application/settings_controller.dart';
import '../domain/app_settings.dart';
import 'permissions_screen.dart';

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
                    const NeedList(<Need>[
                      Need.gps,
                      Need.location,
                      Need.background,
                      Need.battery,
                    ]),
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
