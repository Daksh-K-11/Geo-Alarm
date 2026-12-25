import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/contour_backdrop.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/ui/hold_to_stop.dart';
import '../../../core/utils/app_foreground.dart';
import '../../../core/utils/distance_utils.dart';
import '../../../providers/app_providers.dart';
import '../application/alarm_controller.dart';
import '../domain/alarm.dart';
import '../domain/alarm_enums.dart';
import '../../../core/utils/time_format.dart';

/// The ringing alarm.
///
/// Full-bleed signal colour so it is unmistakable even half asleep, beacon
/// contours radiating from the waypoint, a live clock, and hold-to-stop so a
/// pocket or a stray palm cannot silence it.
class AlarmRingScreen extends ConsumerStatefulWidget {
  const AlarmRingScreen({required this.alarmId, super.key});

  final String alarmId;

  @override
  ConsumerState<AlarmRingScreen> createState() => _AlarmRingScreenState();
}

class _AlarmRingScreenState extends ConsumerState<AlarmRingScreen> {
  late Timer _clock;
  DateTime _now = DateTime.now();
  final DateTime _shownAt = DateTime.now();
  bool _left = false;
  bool _busy = false;

  /// When this ring started (captured while it rings: Stop overwrites
  /// lastTriggeredAt afterwards).
  DateTime? _rangAt;

