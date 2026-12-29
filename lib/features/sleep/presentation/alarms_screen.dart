import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/ui/info.dart';
import '../../settings/presentation/settings_button.dart';
import '../application/sleep_controller.dart';
import '../domain/sleep_state.dart';
import '../domain/wake_alarm.dart';
import 'sleep_shell.dart';
import 'widgets/alarm_widgets.dart';
import 'widgets/app_widgets.dart';
import 'widgets/charts.dart';
import 'widgets/explanations.dart';

/// Plain alarms, alarms set off by other apps, and reminders: nothing to do
/// with sleep.
class AlarmsScreen extends ConsumerStatefulWidget {
  const AlarmsScreen({super.key});

  @override
  ConsumerState<AlarmsScreen> createState() => _AlarmsScreenState();
}

class _AlarmsScreenState extends ConsumerState<AlarmsScreen>
    with AlarmActions<AlarmsScreen> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  /// Soonest first; what will not ring again goes to the end.
  static int _bySoonest(WakeAlarm a, WakeAlarm b) {
    final DateTime? x = a.nextAt;
    final DateTime? y = b.nextAt;
    if (x == null && y == null) {
      return (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute);
    }
    if (x == null) return 1;
    if (y == null) return -1;
    return x.compareTo(y);
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final AsyncValue<SleepSnapshot> live = ref.watch(sleepSnapshotProvider);
    final SleepSnapshot snap = live.value ?? const SleepSnapshot();
    final List<WakeAlarm> alarms = snap.ofKind(AlarmKind.alarm)
      ..sort(_bySoonest);
    final List<WakeAlarm> reminders = snap.ofKind(AlarmKind.reminder)
      ..sort(_bySoonest);
    final List<WakeAlarm> apps = snap.ofKind(AlarmKind.app)
      ..sort(
        (WakeAlarm a, WakeAlarm b) =>
            a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    final int appsOn = apps.where((WakeAlarm a) => a.enabled).length;
    final List<WakeAlarm> done = <WakeAlarm>[
      for (final WakeAlarm r in reminders)
        if (!r.enabled) r,
    ];
    final WakeAlarm? next = (<WakeAlarm>[...alarms, ...reminders]
          ..removeWhere((WakeAlarm a) => a.nextAt == null)
          ..sort(_bySoonest))
        .firstOrNull;
    final DateTime now = DateTime.now();

    return TabPage(
      children: <Widget>[
        const TabTitle('Alarms'),
        Text(
          next == null
              ? appsOn > 0
                  ? 'Waiting for ${appsOn == 1 ? 'an app' : '$appsOn apps'}.'
                  : 'Nothing set.'
              : '${clockOf(next.nextAt!)}, ${untilLabel(next.nextAt!, now)}.',
          style: s.display(30, color: next == null ? s.inkMuted : s.signal),
        ),
        const SizedBox(height: 22),
        if (live.hasError)
          const NoticeCard(
            title: 'The alarm engine did not answer',
            body: 'Restart the app; until then do not rely on alarms.',
          ),
        const AlarmHealth(),
        for (final SnoozeState z in snap.snoozes)
          if (!z.alarm.isWake) snoozeNotice(z),
        SectionLabel(
          'Alarms',
          trailing: Text(
            '${alarms.where((WakeAlarm a) => a.enabled).length} ON',
            style: s.mono(11),
          ),
        ),
        const SizedBox(height: 8),
        if (alarms.isEmpty)
          const _Empty('For any time of day. They never touch your sleep '
              'tracking or bedtime.'),
        for (final WakeAlarm a in alarms) alarmRow(a),
        const SizedBox(height: 12),
        SignalButton(
          label: 'Add an alarm',
          icon: Icons.add_rounded,
          onPressed: () => context.push(AppRoutes.newTimer(AlarmKind.alarm)),
        ),
        const SizedBox(height: 32),
        SectionLabel(
          'App alarms',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('$appsOn ON', style: s.mono(11)),
              const SizedBox(width: 4),
              const InfoButton(appAlarmInfo),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (appsOn > 0 && !snap.appAccess.ready)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: NoticeCard(
              title: 'App alarms cannot ring',
              body: 'Notification access is off.',
              action: 'Fix',
              onTap: () => ensureAppAccess(context, ref),
            ),
          ),
        if (apps.isEmpty)
          const _Empty('A message from someone, a delivery, a server that is '
              'down: pick the app, and what it has to say.'),
        for (final WakeAlarm a in apps) alarmRow(a),
        const SizedBox(height: 12),
        SignalButton(
          label: 'Add an app alarm',
          icon: Icons.add_rounded,
          tone: SignalButtonTone.ink,
          onPressed: () async {
            if (!await ensureAppAccess(context, ref)) return;
            if (!context.mounted) return;
            await context.push(AppRoutes.newTimer(AlarmKind.app));
          },
        ),
        const SizedBox(height: 32),
        SectionLabel(
          'Reminders',
          trailing: Text(
            '${reminders.length - done.length} ON',
            style: s.mono(11),
          ),
        ),
        const SizedBox(height: 8),
        if (reminders.isEmpty)
          const _Empty('Rings for a minute with your words on the screen, '
              'then stays as a notification until you clear it.'),
        for (final WakeAlarm r in reminders)
          if (r.enabled) alarmRow(r),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final (int m, String label) in const <(int, String)>[
              (10, 'In 10 min'),
              (30, 'In 30 min'),
              (60, 'In 1 h'),
              (180, 'In 3 h'),
            ])
              ChoicePill(
                label: label,
                onTap: () => context.push(
                  AppRoutes.newTimer(AlarmKind.reminder, minutes: m),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        SignalButton(
          label: 'Add a reminder',
          icon: Icons.add_rounded,
          tone: SignalButtonTone.ink,
          onPressed: () => context.push(AppRoutes.newTimer(AlarmKind.reminder)),
        ),
        if (done.isNotEmpty) ...<Widget>[
          const SizedBox(height: 32),
          SectionLabel(
            'Done or off',
            trailing: PressScale(
              onTap: () => _clear(done),
              semanticLabel: 'Delete all of these',
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Text('CLEAR', style: s.mono(11, color: s.signal)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final WakeAlarm r in done) alarmRow(r),
        ],
      ],
    );
  }

  Future<void> _clear(List<WakeAlarm> done) async {
    for (final WakeAlarm r in done) {
      if (!await attempt(() => engine.deleteAlarm(r.id))) return;
    }
    if (!mounted) return;
    showSurveyToast(
      context,
      done.length == 1
          ? 'Reminder deleted'
          : '${done.length} reminders deleted',
      actionLabel: 'UNDO',
      onAction: () async {
        for (final WakeAlarm r in done) {
          if (!await attempt(() => engine.saveAlarm(r))) return;
        }
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Text(
        text,
        style: s.sans(
          14.5,
          weight: FontWeight.w400,
          color: s.inkMuted,
          height: 1.45,
        ),
      ),
    );
  }
}
