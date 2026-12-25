import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../application/sleep_controller.dart';
import '../domain/sleep_night.dart';
import '../domain/sleep_state.dart';
import 'sleep_shell.dart';
import 'tonight_screen.dart';

/// Settings that only concern sleep. What all alarms share is in Settings.
class SleepSettingsScreen extends ConsumerWidget {
  const SleepSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final SleepSettings v = ref.watch(sleepSnapshotProvider).value?.settings ??
        const SleepSettings();
    Future<void> set(SleepSettings next) =>
        ref.read(sleepEngineProvider).saveSettings(next);
    Widget heading(String title, String about) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: s.sans(16, weight: FontWeight.w600)),
              Text(
                about,
                style: s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
              ),
            ],
          ),
        );
    Widget rail(Map<int, String> options, int value, ValueChanged<int> on) =>
        RailSelector<int>(
          options: <RailOption<int>>[
            for (final MapEntry<int, String> e in options.entries)
              RailOption<int>(e.key, e.value),
          ],
          value: value,
          onChanged: on,
        );

    return Scaffold(
      body: PageBody(
        top: 10,
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: RoundIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back',
              filled: true,
              onPressed: () => context.canPop()
                  ? context.pop()
                  : context.go(AppRoutes.settings),
            ),
          ),
          const SizedBox(height: 18),
          Text('Sleep & wake-up', style: s.display(44)),
          const SizedBox(height: 26),
          const SectionLabel('Goal'),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              RoundIconButton(
                icon: Icons.remove_rounded,
                tooltip: '15 minutes less',
                onPressed: v.goalMinutes <= 240
                    ? null
                    : () => set(v.copyWith(goalMinutes: v.goalMinutes - 15)),
              ),
              Expanded(
                child: Text(
                  durationLabel(v.goalMinutes),
                  textAlign: TextAlign.center,
                  style: s.display(40),
                ),
              ),
              RoundIconButton(
                icon: Icons.add_rounded,
                tooltip: '15 minutes more',
                onPressed: v.goalMinutes >= 720
                    ? null
                    : () => set(v.copyWith(goalMinutes: v.goalMinutes + 15)),
              ),
            ],
          ),
          SwitchRow(
            title: 'Bedtime reminder',
            subtitle: 'Worked out from your next wake alarm and your goal.',
            value: v.bedtimeReminder,
            last: true,
            onChanged: (bool on) => set(v.copyWith(bedtimeReminder: on)),
          ),
          if (v.bedtimeReminder)
            rail(
              const <int, String>{
                0: 'On time',
                15: '15 m',
                30: '30 m',
                60: '1 h',
              },
              v.bedtimeLead,
              (int m) => set(v.copyWith(bedtimeLead: m)),
            ),
          const SizedBox(height: 28),
          const SectionLabel('While tracking'),
          SwitchRow(
            title: 'Listen for snoring and talking',
            subtitle: 'Microphone on only while tracking, analysed here.',
            value: v.trackSound,
            onChanged: (bool on) async {
              if (on && !await allowNightSound(context)) return;
              await set(v.copyWith(trackSound: on));
            },
          ),
          SwitchRow(
            title: 'Keep sound clips',
            subtitle: 'Up to 40 a night, 12 seconds each, for you to replay.',
            value: v.keepClips,
            onChanged: (bool on) => set(v.copyWith(keepClips: on)),
          ),
          SwitchRow(
            title: 'Nudge me when I snore',
            subtitle: 'A short buzz after a few minutes of steady snoring.',
            value: v.snoreNudge,
            onChanged: (bool on) => set(v.copyWith(snoreNudge: on)),
          ),
          SwitchRow(
            title: 'Fade sounds once asleep',
            subtitle: 'Sleep sounds stop by themselves when you lie still.',
            value: v.fadeOnSleep,
            last: true,
            onChanged: (bool on) => set(v.copyWith(fadeOnSleep: on)),
          ),
          if (v.keepClips) ...<Widget>[
            heading('Delete clips after', 'The night itself is kept.'),
            rail(
              const <int, String>{
                7: '7 d',
                30: '30 d',
                90: '90 d',
                0: 'Never',
              },
              v.clipDays,
              (int d) => set(v.copyWith(clipDays: d)),
            ),
          ],
        ],
      ),
    );
  }
}
