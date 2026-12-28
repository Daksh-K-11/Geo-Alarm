import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/ui/instruments.dart';
import '../../../providers/app_providers.dart';
import '../../../services/permission_service.dart';
import '../../about/legal.dart';
import '../../about/legal_screen.dart';
import '../../alarms/application/alarm_controller.dart';
import '../../sleep/application/sleep_controller.dart';
import '../../sleep/domain/app_trigger.dart';
import '../../sleep/domain/sleep_night.dart';
import '../../sleep/domain/sleep_state.dart';
import '../application/settings_controller.dart';
import '../domain/app_settings.dart';
import 'data_panel.dart';
import 'settings_widgets.dart';

/// What every kind of alarm shares, and the way to the two parts that have
/// settings of their own: sleep and places.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final AppSettings settings =
        ref.watch(settingsProvider).value ?? const AppSettings();
    final SettingsController controller = ref.watch(settingsControllerProvider);
    final SleepSettings sleep =
        ref.watch(sleepSnapshotProvider).value?.settings ??
            const SleepSettings();
    final AppAccess apps =
        ref.watch(sleepSnapshotProvider).value?.appAccess ?? const AppAccess();
    final PermissionStatusSnapshot? allowed =
        ref.watch(permissionStatusProvider).value;
    final double side = readableSide(context);

    // One choice for every alarm: places keep theirs in the database, the
    // others in the native engine, which must know it without Flutter.
    Future<void> setRingLimit(int minutes) async {
      await controller.setRingLimitMinutes(minutes);
      await ref
          .read(sleepEngineProvider)
          .saveSettings(sleep.copyWith(ringMinutes: minutes));
    }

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
                    const SizedBox(height: 26),
                    const SectionLabel('For one kind'),
                    const SizedBox(height: 14),
                    _PartCard(
                      icon: Icons.bedtime_outlined,
                      title: 'Sleep & wake-up',
                      about: 'Goal ${durationLabel(sleep.goalMinutes)}, '
                          'bedtime reminder, snoring, sound clips',
                      onTap: () => context.push(AppRoutes.sleepSettings),
                    ),
                    const SizedBox(height: 10),
                    _PartCard(
                      icon: Icons.place_outlined,
                      title: 'Place alarms',
                      about: allowed == null || allowed.locationAlways
                          ? 'Location, silent mode, place search'
                          : 'Location needs your attention',
                      alert: allowed != null && !allowed.locationAlways,
                      onTap: () => context.push(AppRoutes.placeSettings),
                    ),
                    const SizedBox(height: 10),
                    _PartCard(
                      icon: Icons.notifications_active_outlined,
                      title: 'App alarms',
                      about: apps.ready
                          ? 'Notifications of apps you chose are read. '
                              'Tap to stop'
                          : 'Off. No notification is read',
                      onTap: () =>
                          context.push('${AppRoutes.appAccess}?manage=1'),
                    ),
                    const SizedBox(height: 38),
                    const SectionLabel('For every alarm'),
                    const SizedBox(height: 14),
                    const _AlarmChecks(),
                    const SettingHeading(
                      'Ring for',
                      'Wake alarms, alarms and places. Unanswered, a timed '
                          'alarm then snoozes by itself; after the last '
                          'snooze it leaves a "Missed" notice. Reminders '
                          'always ring for a minute.',
                    ),
                    RailSelector<int>(
                      options: <RailOption<int>>[
                        for (final int m in AppConstants.ringLimitOptions)
                          RailOption<int>(m, '$m min'),
                      ],
                      value: settings.ringLimitMinutes,
                      onChanged: setRingLimit,
                    ),
                    const SizedBox(height: 20),
                    const TestAlarmButton(),
                    const SizedBox(height: 14),
                    const _Reliability(),
                    const SizedBox(height: 38),
                    const SectionLabel('Appearance'),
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
                    const SizedBox(height: 38),
                    const SectionLabel('Your data'),
                    const SizedBox(height: 14),
                    const DataPanel(),
                    const SizedBox(height: 14),
                    const _PrivacyPanel(),
                    const SizedBox(height: 38),
                    const SectionLabel('About'),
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

