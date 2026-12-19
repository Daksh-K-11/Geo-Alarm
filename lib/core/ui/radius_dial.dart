import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/app_constants.dart';
import '../theme/survey.dart';
import '../utils/distance_utils.dart';

/// A rotary gauge for the trigger radius.
///
/// * Logarithmic scale: 50 m to 20 km on one 270Â° turn, with as much travel
///   between 100 m and 1 km as between 1 km and 10 km.
/// * Detents: a haptic tick every graduation, values snap to sensible steps.
/// * Scroll-safe: the ring only takes a touch that is clearly a turn (a brief
///   rest before moving, or a sideways first move); vertical swipes scroll
///   the page. Turning is relative, so landing on the ring never changes the
///   value. Tapping the readout opens exact entry.
/// * Fully operable by screen readers (increase/decrease actions).
class RadiusDial extends StatefulWidget {
  const RadiusDial({
    required this.value,
    required this.onChanged,
    this.onTapValue,
    super.key,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final VoidCallback? onTapValue;

  static const double _min = AppConstants.minTriggerDistance;
  static const double _max = AppConstants.maxTriggerDistance;

  static double toT(double metres) =>
      (math.log(metres.clamp(_min, _max)) - math.log(_min)) /
      (math.log(_max) - math.log(_min));

  static double fromT(double t) => snap(
        math.exp(
          math.log(_min) + t.clamp(0, 1) * (math.log(_max) - math.log(_min)),
        ),
      );

  /// Rounds to a step that reads naturally at that magnitude.
  static double snap(double m) {
    final double step = m < 200
        ? 5
        : m < 1000
            ? 10
            : m < 3000
                ? 50
                : m < 10000
                    ? 100
                    : 500;
    return ((m / step).round() * step).clamp(_min, _max).toDouble();
  }

  @override
  State<RadiusDial> createState() => _RadiusDialState();
}

class _RadiusDialState extends State<RadiusDial> {
  static const double _sweep = 1.5 * math.pi; // 270Â°
  static const int _ticks = 54;

  bool _dragging = false;
  late double _t = RadiusDial.toT(widget.value);
  int _lastTick = -1;
  double? _lastAngle;

  Offset _centre = Offset.zero;
  double _radius = 0;

  @override
  void didUpdateWidget(RadiusDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging) _t = RadiusDial.toT(widget.value);
  }

  bool _inBand(Offset local) {
    final double d = (local - _centre).distance;
    return d >= _radius * 0.52 && d <= _radius + 22;
  }

  /// Angle of [local] around the dial centre, or null too close to it.
  double? _angleOf(Offset local) {
    final Offset v = local - _centre;
    if (v.distance < 8) return null;
    return math.atan2(v.dy, v.dx);
  }

  /// Turns the dial by how far the finger has travelled around it since the
  /// last event. Relative, not absolute: where the finger lands never changes
  /// the value, only turning does, so a stray touch can't make it jump.
  void _turn(Offset local) {
    final double? angle = _angleOf(local);
    final double? last = _lastAngle;
    _lastAngle = angle ?? last;
    if (angle == null || last == null) return;

    double delta = angle - last;
    // Unwrap across the ±π seam so a small move is a small delta.
    if (delta > math.pi) delta -= 2 * math.pi;
    if (delta < -math.pi) delta += 2 * math.pi;

    final double t = (_t + delta / _sweep).clamp(0.0, 1.0);
    if (t == _t) return;

    final int tick = (t * _ticks).round();
    if (tick != _lastTick) {
      _lastTick = tick;
      HapticFeedback.selectionClick();
    }

    setState(() => _t = t);
    final double next = RadiusDial.fromT(t);
    if (next != widget.value) widget.onChanged(next);
  }

  bool _pageMoving() =>
      Scrollable.maybeOf(context)?.position.isScrollingNotifier.value ?? false;

  void _nudge(int direction) {
    final double t =
        (RadiusDial.toT(widget.value) + direction / _ticks).clamp(0.0, 1.0);
    widget.onChanged(RadiusDial.fromT(t));
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final String label = DistanceUtils.format(widget.value);
    final List<String> parts = label.split(' ');

    return Semantics(
      slider: true,
      label: 'Trigger radius',
      value: label,
      increasedValue: DistanceUtils.format(
        RadiusDial.fromT(
          (RadiusDial.toT(widget.value) + 1 / _ticks).clamp(0, 1),
        ),
      ),
      decreasedValue: DistanceUtils.format(
        RadiusDial.fromT(
          (RadiusDial.toT(widget.value) - 1 / _ticks).clamp(0, 1),
        ),
      ),
      onIncrease: () => _nudge(1),
      onDecrease: () => _nudge(-1),
      child: AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            final double size = box.biggest.shortestSide;
            _centre = Offset(box.maxWidth / 2, box.maxHeight / 2);
            _radius = size / 2 - 16;

            return RawGestureDetector(
              behavior: HitTestBehavior.translucent,
              gestures: <Type, GestureRecognizerFactory>{
                _BandPanRecognizer:
                    GestureRecognizerFactoryWithHandlers<_BandPanRecognizer>(
                  () => _BandPanRecognizer(
                    inBand: _inBand,
                    pageMoving: _pageMoving,
                    onGrab: HapticFeedback.lightImpact,
                  ),
                  (_BandPanRecognizer r) {
                    r
                      ..dragStartBehavior = DragStartBehavior.down
                      ..onStart = (DragStartDetails d) {
                        _lastAngle = _angleOf(d.localPosition);
                        _lastTick = (_t * _ticks).round();
                        setState(() => _dragging = true);
                      }
                      ..onUpdate = (DragUpdateDetails d) {
                        _turn(d.localPosition);
                      }
                      ..onEnd = (_) {
                        setState(() => _dragging = false);
                      }
                      ..onCancel = () {
                        setState(() => _dragging = false);
                      };
                  },
                ),
              },
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Positioned.fill(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        end: _dragging ? _t : RadiusDial.toT(widget.value),
                      ),
                      duration: _dragging ? Duration.zero : Survey.medium,
                      curve: Survey.settle,
                      builder: (BuildContext context, double t, _) =>
                          TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: _dragging ? 1 : 0),
                        duration: Survey.quick,
                        builder: (BuildContext context, double halo, _) =>
                            CustomPaint(
                          painter: _DialPainter(
                            t: t,
                            halo: halo,
                            s: s,
                            ticks: _ticks,
                          ),
                        ),
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: widget.onTapValue,
                    behavior: HitTestBehavior.opaque,
                    child: SizedBox(
                      width: size * 0.5,
                      height: size * 0.42,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          AnimatedSwitcher(
                            duration: Survey.quick,
                            transitionBuilder:
                                (Widget c, Animation<double> a) =>
                                    FadeTransition(opacity: a, child: c),
                            child: FittedBox(
                              key: ValueKey<String>(label),
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: <Widget>[
                                  Text(
                                    parts.first,
                                    style: s.display(size * 0.22),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    parts.length > 1
                                        ? parts[1].toUpperCase()
                                        : '',
                                    style: s.mono(
                                      14,
                                      color: s.signal,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              widget.onTapValue == null
                                  ? 'RADIUS'
                                  : 'TAP TO TYPE',
                              style: s.mono(9.5, color: s.inkFaint),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A pan recogniser that claims the gesture immediately, but only for
/// pointers that land on the dial's ring, so it wins against the page's
/// vertical scroll there and leaves it alone everywhere else.
/// Wins the touch only when it is clearly meant for the dial, so scrolling
/// the editor past the dial never turns it.
///
/// A touch on the ring is held in the gesture arena (not accepted on
/// finger-down) until one of these decides it:
/// * the finger rests for [_grabDelay] before moving: a deliberate grab,
///   confirmed with a haptic tick. Scroll swipes start moving immediately;
/// * the first movement past the touch slop is mostly sideways. The page only
///   scrolls vertically, so sideways motion can only mean "turn";
/// * the first movement is mostly vertical: rejected, the page scrolls.
/// A touch that lands while the page is still moving (catching a fling) is
/// never the dial's.
class _BandPanRecognizer extends PanGestureRecognizer {
  _BandPanRecognizer({
    required this.inBand,
    required this.pageMoving,
    required this.onGrab,
  });

  final bool Function(Offset local) inBand;
  final bool Function() pageMoving;
  final VoidCallback onGrab;

  static const Duration _grabDelay = Duration(milliseconds: 160);

  Timer? _hold;
  Offset? _down;
  bool _decided = false;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      inBand(event.localPosition) &&
      !pageMoving() &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _down = event.position;
    _decided = false;
    _hold?.cancel();
    _hold = Timer(_grabDelay, () => _decide(accept: true, grabbed: true));
  }

  @override
  void handleEvent(PointerEvent event) {
    final Offset? down = _down;
    if (!_decided && down != null && event is PointerMoveEvent) {
      final Offset d = event.position - down;
      if (d.distance > computeHitSlop(event.kind, gestureSettings)) {
        _decide(accept: d.dx.abs() > d.dy.abs());
        if (!_decided) return; // rejected: no further events matter
      }
    }
    super.handleEvent(event);
  }

  void _decide({required bool accept, bool grabbed = false}) {
    _hold?.cancel();
    if (_decided || _down == null) return;
    if (accept) {
      _decided = true;
      if (grabbed) onGrab();
      resolve(GestureDisposition.accepted);
    } else {
      _down = null;
      resolve(GestureDisposition.rejected);
    }
  }

  void _reset() {
    _hold?.cancel();
    _down = null;
    _decided = false;
  }

  @override
  void rejectGesture(int pointer) {
    _reset();
    super.rejectGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _reset();
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.t,
    required this.halo,
    required this.s,
    required this.ticks,
  });

  final double t;
  final double halo;
  final Survey s;
  final int ticks;

  static const double _start = 0.75 * math.pi;
  static const double _sweep = 1.5 * math.pi;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double r = size.shortestSide / 2 - 16;

    // Graduations.
    for (int i = 0; i <= ticks; i++) {
      final double f = i / ticks;
      final double a = _start + f * _sweep;
      final bool major = i % 9 == 0;
      final bool lit = f <= t + 1e-6;
      final Offset dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        c + dir * (r - (major ? 14 : 8)),
        c + dir * r,
        Paint()
          ..strokeWidth = major ? 2 : 1.2
          ..strokeCap = StrokeCap.round
          ..color = lit
              ? s.signal
              : (major ? s.inkMuted : s.inkFaint)
                  .withValues(alpha: major ? 0.8 : 0.55),
      );
    }

    // Scale labels.
    for (final double m in const <double>[100, 1000, 10000]) {
      final double f = RadiusDial.toT(m);
      final double a = _start + f * _sweep;
      final Offset p = c + Offset(math.cos(a), math.sin(a)) * (r - 30);
      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: DistanceUtils.format(m).replaceAll(' ', '').toUpperCase(),
          style: s.mono(9, color: s.inkFaint),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }

    // Track + active arc.
    final double arcR = r + 10;
    final Rect arc = Rect.fromCircle(center: c, radius: arcR);
    canvas.drawArc(
      arc,
      _start,
      _sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = s.hairline,
    );
    if (t > 0) {
      canvas.drawArc(
        arc,
        _start,
        _sweep * t,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = s.signal,
      );
    }

    // Thumb.
    final double a = _start + t * _sweep;
    final Offset knob = c + Offset(math.cos(a), math.sin(a)) * arcR;
    if (halo > 0) {
      canvas.drawCircle(
        knob,
        13 + 12 * halo,
        Paint()..color = s.signal.withValues(alpha: 0.18 * halo),
      );
    }
    canvas.drawCircle(knob, 12, Paint()..color = s.signal);
    canvas.drawCircle(knob, 4, Paint()..color = s.onSignal);
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.t != t || old.halo != halo || old.s != s;
}
