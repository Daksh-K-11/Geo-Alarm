import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../settings/application/readiness.dart';
import '../../settings/presentation/permissions_screen.dart';
import '../../settings/presentation/settings_button.dart';
import '../application/sleep_controller.dart';
import '../domain/sleep_night.dart';
import '../domain/sleep_state.dart';
import '../domain/sleep_stats.dart';
import '../domain/wake_alarm.dart';
import 'sleep_shell.dart';
import 'widgets/alarm_widgets.dart';
import 'widgets/charts.dart';
import 'widgets/night_tile.dart';

/// Asks for the microphone with the reason first. True when allowed.
Future<bool> allowNightSound(BuildContext context) async {
  if (await Permission.microphone.isGranted) return true;
  if (!context.mounted) return false;
  final bool agreed = await showSurveyConfirm(
    context,
    title: 'Listen at night?',
    message: 'To notice snoring and talking, the microphone is on only while '
        'you track your sleep. Sound is analysed on this phone. Short clips '
        'are kept here for you to replay, and are never uploaded.',
    confirmLabel: 'Allow',
    cancelLabel: 'Not now',
    destructive: false,
  );
  return agreed && (await Permission.microphone.request()).isGranted;
}

/// Home: tonight's alarm, recording the night, wake alarms and naps.
class TonightScreen extends ConsumerStatefulWidget {
  const TonightScreen({super.key});

  @override
  ConsumerState<TonightScreen> createState() => _TonightScreenState();
}

class _TonightScreenState extends ConsumerState<TonightScreen>
    with AlarmActions<TonightScreen> {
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

  Future<void> _start(SleepSettings settings) async {
    await Permission.notification.request();
    if (!mounted) return;
    await guideToPermissions(context, ref, Feature.sleep);
    bool sound = settings.trackSound;
    if (sound && !await Permission.microphone.isGranted) {
      if (!mounted) return;
      sound = await allowNightSound(context);
    }
    if (await attempt(() => engine.startTracking(sound: sound)) && mounted) {
      await context.push(AppRoutes.nightClock);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final AsyncValue<SleepSnapshot> live = ref.watch(sleepSnapshotProvider);
    final SleepSnapshot snap = live.value ?? const SleepSnapshot();
    final List<SleepNight> nights =
        ref.watch(nightsProvider).value ?? const <SleepNight>[];
    final DateTime now = DateTime.now();
    final WakeAlarm? next = snap.next;
    final List<WakeAlarm> alarms = snap.ofKind(AlarmKind.wake)
      ..sort(
        (WakeAlarm a, WakeAlarm b) =>
            (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
      );
    // A plain alarm that will end the night anyway deserves a mention.
    final WakeAlarm? early = (snap.ofKind(AlarmKind.alarm)
          ..removeWhere(
            (WakeAlarm a) =>
                a.nextAt == null ||
                a.nextAt!.difference(now) > const Duration(hours: 18),
          )
          ..sort((WakeAlarm a, WakeAlarm b) => a.nextAt!.compareTo(b.nextAt!)))
        .firstOrNull;
    final List<WakeAlarm> naps =
        snap.alarms.where((WakeAlarm a) => a.nap).toList();

    return DoubleBackToExit(
      child: TabPage(
        home: true,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(child: Wordmark()),
              const SettingsButton(),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            next == null ? 'No wake alarm' : 'Wake at ${clockOf(next.nextAt!)}',
            style: s.display(48),
          ),
          Text(
            next == null
                ? 'Sleep in, or add one.'
                : '${untilLabel(next.nextAt!, now)}.',
            style: next == null
                ? s.display(30, color: s.inkMuted)
                : s.display(48, color: s.signal),
          ),
          if (next == null && early != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              '${early.title} is set for ${clockOf(early.nextAt!)}, '
              '${untilLabel(early.nextAt!, now)}.',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: s.sans(15, weight: FontWeight.w400, color: s.inkMuted),
            ),
          ],
          if (next != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              '${_bedtimeLine(next.nextAt!, snap.settings.goalMinutes, now)}'
              '${next.onlyInLightSleep ? ' Rings only in light sleep.' : ''}',
              style: s.sans(15, weight: FontWeight.w400, color: s.inkMuted),
            ),
          ],
          const SizedBox(height: 22),
          if (live.hasError)
            Panel(
              borderColor: s.signal,
              child: Text(
                'The alarm engine did not answer. Restart the app; until then '
                'do not rely on wake alarms.',
                style: s.sans(15),
              ),
            ),
          const AlarmHealth(),
          if (snap.checkAsked)
            NoticeCard(
              title: 'Still up?',
              body: 'Answer, or the alarm rings again.',
              action: "I'm up",
              onTap: () => attempt(engine.confirmUp),
            ),
          for (final SnoozeState z in snap.snoozes)
            if (z.alarm.isWake) snoozeNotice(z),
          _TrackPanel(
            tracking: snap.tracking,
            settings: snap.settings,
            now: now,
            onStart: () => _start(snap.settings),
            onOpen: () => context.push(AppRoutes.nightClock),
            onSound: (bool on) async {
              if (on && !await allowNightSound(context)) return;
              await attempt(
                () =>
                    engine.saveSettings(snap.settings.copyWith(trackSound: on)),
              );
            },
          ),
          const SizedBox(height: 30),
          SectionLabel(
            'Wake alarms',
            trailing: Text(
              '${alarms.where((WakeAlarm a) => a.enabled).length} ON',
              style: s.mono(11),
            ),
          ),
          const SizedBox(height: 8),
          for (final WakeAlarm a in alarms) alarmRow(a),
          const SizedBox(height: 12),
          SignalButton(
            label: 'Add a wake alarm',
            icon: Icons.add_rounded,
            onPressed: () => context.push(AppRoutes.newTimer(AlarmKind.wake)),
          ),
          const SizedBox(height: 30),
          const SectionLabel('Nap'),
          const SizedBox(height: 12),
          for (final WakeAlarm n in naps)
            if (n.nextAt != null)
              NoticeCard(
                title: 'Nap until ${clockOf(n.nextAt!)}',
                body: untilLabel(n.nextAt!, now),
                action: 'Cancel',
                onTap: () => attempt(() => engine.deleteAlarm(n.id)),
              ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final int m in const <int>[10, 20, 30, 45, 60, 90])
                ChoicePill(
                  label: '$m min',
                  onTap: () async {
                    if (await attempt(
                          () => ref.read(sleepControllerProvider).startNap(m),
                        ) &&
                        context.mounted) {
                      showSurveyToast(context, 'Nap alarm set for $m minutes');
                    }
                  },
                ),
            ],
          ),
          if (nights.isNotEmpty) ...<Widget>[
            const SizedBox(height: 30),
            const SectionLabel('Last night'),
            const SizedBox(height: 12),
            NightTile(
              night: nights.first,
              score: SleepStats.score(
                nights.first,
                snap.settings.goalMinutes,
                earlier: nights,
              ),
              onTap: () => context.push(AppRoutes.night(nights.first.id)),
            ),
          ],
        ],
      ),
    );
  }

  static String _bedtimeLine(DateTime wake, int goal, DateTime now) {
    final DateTime bed = wake.subtract(Duration(minutes: goal + 15));
    if (bed.isAfter(now)) {
      return 'In bed by ${clockOf(bed)} for ${durationLabel(goal)} of sleep.';
    }
    final int left = wake.difference(now).inMinutes - 15;
    return left <= 20
        ? 'Almost time.'
        : 'Asleep in 15 minutes, you get ${durationLabel(left)}.';
  }
}

