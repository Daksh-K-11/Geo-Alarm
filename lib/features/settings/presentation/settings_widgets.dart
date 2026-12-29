import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/ui/instruments.dart';
import '../../../providers/app_providers.dart';
import '../../../services/audio_service.dart';
import '../../../services/vibration_service.dart';
import '../../alarms/domain/alarm.dart';
import '../../alarms/domain/alarm_enums.dart';

/// Title and one line of explanation above a control.
class SettingHeading extends StatelessWidget {
  const SettingHeading(this.title, this.about, {super.key});
  final String title;
  final String about;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: s.sans(16, weight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(
            about,
            style: s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
          ),
        ],
      ),
    );
  }
}

/// What has to be allowed, as a checklist with a meter.
class CheckList extends StatelessWidget {
  const CheckList({required this.checks, this.optional = false, super.key});
  final List<Check> checks;

  /// Nothing that is on needs these: said calmly, not as a warning.
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final int ready = checks.where((Check c) => c.ok).length;
    final bool all = ready == checks.length;
    final Color open = optional ? s.inkMuted : s.signal;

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
                style: s.display(48, color: all ? s.live : open),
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
                        label: all
                            ? 'All systems go'
                            : optional
                                ? 'Optional'
                                : 'Action needed',
                        color: all ? s.live : open,
                        pulsing: !all && !optional,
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
            CheckRow(
              check: checks[i],
              last: i == checks.length - 1,
              optional: optional,
            ),
        ],
      ),
    );
  }
}

/// One thing an alarm depends on, and how to put it right.
class Check {
  const Check(this.label, this.hint, this.ok, this.fix);

  final String label;
  final String hint;
  final bool ok;
  final VoidCallback fix;
}

class CheckRow extends StatelessWidget {
  const CheckRow({
    required this.check,
    required this.last,
    this.optional = false,
    super.key,
  });

  final Check check;
  final bool last;
  final bool optional;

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
                border: check.ok
                    ? null
                    : Border.all(
                        color: optional ? s.inkMuted : s.signal,
                        width: 1.5,
                      ),
              ),
              child: Icon(
                check.ok
                    ? Icons.check_rounded
                    : optional
                        ? Icons.remove_rounded
                        : Icons.priority_high_rounded,
                size: 15,
                color: check.ok
                    ? s.onLive
                    : optional
                        ? s.inkMuted
                        : s.signal,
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
                  check.hint,
                  style: s.sans(
                    13,
                    weight: FontWeight.w400,
                    color: s.inkMuted,
                  ),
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
                  color: optional ? s.raised : s.signal,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  'FIX',
                  style: s.mono(
                    10.5,
                    color: optional ? s.ink : s.onSignal,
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

/// Plays the classic tone and vibration together for 10 seconds.
class TestAlarmButton extends ConsumerStatefulWidget {
  const TestAlarmButton({super.key});

  @override
  ConsumerState<TestAlarmButton> createState() => TestAlarmButtonState();
}

class TestAlarmButtonState extends ConsumerState<TestAlarmButton> {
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
            ringtonePath: 'assets/sounds/classic.wav',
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

class LinkRow extends StatelessWidget {
  const LinkRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
    this.last = false,
    super.key,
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
