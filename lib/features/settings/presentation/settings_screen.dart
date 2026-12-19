import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/ui/instruments.dart';
import '../../../providers/app_providers.dart';
import '../../../services/audio_service.dart';
import '../../../services/permission_service.dart';
import '../../../services/vibration_service.dart';
import '../../about/legal.dart';
import '../../about/legal_screen.dart';
import '../../alarms/application/alarm_controller.dart';
import '../../alarms/domain/alarm.dart';
import '../../alarms/domain/alarm_enums.dart';
import '../../location/presentation/location_disclosure.dart';
import '../application/settings_controller.dart';
import '../domain/app_settings.dart';

/// Preflight checks, appearance, alarm behaviour and reliability guidance.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final AppSettings settings =
        ref.watch(settingsProvider).value ?? const AppSettings();
    final SettingsController controller = ref.watch(settingsControllerProvider);
    final PermissionService permissions = ref.read(permissionServiceProvider);
    final double side = readableSide(context);

    return Scaffold(
      body: Stack(
        children: <Widget>[
          CustomScrollView(
            slivers: <Widget>[
              const TopBarSliver(fallbackRoute: AppRoutes.home),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 22, side, 48),
                sliver: SliverList.list(
                  children: <Widget>[
                    Text('Settings', style: s.display(52)),
                    Text(
                      'calibration & checks',
                      style: s.display(30, color: s.inkMuted),
                    ),
                    const SizedBox(height: 34),
                    const SectionLabel('Preflight', index: 1),
                    const SizedBox(height: 14),
                    const _Preflight(),
                    const SizedBox(height: 36),
                    const SectionLabel('Appearance', index: 2),
                    const SizedBox(height: 14),
                    RailSelector<ThemeMode>(
                      options: const <RailOption<ThemeMode>>[
                        RailOption<ThemeMode>(
                          ThemeMode.light,
                          'Paper',
                          icon: Icons.wb_sunny_outlined,
                        ),
                        RailOption<ThemeMode>(
                          ThemeMode.system,
                          'Auto',
                          icon: Icons.brightness_auto_outlined,
                        ),
                        RailOption<ThemeMode>(
                          ThemeMode.dark,
                          'Night',
                          icon: Icons.dark_mode_outlined,
                        ),
                      ],
                      value: settings.themeMode,
                      onChanged: controller.setThemeMode,
                    ),
                    const SizedBox(height: 36),
                    const SectionLabel('Alarm behaviour', index: 3),
                    const SizedBox(height: 6),
                    _SwitchRow(
                      title: 'Ring through silent mode',
                      subtitle:
                          'Uses the alarm volume even when the phone is silenced.',
                      value: settings.overrideSilentMode,
                      onChanged: (bool v) =>
                          controller.setOverrideSilentMode(value: v),
                    ),
                    _SwitchRow(
                      title: 'Wake the screen',
                      subtitle:
                          'Turns the display on and shows the alarm over the lock screen.',
                      value: settings.wakeScreenOnAlarm,
                      onChanged: (bool v) =>
                          controller.setWakeScreenOnAlarm(value: v),
                    ),
                    _SwitchRow(
                      title: 'Online place search',
                      subtitle:
                          'Search with Google. When off, tap the map or paste coordinates; '
                          'nothing you type leaves the phone.',
                      value: settings.enableOnlineSearch,
                      onChanged: (bool v) =>
                          controller.setEnableOnlineSearch(value: v),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Ring for',
                      style: s.sans(16, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'An alarm nobody stops goes quiet after this long, '
                      'leaves a "Missed" notification, and lets the next '
                      'waypoint ring.',
                      style: s.sans(
                        13,
                        weight: FontWeight.w400,
                        color: s.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    RailSelector<int>(
                      options: <RailOption<int>>[
                        for (final int m in AppConstants.ringLimitOptions)
                          RailOption<int>(m, '$m min'),
                      ],
                      value: settings.ringLimitMinutes,
                      onChanged: controller.setRingLimitMinutes,
                    ),
                    const SizedBox(height: 36),
                    const SectionLabel('Reliability', index: 4),
                    const SizedBox(height: 14),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Some phones stop background apps.',
                            style: s.display(26),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Xiaomi, Oppo, Vivo, Samsung, Huawei and others can kill the '
                            'watcher to save battery. Allow autostart, set battery use to '
                            '"No restrictions", and lock Geo Alarm in recent apps.',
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
                                  onPressed:
                                      permissions.openOemAutoStartSettings,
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
                    ),
                    const SizedBox(height: 36),
                    const SectionLabel('Test', index: 5),
                    const SizedBox(height: 14),
                    const _TestAlarmButton(),
                    const SizedBox(height: 36),
                    const SectionLabel('Privacy & data', index: 6),
                    const SizedBox(height: 14),
                    const _PrivacyPanel(),
                    const SizedBox(height: 36),
                    const SectionLabel('About', index: 7),
                    const SizedBox(height: 14),
                    const _AboutPanel(),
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

/// Every permission the alarm depends on, as a checklist with a meter.
class _Preflight extends ConsumerWidget {
  const _Preflight();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final AsyncValue<PermissionStatusSnapshot> status =
        ref.watch(permissionStatusProvider);
    final PermissionService service = ref.read(permissionServiceProvider);

    Future<void> fix(Future<Object?> Function() action) async {
      await action();
      ref.invalidate(permissionStatusProvider);
    }

    return status.when(
      loading: () => const Panel(child: SizedBox(height: 120)),
      error: (Object e, _) =>
          Panel(child: Text('Could not read permissions: $e')),
      data: (PermissionStatusSnapshot p) {
        final List<_Check> checks = <_Check>[
          _Check(
            'Location services',
            'GPS must be on',
            p.locationServiceEnabled,
            // Google's in-place switch; system settings only as fallback.
            () => fix(service.enableLocationService),
          ),
          _Check(
            'Location access',
            'While using the app',
            p.locationWhenInUse,
            () => fix(() async {
              if (await ensureLocationDisclosure(context, ref)) {
                await service.fixPermission(Permission.locationWhenInUse);
              }
            }),
          ),
          _Check(
            'Background location',
            '"Allow all the time"',
            p.locationAlways,
            () => fix(() async {
              if (await ensureLocationDisclosure(
                context,
                ref,
                background: true,
              )) {
                await service.fixPermission(Permission.locationAlways);
              }
            }),
          ),
          _Check(
            'Notifications',
            'To show the alarm',
            p.notifications,
            () => fix(() => service.fixPermission(Permission.notification)),
          ),
          _Check(
            'Full-screen alarms',
            'Over the lock screen',
            p.fullScreenIntent,
            () => fix(service.requestFullScreenIntentPermission),
          ),
          _Check(
            'Battery exemption',
            'So the watcher is not killed',
            p.ignoringBatteryOptimizations,
            () => fix(service.requestIgnoreBatteryOptimizations),
          ),
        ];
        final int ready = checks.where((_Check c) => c.ok).length;
        final bool all = ready == checks.length;

        return Panel(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    '$ready',
                    style: s.display(48, color: all ? s.live : s.signal),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8, left: 4),
                    child: Text(
                      '/ ${checks.length} READY',
                      style: s.mono(11, color: s.inkMuted),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10, right: 4),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: StatusTag(
                            label: all ? 'All systems go' : 'Action needed',
                            color: all ? s.live : s.signal,
                            pulsing: !all,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  for (int i = 0; i < checks.length; i++)
                    Expanded(
                      child: AnimatedContainer(
                        duration: Duration(milliseconds: 300 + 60 * i),
                        curve: Survey.settle,
                        height: 5,
                        margin: EdgeInsets.only(
                          right: i == checks.length - 1 ? 4 : 4,
                        ),
                        decoration: BoxDecoration(
                          color: checks[i].ok ? s.live : s.raised,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              for (int i = 0; i < checks.length; i++)
                _CheckRow(check: checks[i], last: i == checks.length - 1),
            ],
          ),
        );
      },
    );
  }
}

class _Check {
  const _Check(this.label, this.hint, this.ok, this.fix);

  final String label;
  final String hint;
  final bool ok;
  final VoidCallback fix;
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.check, required this.last});

  final _Check check;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: s.hairline)),
      ),
      child: Row(
        children: <Widget>[
          AnimatedSwitcher(
            duration: Survey.medium,
            transitionBuilder: (Widget c, Animation<double> a) =>
                ScaleTransition(
              scale: CurvedAnimation(parent: a, curve: Survey.snap),
              child: c,
            ),
            child: Container(
              key: ValueKey<bool>(check.ok),
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: check.ok ? s.live : Colors.transparent,
                border:
                    check.ok ? null : Border.all(color: s.signal, width: 1.5),
              ),
              child: Icon(
                check.ok ? Icons.check_rounded : Icons.priority_high_rounded,
                size: 15,
                color: check.ok ? s.onLive : s.signal,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(check.label, style: s.sans(15, weight: FontWeight.w600)),
                const SizedBox(height: 1),
                Text(
                  check.hint.toUpperCase(),
                  style: s.mono(9.5, color: s.inkFaint),
                ),
              ],
            ),
          ),
          if (!check.ok)
            PressScale(
              onTap: check.fix,
              semanticLabel: 'Fix ${check.label}',
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                decoration: BoxDecoration(
                  color: s.signal,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  'FIX',
                  style: s.mono(
                    10.5,
                    color: s.onSignal,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.last = false,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: s.hairline)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: s.sans(16, weight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: s.sans(
                      13,
                      weight: FontWeight.w400,
                      color: s.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            PillSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// Plays the classic tone and vibration together for 10 seconds.
class _TestAlarmButton extends ConsumerStatefulWidget {
  const _TestAlarmButton();

  @override
  ConsumerState<_TestAlarmButton> createState() => _TestAlarmButtonState();
}

class _TestAlarmButtonState extends ConsumerState<_TestAlarmButton> {
  bool _playing = false;

  Future<void> _toggle() async {
    final AudioService audio = ref.read(audioServiceProvider);
    final VibrationService vibration = ref.read(vibrationServiceProvider);

    if (_playing) {
      await audio.stop();
      await vibration.stop();
      if (mounted) setState(() => _playing = false);
      return;
    }

    setState(() => _playing = true);
    try {
      await Future.wait<void>(<Future<void>>[
        audio.preview(
          Alarm(
            id: 'test',
            title: 'Test',
            latitude: 0,
            longitude: 0,
            createdAt: DateTime.now(),
            ringtoneSource: RingtoneSource.bundled,
            ringtonePath: 'assets/sounds/classic.mp3',
            ringtoneName: 'Classic',
            vibrationPreset: VibrationPreset.long,
          ),
        ),
        vibration.start(VibrationPreset.long),
      ]);
      await Future<void>.delayed(AudioService.previewDuration);
    } catch (_) {
      if (mounted) {
        showSurveyToast(
          context,
          'No alarm tone could be played on this device.',
        );
      }
    }
    await vibration.stop();
    if (mounted) setState(() => _playing = false);
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Panel(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: <Widget>[
          Equalizer(
            playing: _playing,
            color: _playing ? s.signal : s.inkFaint,
            size: 28,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _playing ? 'Playing…' : 'Sound & vibration',
                  style: s.sans(16, weight: FontWeight.w600),
                ),
                Text(
                  _playing ? 'ON THE ALARM VOLUME' : 'PLAYS FOR 10 SECONDS',
                  style: s.mono(9.5, color: s.inkFaint),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 100,
            child: SignalButton(
              label: _playing ? 'Stop' : 'Test',
              height: 46,
              tone: _playing ? SignalButtonTone.signal : SignalButtonTone.ink,
              onPressed: _toggle,
            ),
          ),
        ],
      ),
    );
  }
}

/// Version string from the installed package ("1.0.0 (1)").
final FutureProvider<String> appVersionProvider =
    FutureProvider<String>((Ref ref) async {
  final AppIdentity id = await GeoAlarmNative.appIdentity();
  final String name = id.versionName ?? '';
  final String code = id.versionCode ?? '';
  if (name.isEmpty) return '';
  return code.isEmpty ? name : '$name ($code)';
});

/// What happens to the user's data, and the way to delete all of it.
class _PrivacyPanel extends ConsumerWidget {
  const _PrivacyPanel();

  Future<void> _erase(BuildContext context, WidgetRef ref) async {
    final int count = (await ref.read(alarmRepositoryProvider).getAll()).length;
    if (!context.mounted) return;
    final bool sure = await showSurveyConfirm(
      context,
      title: 'Erase everything?',
      message:
          '${count == 0 ? 'Your settings' : '$count ${count == 1 ? 'waypoint' : 'waypoints'}, your settings'} '
          'and any ringtone you added are deleted from this phone, and '
          'monitoring stops. This cannot be undone.',
      confirmLabel: 'Erase',
    );
    if (!sure) return;
    await ref.read(alarmControllerProvider).eraseAll();
    await ref.read(settingsRepositoryProvider).save(const AppSettings());
    ref.invalidate(permissionStatusProvider);
    if (context.mounted) showSurveyToast(context, 'All data erased.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    return Panel(
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'No account, no ads, no tracking. Your waypoints and your '
            'location stay on this phone; only map views and place searches '
            'go to Google.',
            style: s.sans(
              14,
              weight: FontWeight.w400,
              color: s.inkMuted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 6),
          _LinkRow(
            icon: Icons.privacy_tip_outlined,
            label: 'Privacy policy',
            onTap: () => context.push(AppRoutes.privacy),
          ),
          _LinkRow(
            icon: Icons.delete_forever_outlined,
            label: 'Erase all data',
            danger: true,
            last: true,
            onTap: () => _erase(context, ref),
          ),
        ],
      ),
    );
  }
}

/// Name, version, legal and credits.
class _AboutPanel extends ConsumerWidget {
  const _AboutPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final String version = ref.watch(appVersionProvider).value ?? '';
    return Panel(
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              RadiusGlyph(radiusMetres: 800, color: s.signal, size: 50),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(AppConstants.appName, style: s.display(30)),
                    if (version.isNotEmpty)
                      Text(
                        'VERSION ${version.toUpperCase()}',
                        style: s.mono(10, color: s.inkFaint),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Location alarms that ring when you arrive. Maps and place '
            'search by Google.',
            style: s.sans(
              13.5,
              weight: FontWeight.w400,
              color: s.inkMuted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 6),
          _LinkRow(
            icon: Icons.auto_awesome_outlined,
            label: 'How it works',
            onTap: () => context.push('${AppRoutes.welcome}?replay=1'),
          ),
          _LinkRow(
            icon: Icons.gavel_rounded,
            label: 'Terms of use',
            onTap: () => context.push(AppRoutes.terms),
          ),
          _LinkRow(
            icon: Icons.code_rounded,
            label: 'Open-source licences',
            last: LegalInfo.contactEmail.isEmpty,
            onTap: () => showLicensePage(
              context: context,
              applicationName: AppConstants.appName,
              applicationVersion: version,
              applicationLegalese: 'Fonts: Big Shoulders Display, Instrument '
                  'Sans and JetBrains Mono, SIL Open Font License 1.1. '
                  'Alarm tones: original.',
            ),
          ),
          if (LegalInfo.contactEmail.isNotEmpty)
            _LinkRow(
              icon: Icons.mail_outline_rounded,
              label: 'Contact & feedback',
              last: true,
              onTap: () => openExternal(
                context,
                'mailto:${LegalInfo.contactEmail}?subject='
                '${Uri.encodeComponent('${AppConstants.appName} $version')}',
              ),
            ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
    this.last = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final Color color = danger ? s.signal : s.ink;
    return PressScale(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: s.hairline)),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 20, color: danger ? s.signal : s.inkMuted),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: s.sans(15.5, weight: FontWeight.w600, color: color),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: s.inkFaint),
          ],
        ),
      ),
    );
  }
}