  /// Snooze ring for the label, captured while ringing for the same reason.
  double? _snoozeAt;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // Visible over the keyguard only while ringing (see MainActivity).
    GeoAlarmNative.setShowOverLockScreen(enabled: true);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    // Back behind the keyguard: the rest of the app must not be reachable on
    // a locked phone once the alarm has been handled.
    GeoAlarmNative.setShowOverLockScreen(enabled: false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// Leaves the ring screen exactly once. Both the stop control and the state
  /// listener below call this; without the guard they could each pop a route
  /// (closing the screen underneath too) or use a disposed context.
  ///
  /// Where to: if the user was already in the app when the alarm rang, back
  /// to where they were in it. If the alarm is what brought the app up (lock
  /// screen, screen off, another app, the notification), the app steps aside
  /// and the user is back to whatever was there before: handling an alarm
  /// never strands them inside Geo Alarm.
  void _leave() {
    if (_left || !mounted) return;
    _left = true;
    final bool wasInApp =
        AppForeground.instance.wasOpenBefore(_rangAt ?? _shownAt);
    if (wasInApp && context.canPop()) {
      context.pop();
      return;
    }
    context.go(AppRoutes.places);
    if (!wasInApp) GeoAlarmNative.moveTaskToBack();
  }

  Future<void> _stopOutputs() async {
    await ref.read(audioServiceProvider).stop();
    await ref.read(vibrationServiceProvider).stop();
  }

  Future<void> _stop(AlarmController controller) async {
    if (_busy) return;
    setState(() => _busy = true);
    await _stopOutputs();
    await controller.dismissRinging(widget.alarmId);
    _leave();
  }

  Future<void> _snooze(AlarmController controller) async {
    if (_busy) return;
    setState(() => _busy = true);
    await _stopOutputs();
    await controller.snoozeRinging(widget.alarmId);
    _leave();
  }

  Future<void> _skipToday(AlarmController controller) async {
    if (_busy) return;
    setState(() => _busy = true);
    await _stopOutputs();
    await controller.snoozeRingingForToday(widget.alarmId);
    _leave();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<Alarm?>>(alarmByIdProvider(widget.alarmId),
        (_, AsyncValue<Alarm?> next) {
      // Only react to real data: a loading/error state is not "stopped".
      if (!next.hasValue) return;
      final Alarm? a = next.value;
      if (a == null || a.state != AlarmState.ringing) _leave();
    });

    final Survey s = Survey.of(context);
    final Alarm? data = ref.watch(alarmByIdProvider(widget.alarmId)).value;
    final AlarmController controller = ref.watch(alarmControllerProvider);
    if (data != null && data.state == AlarmState.ringing) {
      _rangAt ??= data.lastTriggeredAt;
      _snoozeAt = data.pendingSnoozeTarget;
    }
    final double? snoozeAt = _snoozeAt;

    // The ring screen is always "signal on ink", whatever the theme.
    final Color field = s.signal;
    final Color ink = s.isDark ? s.onSignal : const Color(0xFF1A0A04);
    final Color halo = ink.withValues(alpha: 0.55);

    final String title =
        data == null || data.title.isEmpty ? 'You have arrived' : data.title;
    final String time = clockLabel(_now.hour, _now.minute);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: PopScope(
        canPop: false,
        child: Scaffold(
          backgroundColor: field,
          body: Stack(
            children: <Widget>[
              Positioned.fill(
                child: ContourBackdrop(
                  style: ContourStyle.beacon,
                  color: ink,
                  opacity: 0.35,
                  origin: const Alignment(0, 0.52),
                ),
              ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints box) {
                    // A phone on its side is too short for one column: the
                    // place on the left, the controls on the right.
                    final bool sideways =
                        box.maxWidth > box.maxHeight && box.maxHeight < 600;
                    final List<Widget> info = <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            'ARRIVED',
                            style: s.mono(
                              12,
                              color: ink,
                              weight: FontWeight.w700,
                              tracking: 3,
                            ),
                          ),
                          const Spacer(),
                          Semantics(
                            label: 'Time $time',
                            child: ExcludeSemantics(
                              child: Text(
                                time,
                                style: s.mono(
                                  12,
                                  color: ink,
                                  weight: FontWeight.w700,
                                  tracking: 2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        height: 1.5,
                        color: ink.withValues(alpha: 0.35),
                      ),
                      SizedBox(height: sideways ? 16 : 28),
                      Semantics(
                        liveRegion: true,
                        header: true,
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: s.display(sideways ? 44 : 56, color: ink),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "you're here.",
                        style: s.display(
                          sideways ? 32 : 40,
                          color: ink.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (data != null)
                        Text(
                          'WITHIN ${DistanceUtils.format(data.effectiveRadius).toUpperCase()}'
                          '${data.address.isEmpty ? '' : ' OF ${data.address.toUpperCase()}'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: s.mono(11, color: ink.withValues(alpha: 0.75)),
                        ),
                    ];
                    final List<Widget> controls = <Widget>[
                      IgnorePointer(
                        ignoring: _busy,
                        child: HoldToStop(
                          color: ink,
                          onColor: field,
                          onConfirmed: () => _stop(controller),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'PRESS AND HOLD',
                        style: s.mono(10.5, color: halo, tracking: 2.4),
                      ),
                      // Snooze is one tap (it rings again); Stop is the
                      // deliberate press-and-hold.
                      if (snoozeAt != null) ...<Widget>[
                        const SizedBox(height: 22),
                        _RingAction(
                          label:
                              'Snooze · ring at ${DistanceUtils.format(snoozeAt)}',
                          icon: Icons.snooze_rounded,
                          ink: ink,
                          field: field,
                          filled: true,
                          onTap: _busy ? null : () => _snooze(controller),
                        ),
                      ],
                      // Same rule as Alarm.afterDismiss: only alarms that will
                      // ring again on a later day can be skipped for today.
                      if (data?.isRepeating ?? false) ...<Widget>[
                        const SizedBox(height: 12),
                        _RingAction(
                          label: 'Not today · back tomorrow',
                          ink: ink,
                          field: field,
                          onTap: _busy ? null : () => _skipToday(controller),
                        ),
                      ],
                    ];

                    if (sideways) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(28, 16, 28, 16),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: info,
                                ),
                              ),
                            ),
                            const SizedBox(width: 28),
                            SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: controls,
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: IntrinsicHeight(
                          child: Center(
                            child: ConstrainedBox(
                              constraints:
                                  const BoxConstraints(maxWidth: readableWidth),
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(28, 20, 28, 24),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    ...info,
                                    const Spacer(),
                                    Center(
                                      child: Column(
                                        children: controls,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A pill on the ringing screen: filled for Snooze, outlined otherwise.
class _RingAction extends StatelessWidget {
  const _RingAction({
    required this.label,
    required this.ink,
    required this.field,
    required this.onTap,
    this.icon,
    this.filled = false,
  });

  final String label;
  final IconData? icon;
  final Color ink;
  final Color field;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final Color fg = filled ? field : ink;
    return PressScale(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        decoration: BoxDecoration(
          color: filled ? ink : null,
          borderRadius: BorderRadius.circular(40),
          border: filled
              ? null
              : Border.all(color: ink.withValues(alpha: 0.4), width: 1.2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 20, color: fg),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: s.sans(15, weight: FontWeight.w600, color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
