import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/hold_to_stop.dart';
import '../../../core/utils/time_format.dart';
import '../application/sleep_controller.dart';
import '../domain/sleep_state.dart';
import '../domain/wake_alarm.dart';
import 'widgets/app_widgets.dart';
import 'widgets/puzzles.dart';

/// The ringing alarm or reminder. The sound is the native service's; this only shows
/// it and sends Stop or Snooze. The router leaves this screen when the ring
/// ends, whoever ended it.
class WakeRingScreen extends ConsumerStatefulWidget {
  const WakeRingScreen({super.key});

  @override
  ConsumerState<WakeRingScreen> createState() => _WakeRingScreenState();
}

class _WakeRingScreenState extends ConsumerState<WakeRingScreen> {
  late final Timer _tick;
  bool _solving = false;
  bool _busy = false;
  double? _brightness;

  static const Color _night = Color(0xFF2A1410);
  static const Color _day = Color(0xFFFFC27A);

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    GeoAlarmNative.setShowOverLockScreen(enabled: true);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    GeoAlarmNative.setBrightness(null);
    GeoAlarmNative.setShowOverLockScreen(enabled: false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<void> _do(Future<Object?> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final RingState? ring = ref.watch(sleepSnapshotProvider).value?.ring;
    final DateTime now = DateTime.now();
    final WakeAlarm? a = ring?.alarm;

    // Sunrise: over the ramp, but at least a minute, so it is a dawn.
    double dawn = 1;
    if (ring != null && a!.sunrise) {
      final int full = a.rampSeconds < 60 ? 60 : a.rampSeconds;
      dawn = (now.difference(ring.startedAt).inSeconds / full)
          .clamp(0, 1)
          .toDouble();
      final double level = 0.15 + 0.85 * dawn;
      if (_brightness != level) {
        _brightness = level;
        GeoAlarmNative.setBrightness(level);
      }
    }
    // Dawn colours belong to waking up; the rest looks like the app.
    final bool wake = a?.isWake ?? true;
    final Color field = wake ? Color.lerp(_night, _day, dawn)! : s.ground;
    final bool light = field.computeLuminance() > 0.22;
    final Color ink = !wake
        ? s.ink
        : light
            ? const Color(0xFF1F0E05)
            : const Color(0xFFFFEBD6);
    final bool puzzle = a != null && a.puzzle != WakePuzzle.none;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: field,
        body: ring == null
            ? const SizedBox.shrink()
            : SafeArea(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints box) =>
                      SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Column(
                              children: <Widget>[
                                const SizedBox(width: double.infinity),
                                if (!_solving) const SizedBox(height: 24),
                                Text(
                                  clockLabel(now.hour, now.minute),
                                  style: s.display(
                                    _solving ? 44 : 104,
                                    color: ink,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                if (a!.isApp && !_solving) ...<Widget>[
                                  const SizedBox(height: 14),
                                  AppIcon(
                                    a.trigger!.package,
                                    a.trigger!.name,
                                    size: 76,
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                Text(
                                  a.label.isNotEmpty || !a.isWake
                                      ? a.title
                                      : a.nap
                                          ? 'Nap is over'
                                          : 'Good morning',
                                  textAlign: TextAlign.center,
                                  style: s.sans(
                                    20,
                                    weight: FontWeight.w600,
                                    color: ink,
                                  ),
                                ),
                                if (a.isApp && !_solving)
                                  Text(
                                    a.label.isEmpty
                                        ? 'sent the notification you were '
                                            'waiting for'
                                        : 'From ${a.trigger!.name}',
                                    textAlign: TextAlign.center,
                                    style: s.sans(16, color: ink),
                                  ),
                                if (a.note.isNotEmpty && !_solving) ...<Widget>[
                                  const SizedBox(height: 10),
                                  Text(
                                    a.note,
                                    textAlign: TextAlign.center,
                                    style: s.sans(
                                      16,
                                      weight: FontWeight.w400,
                                      color: ink,
                                      height: 1.45,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 24),
                            if (_solving)
                              PuzzleView(
                                puzzle: a.puzzle,
                                level: a.puzzleLevel,
                                ink: ink,
                                field: field,
                                shakes: ref.read(sleepEngineProvider).shakes,
                                onProgress: () => ref
                                    .read(sleepEngineProvider)
                                    .quiet(const Duration(seconds: 20)),
                                onSolved: () =>
                                    _do(ref.read(sleepEngineProvider).stop),
                              )
                            else
                              Column(
                                children: <Widget>[
                                  if (ring.snoozesLeft > 0) ...<Widget>[
                                    SignalButton(
                                      label: 'Snooze ${a.snoozeMinutes} min '
                                          '· ${ring.snoozesLeft} left',
                                      icon: Icons.snooze_rounded,
                                      tone: SignalButtonTone.ink,
                                      height: 72,
                                      onPressed: _busy
                                          ? null
                                          : () => _do(
                                                ref
                                                    .read(sleepEngineProvider)
                                                    .snooze,
                                              ),
                                    ),
                                    const SizedBox(height: 26),
                                  ],
                                  if (puzzle)
                                    PressScale(
                                      onTap: () {
                                        ref.read(sleepEngineProvider).quiet(
                                              const Duration(seconds: 20),
                                            );
                                        setState(() => _solving = true);
                                      },
                                      semanticLabel: 'Stop: ${a.puzzle.about}',
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 34,
                                          vertical: 20,
                                        ),
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: ink,
                                            width: 1.5,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(50),
                                        ),
                                        child: Text(
                                          'Stop · ${a.puzzle.about}',
                                          textAlign: TextAlign.center,
                                          style: s.sans(
                                            17,
                                            weight: FontWeight.w600,
                                            color: ink,
                                          ),
                                        ),
                                      ),
                                    )
                                  else if (a.isReminder)
                                    SignalButton(
                                      label: 'Done',
                                      icon: Icons.check_rounded,
                                      height: 84,
                                      onPressed: _busy
                                          ? null
                                          : () => _do(
                                                ref
                                                    .read(sleepEngineProvider)
                                                    .stop,
                                              ),
                                    )
                                  else
                                    HoldToStop(
                                      color: ink,
                                      onColor: field,
                                      size: 128,
                                      onConfirmed: () => _do(
                                        ref.read(sleepEngineProvider).stop,
                                      ),
                                    ),
                                ],
                              ),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// A puzzle on its own: "Try it now", or ending a snooze early. Pops `true`
/// when solved.
class PuzzleScreen extends ConsumerWidget {
  const PuzzleScreen({required this.puzzle, required this.level, super.key});
  final WakePuzzle puzzle;
  final int level;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: RoundIconButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  onPressed: () => context.pop(false),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: PuzzleView(
                    puzzle: puzzle,
                    level: level,
                    ink: s.ink,
                    field: s.ground,
                    shakes: ref.read(sleepEngineProvider).shakes,
                    onSolved: () => context.pop(true),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