/// The door to the settings of one part of the app.
class _PartCard extends StatelessWidget {
  const _PartCard({
    required this.icon,
    required this.title,
    required this.about,
    required this.onTap,
    this.alert = false,
  });
  final IconData icon;
  final String title;
  final String about;
  final VoidCallback onTap;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return PressScale(
      onTap: onTap,
      semanticLabel: '$title. $about',
      child: Panel(
        padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
        child: ExcludeSemantics(
          child: Row(
            children: <Widget>[
              Icon(icon, size: 26, color: s.signal),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: s.sans(17, weight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      about,
                      style: s.sans(
                        13.5,
                        weight: FontWeight.w400,
                        color: alert ? s.signal : s.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: s.inkFaint),
            ],
          ),
        ),
      ),
    );
  }
}

/// What every alarm needs; location is on the Place alarms screen.
class _AlarmChecks extends ConsumerWidget {
  const _AlarmChecks();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PermissionStatusSnapshot? p =
        ref.watch(permissionStatusProvider).value;
    final SleepSnapshot? snap = ref.watch(sleepSnapshotProvider).value;
    final PermissionService service = ref.read(permissionServiceProvider);
    Future<void> fix(Future<void> Function() action) async {
      await action();
      ref
        ..invalidate(permissionStatusProvider)
        ..invalidate(sleepSnapshotProvider);
    }

    if (p == null) return const Panel(child: SizedBox(height: 120));
    return CheckList(
      checks: <Check>[
        Check(
          'Notifications',
          'To show and stop the alarm',
          p.notifications,
          () => fix(() => service.fixPermission(Permission.notification)),
        ),
        Check(
          'Full-screen alarms',
          'Over the lock screen',
          p.fullScreenIntent,
          () => fix(service.requestFullScreenIntentPermission),
        ),
        Check(
          'Exact timing',
          'To ring at the very minute',
          snap?.exact ?? true,
          () => fix(() => service.fixPermission(Permission.scheduleExactAlarm)),
        ),
      ],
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
          '${count == 0 ? 'Your' : '$count ${count == 1 ? 'waypoint' : 'waypoints'}, your'} '
          'alarms and reminders, every night and sound clip, your settings '
          'and any ringtone you added are deleted from this phone, and '
          'monitoring stops. This cannot be undone.',
      confirmLabel: 'Erase',
    );
    if (!sure) return;
    await ref.read(alarmControllerProvider).eraseAll();
    await ref.read(sleepControllerProvider).eraseAll();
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
            'No account, no ads, no analytics. Alarms, reminders, sleep, '
            'sounds, notifications and location stay on this phone; only map views and '
            'place searches go to Google.',
            style: s.sans(
              14,
              weight: FontWeight.w400,
              color: s.inkMuted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 6),
          LinkRow(
            icon: Icons.privacy_tip_outlined,
            label: 'Privacy policy',
            onTap: () => context.push(AppRoutes.privacy),
          ),
          LinkRow(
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
            'Alarms, reminders, sleep tracking and alarms for places. Maps '
            'and place search by Google.',
            style: s.sans(
              13.5,
              weight: FontWeight.w400,
              color: s.inkMuted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 6),
          LinkRow(
            icon: Icons.auto_awesome_outlined,
            label: 'How it works',
            onTap: () => context.push(AppRoutes.help),
          ),
          LinkRow(
            icon: Icons.gavel_rounded,
            label: 'Terms of use',
            onTap: () => context.push(AppRoutes.terms),
          ),
          LinkRow(
            icon: Icons.code_rounded,
            label: 'Open-source licences',
            last: LegalInfo.contactEmail.isEmpty,
            onTap: () => context.push(AppRoutes.licences),
          ),
          if (LegalInfo.contactEmail.isNotEmpty)
            LinkRow(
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
