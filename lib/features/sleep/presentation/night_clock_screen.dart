import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/hold_to_stop.dart';
import '../../../core/utils/time_format.dart';
import '../application/sleep_controller.dart';
import '../domain/sleep_night.dart';
import '../domain/sleep_state.dart';
import 'widgets/alarm_widgets.dart';
import 'widgets/charts.dart';

/// A dim, black clock while the night is recorded. The screen may switch off:
/// recording does not need it.
class NightClockScreen extends ConsumerStatefulWidget {
  const NightClockScreen({super.key});

  @override
  ConsumerState<NightClockScreen> createState() => _NightClockScreenState();
}

class _NightClockScreenState extends ConsumerState<NightClockScreen> {
  late final Timer _tick;
  bool _stayOn = false;

  static const Color _ink = Color(0xFFB5432A);

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    GeoAlarmNative.keepScreenOn(enabled: false);
    GeoAlarmNative.setBrightness(null);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _toggleStayOn() {
    setState(() => _stayOn = !_stayOn);
    GeoAlarmNative.keepScreenOn(enabled: _stayOn);
    GeoAlarmNative.setBrightness(_stayOn ? 0.02 : null);
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final SleepSnapshot snap =
        ref.watch(sleepSnapshotProvider).value ?? const SleepSnapshot();
    final TrackingState? t = snap.tracking;
    final DateTime now = DateTime.now();
    final DateTime? wake = snap.next?.nextAt;
    // OLED screens burn in: drift by a few pixels each minute.
    final Offset drift =
        Offset((now.minute % 7 - 3) * 3, (now.minute % 5 - 2) * 4);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) =>
              SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        IconButton(
                          tooltip: 'Back',
                          onPressed: () => context.canPop()
                              ? context.pop()
                              : context.go(AppRoutes.home),
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: _ink,
                          ),
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: PressScale(
                              onTap: _toggleStayOn,
                              semanticLabel: _stayOn
                                  ? 'Let the screen sleep'
                                  : 'Keep clock on',
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  _stayOn ? 'Clock stays on' : 'Keep clock on',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: s.sans(14, color: _ink),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Transform.translate(
                      offset: drift,
                      child: Column(
                        children: <Widget>[
                          Text(
                            clockLabel(now.hour, now.minute),
                            style: s.display(112, color: _ink),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            wake == null
                                ? 'No wake alarm'
                                : 'Alarm ${clockOf(wake)}, ${untilLabel(wake, now)}',
                            style: s.sans(16, color: _ink),
                          ),
                          const SizedBox(height: 26),
                          if (t != null) ...<Widget>[
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 360),
                              child: LiveMovement(
                                values: t.activity,
                                color: _ink.withValues(alpha: 0.7),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Tracking for '
                              '${durationLabel(now.difference(t.startedAt).inMinutes)}'
                              '${t.listening ? ', listening' : ''}',
                              style: s.sans(
                                13,
                                color: _ink.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (t != null)
                      HoldToStop(
                        color: const Color(0xFF3A1810),
                        onColor: const Color(0xFFE58A70),
                        size: 128,
                        caption: 'to end',
                        semanticLabel: 'End sleep tracking',
                        onConfirmed: () =>
                            ref.read(sleepEngineProvider).stopTracking(),
                      )
                    else
                      const SizedBox(height: 164),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
