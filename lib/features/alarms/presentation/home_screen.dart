import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/contour_backdrop.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/ui/instruments.dart';
import '../../../core/utils/distance_utils.dart';
import '../../../providers/app_providers.dart';
import '../../../services/permission_service.dart';
import '../../settings/application/readiness.dart';
import '../../settings/application/settings_controller.dart';
import '../../settings/presentation/permissions_screen.dart';
import '../../settings/presentation/settings_button.dart';
import '../application/alarm_controller.dart';
import '../application/monitor_status_provider.dart';
import '../domain/alarm.dart';
import 'widgets/alarm_card.dart';
import '../../../core/utils/time_format.dart';

/// Home: what is being watched, how the monitor is doing, and the waypoints.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _delete(BuildContext context, WidgetRef ref, Alarm alarm) async {
    final AlarmController controller = ref.read(alarmControllerProvider);
    await controller.delete(alarm.id);
    if (!context.mounted) return;
    showSurveyToast(
      context,
      '"${alarm.title.isEmpty ? 'Waypoint' : alarm.title}" deleted',
      actionLabel: 'UNDO',
      onAction: () => controller.save(alarm),
    );
  }

  Future<void> _more(BuildContext context, WidgetRef ref, Alarm alarm) async {
    final WaypointAction? action = await showWaypointActions(context, alarm);
    if (action == null || !context.mounted) return;
    final AlarmController controller = ref.read(alarmControllerProvider);
    switch (action) {
      case WaypointAction.edit:
        context.push(AppRoutes.edit(alarm.id));
      case WaypointAction.duplicate:
        await controller.duplicate(alarm);
        if (context.mounted) showSurveyToast(context, 'Duplicated');
      case WaypointAction.resetToday:
        await controller.resetForToday(alarm);
      case WaypointAction.snoozeToday:
        await controller.snoozeForToday(alarm);
        if (context.mounted) showSurveyToast(context, 'Skipped for today');
      case WaypointAction.delete:
        await _delete(context, ref, alarm);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final AsyncValue<List<Alarm>> alarms = ref.watch(alarmListProvider);
    final bool expected = ref.watch(shouldMonitorProvider);
    final AlarmController controller = ref.watch(alarmControllerProvider);
    final List<Alarm> list = alarms.value ?? const <Alarm>[];
    final MonitorStatus monitor =
        ref.watch(monitorStatusProvider).value ?? const MonitorStatus.stopped();
    final double bottomInset = MediaQuery.paddingOf(context).bottom;
    final double side = readableSide(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlayFor(s),
      child: DoubleBackToExit(
        child: Scaffold(
          body: Stack(
            children: <Widget>[
              const Positioned.fill(child: ContourBackdrop()),
              CustomScrollView(
                slivers: <Widget>[
                  SliverSafeArea(
                    bottom: false,
                    sliver: SliverPadding(
                      padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                      sliver: SliverToBoxAdapter(
                        child: _Header(alarms: list, loading: alarms.isLoading),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 22, side, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        children: <Widget>[
                          const _PermissionStrip(),
                          _MonitorPanel(expected: expected),
                        ],
                      ),
                    ),
                  ),
                  ...alarms.when(
                    loading: () => <Widget>[
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: _Loading()),
                      ),
                    ],
                    error: (Object error, _) => <Widget>[
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _Problem(message: '$error'),
                      ),
                    ],
                    data: (List<Alarm> items) => items.isEmpty
                        ? <Widget>[
                            const SliverFillRemaining(
                              hasScrollBody: false,
                              child: _EmptyState(),
                            ),
                          ]
                        : <Widget>[
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(side, 30, side, 14),
                              sliver: SliverToBoxAdapter(
                                child: SectionLabel(
                                  'Waypoints',
                                  trailing: Text(
                                    twoDigits(items.length),
                                    style: s.mono(11, color: s.inkMuted),
                                  ),
                                ),
                              ),
                            ),
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                side - 4,
                                0,
                                side - 4,
                                130 + bottomInset,
                              ),
                              sliver: SliverList.separated(
                                itemCount: items.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 12),
                                itemBuilder: (BuildContext context, int i) {
                                  final Alarm alarm = items[i];
                                  return Reveal(
                                    key: ValueKey<String>(alarm.id),
                                    delay: Duration(
                                      milliseconds: 60 * i.clamp(0, 6),
                                    ),
                                    child: AlarmCard(
                                      alarm: alarm,
                                      index: i + 1,
                                      liveDistance: monitor.running
                                          ? monitor.distances[alarm.id]
                                          : null,
                                      waitingToLeave: monitor.waitingForExit
                                          .contains(alarm.id),
                                      onTap: () => context
                                          .push(AppRoutes.edit(alarm.id)),
                                      onToggle: (bool v) async {
                                        await controller.setEnabled(
                                          alarm,
                                          enabled: v,
                                        );
                                        if (v && context.mounted) {
                                          await guideToPermissions(
                                            context,
                                            ref,
                                            Feature.place,
                                          );
                                        }
                                      },
                                      onDelete: () =>
                                          _delete(context, ref, alarm),
                                      onDuplicate: () async {
                                        await controller.duplicate(alarm);
                                        if (context.mounted) {
                                          showSurveyToast(
                                            context,
                                            'Duplicated',
                                          );
                                        }
                                      },
                                      onMore: () => _more(context, ref, alarm),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                  ),
                ],
              ),
              // Bottom action, over a fade so list content never collides with it.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Container(
                    height: 130 + bottomInset,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          s.ground.withValues(alpha: 0),
                          s.ground,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 22 + bottomInset,
                child: Center(
                  child: Reveal(
                    delay: const Duration(milliseconds: 200),
                    child: SizedBox(
                      width: 260,
                      child: SignalButton(
                        label: 'Drop a waypoint',
                        icon: Icons.add_location_alt_outlined,
                        onPressed: () => context.push(AppRoutes.newAlarm),
                      ),
                    ),
                  ),
                ),
              ),
              const StatusBarScrim(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.alarms, required this.loading});

  final List<Alarm> alarms;
  final bool loading;

  static const List<String> _days = <String>[
    'MON',
    'TUE',
    'WED',
    'THU',
    'FRI',
    'SAT',
    'SUN',
  ];
  static const List<String> _months = <String>[
    'JAN',
    'FEB',
    'MAR',
    'APR',
    'MAY',
    'JUN',
    'JUL',
    'AUG',
    'SEP',
    'OCT',
    'NOV',
    'DEC',
  ];
  static const List<String> _words = <String>[
    'No',
    'One',
    'Two',
    'Three',
    'Four',
    'Five',
    'Six',
    'Seven',
    'Eight',
    'Nine',
    'Ten',
    'Eleven',
    'Twelve',
  ];

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final DateTime now = DateTime.now();
    final String date =
        '${_days[now.weekday - 1]} ${twoDigits(now.day)} ${_months[now.month - 1]}';

    final int watching = alarms.where((Alarm a) => a.needsMonitoring).length;
    final int armedNow = alarms.where((Alarm a) => a.isArmed).length;

    final (String line1, String line2) = alarms.isEmpty
        ? ('Where should', 'we wake you?')
        : watching == 0
            ? ('All quiet.', 'Nothing armed.')
            : (
                '${watching < _words.length ? _words[watching] : '$watching'} '
                    '${watching == 1 ? 'place' : 'places'}',
                armedNow > 0 ? 'on watch.' : 'on standby.',
              );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Wordmark(
                trailing: Text(date, style: s.mono(11, color: s.inkFaint)),
              ),
            ),
            const SizedBox(width: 12),
            const SettingsButton(),
          ],
        ),
        const SizedBox(height: 26),
        AnimatedSwitcher(
          duration: Survey.slow,
          switchInCurve: Survey.settle,
          transitionBuilder: (Widget child, Animation<double> a) =>
              FadeTransition(
            opacity: a,
            child: SlideTransition(
              position:
                  Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero)
                      .animate(a),
              child: child,
            ),
          ),
          child: loading
              ? const SizedBox(height: 104)
              : Semantics(
                  header: true,
                  key: ValueKey<String>('$line1|$line2'),
                  child: Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        TextSpan(text: '$line1\n', style: s.display(50)),
                        TextSpan(
                          text: line2,
                          style: s.display(
                            50,
                            color: watching > 0 ? s.signal : s.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _PermissionStrip extends ConsumerWidget {
  const _PermissionStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final PermissionStatusSnapshot? snap =
        ref.watch(permissionStatusProvider).value;

    final String? message = snap == null || snap.isFullyGranted
        ? null
        : !snap.locationServiceEnabled
            ? 'Location is switched off'
            : !snap.canMonitor
                ? 'Location access is needed'
                : 'Some permissions are missing';

    return AnimatedSize(
      duration: Survey.medium,
      curve: Survey.settle,
      child: message == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: PressScale(
                // Location switched off: Google's in-place switch, like
                // Maps. Anything else is fixed from Settings.
                onTap: () async {
                  if (snap != null && !snap.locationServiceEnabled) {
                    await ref
                        .read(permissionServiceProvider)
                        .enableLocationService();
                    ref.invalidate(permissionStatusProvider);
                  } else {
                    await context.push(
                      '${AppRoutes.permissions}?for=${Feature.place.name}',
                    );
                  }
                },
                semanticLabel: '$message. Tap to fix.',
                child: Panel(
                  color: Color.alphaBlend(
                    s.signal.withValues(alpha: 0.12),
                    s.surface,
                  ),
                  borderColor: s.signal.withValues(alpha: 0.5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  child: Row(
                    children: <Widget>[
                      PulseDot(color: s.signal, size: 8),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              message,
                              style: s.sans(15, weight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'ALARMS MAY NOT RING · TAP TO FIX',
                              style: s.mono(10, color: s.signal),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.arrow_forward_rounded, color: s.signal),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// A live readout from the background service itself, not from assumptions.
class _MonitorPanel extends ConsumerWidget {
  const _MonitorPanel({required this.expected});

  final bool expected;

  /// "20 S" / "5 MIN".
  static String _every(int seconds) =>
      seconds < 90 ? '$seconds S' : '${(seconds / 60).round()} MIN';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final MonitorStatus status =
        ref.watch(monitorStatusProvider).value ?? const MonitorStatus.stopped();
    final bool running = status.running;

    if (!expected && !running) return const SizedBox.shrink();

    final String? nearest = status.nearestMetres == null
        ? null
        : DistanceUtils.format(status.nearestMetres!);
    final List<String> parts = nearest?.split(' ') ?? <String>['—'];
    final double? kmh = status.speedMetresPerSecond == null
        ? null
        : status.speedMetresPerSecond! * 3.6;

    final String unit = !running
        ? ''
        : status.idle
            ? 'ON STANDBY'
            : parts.length > 1
                ? parts[1].toUpperCase()
                : 'LOCATING…';

    final (String tag, Color tagColor) = !running
        ? ('Stopped', s.signal)
        : status.idle
            ? ('Standby', s.caution)
            : ('Live', s.live);

    final List<String> details = <String>[
      if (running && !status.idle && status.intervalSeconds != null)
        '${status.usingGps == false ? 'WI-FI/CELL' : 'GPS'} · ${_every(status.intervalSeconds!)}',
      if (running && !status.idle && status.intervalSeconds == null)
        'STARTING…',
      if (running && status.idle) 'NOTHING ARMED NOW',
      if (running &&
          !status.idle &&
          status.accuracyMetres != null &&
          status.accuracyMetres!.isFinite)
        '±${status.accuracyMetres!.round()} M'
            '${kmh != null && kmh >= 3 ? ' · ${kmh.round()} KM/H' : ''}',
    ];

    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'NEAREST WAYPOINT',
                        style: s.mono(10, color: s.inkFaint),
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: <Widget>[
                            Text(
                              running && !status.idle ? parts.first : '—',
                              style: s.display(44),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              unit,
                              style: s.mono(
                                11,
                                color: s.inkMuted,
                                weight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Container(width: 1, height: 58, color: s.hairline),
                const SizedBox(width: 16),
                SizedBox(
                  width: 128,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      StatusTag(
                        label: tag,
                        color: tagColor,
                        pulsing: running && !status.idle,
                      ),
                      const SizedBox(height: 6),
                      if (running)
                        for (final String line in details)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              line,
                              maxLines: 1,
                              overflow: TextOverflow.fade,
                              softWrap: false,
                              style: s.mono(10, color: s.inkMuted),
                            ),
                          )
                      else
                        PressScale(
                          onTap: () => ref
                              .read(alarmControllerProvider)
                              .restoreMonitoring(),
                          semanticLabel: 'Restart monitoring',
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: s.ink,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'RESTART',
                              style: s.mono(
                                10.5,
                                color: s.ground,
                                weight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Inset from the rounded corners so the beam never leaves the card.
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: _ScanLine(
              active: running && !status.idle,
              color: !running
                  ? s.signal
                  : status.idle
                      ? s.caution
                      : s.live,
            ),
          ),
        ],
      ),
    );
  }
}

/// A thin beam sweeping along the bottom edge of the monitor panel.
class _ScanLine extends StatefulWidget {
  const _ScanLine({required this.active, required this.color});

  final bool active;
  final Color color;

  @override
  State<_ScanLine> createState() => _ScanLineState();
}

class _ScanLineState extends State<_ScanLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_ScanLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final bool run = widget.active && !MediaQuery.disableAnimationsOf(context);
    if (run && !_c.isAnimating) _c.repeat();
    if (!run && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 3,
        child: AnimatedBuilder(
          animation: _c,
          builder: (BuildContext context, _) => CustomPaint(
            size: const Size(double.infinity, 3),
            painter: _BeamPainter(
              t: widget.active ? Curves.easeInOut.transform(_c.value) : 0,
              color: widget.color,
              active: widget.active,
            ),
          ),
        ),
      ),
    );
  }
}

class _BeamPainter extends CustomPainter {
  _BeamPainter({required this.t, required this.color, required this.active});

  final double t;
  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    if (!active) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = color.withValues(alpha: 0.6),
      );
      return;
    }
    final double w = size.width * 0.35;
    final double x = -w + (size.width + w) * t;
    final Rect r = Rect.fromLTWH(x, 0, w, size.height);
    canvas.drawRect(
      r,
      Paint()
        ..shader = LinearGradient(
          colors: <Color>[
            color.withValues(alpha: 0),
            color,
            color.withValues(alpha: 0),
          ],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_BeamPainter old) =>
      old.t != t || old.color != color || old.active != active;
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        readableSide(context, base: 28),
        32,
        readableSide(context, base: 28),
        150,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Reveal(
            child: RadiusGlyph(
              radiusMetres: 2000,
              color: s.signal,
              sweeping: true,
              size: 150,
            ),
          ),
          const SizedBox(height: 32),
          Reveal(
            delay: const Duration(milliseconds: 120),
            child: Text(
              'Drop a waypoint on the map and choose how close is close enough. '
              '${AppConstants.appName} rings the moment you arrive, even with the app closed '
              'and the phone asleep.',
              textAlign: TextAlign.center,
              style: s.sans(
                15,
                weight: FontWeight.w400,
                color: s.inkMuted,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return RadiusGlyph(
      radiusMetres: 500,
      color: s.inkFaint,
      sweeping: true,
      size: 72,
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            'Could not read\nyour waypoints.',
            textAlign: TextAlign.center,
            style: s.display(34),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: s.mono(11, color: s.inkFaint),
          ),
        ],
      ),
    );
  }
}