class _TrackPanel extends StatelessWidget {
  const _TrackPanel({
    required this.tracking,
    required this.settings,
    required this.now,
    required this.onStart,
    required this.onOpen,
    required this.onSound,
  });
  final TrackingState? tracking;
  final SleepSettings settings;
  final DateTime now;
  final VoidCallback onStart;
  final VoidCallback onOpen;
  final ValueChanged<bool> onSound;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final TrackingState? t = tracking;
    if (t != null) {
      return PressScale(
        onTap: onOpen,
        semanticLabel: 'Open the night clock',
        child: Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              StatusTag(
                label: t.running ? 'Tracking' : 'Paused by Android',
                color: t.running ? s.live : s.signal,
                pulsing: t.running,
              ),
              Text(
                durationLabel(now.difference(t.startedAt).inMinutes),
                style: s.display(40),
              ),
              const SizedBox(height: 8),
              LiveMovement(values: t.activity, color: s.inkMuted),
              const SizedBox(height: 8),
              Text(
                'Tap for the night clock and to stop.',
                style: s.sans(13, color: s.inkMuted),
              ),
            ],
          ),
        ),
      );
    }
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Track tonight', style: s.display(30)),
          const SizedBox(height: 8),
          Text(
            'Plug the phone in and lay it face down on the mattress, near '
            'your pillow. Smart wake then picks a light moment to ring.',
            style: s.sans(
              14,
              weight: FontWeight.w400,
              color: s.inkMuted,
              height: 1.45,
            ),
          ),
          SwitchRow(
            title: 'Listen for snoring',
            subtitle: 'Uses the microphone. Nothing leaves the phone.',
            value: settings.trackSound,
            last: true,
            onChanged: onSound,
          ),
          const SizedBox(height: 8),
          // A node of its own, or screen readers merge it into the card.
          Semantics(
            container: true,
            child: SignalButton(
              label: 'Start sleep',
              icon: Icons.bedtime_rounded,
              tone: SignalButtonTone.ink,
              onPressed: onStart,
            ),
          ),
        ],
      ),
    );
  }
}
