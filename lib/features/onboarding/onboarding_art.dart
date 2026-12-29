import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme/survey.dart';

/// Looping illustrations for the introduction. Each is a painter over a
/// 0..1 loop phase [t]; [OnboardingArt] drives it (and freezes it on a
/// pleasing frame when the system asks for reduced motion).
enum OnboardingScene { wake, remind, arrive, notified, onDevice, ready }

class OnboardingArt extends StatefulWidget {
  const OnboardingArt({required this.scene, super.key});

  final OnboardingScene scene;

  @override
  State<OnboardingArt> createState() => _OnboardingArtState();
}

class _OnboardingArtState extends State<OnboardingArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _loop
        ..stop()
        ..value = 0.86;
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return RepaintBoundary(
      child: AspectRatio(
        aspectRatio: 1,
        child: AnimatedBuilder(
          animation: _loop,
          builder: (BuildContext context, _) => CustomPaint(
            painter: switch (widget.scene) {
              OnboardingScene.wake => _WakePainter(_loop.value, s),
              OnboardingScene.remind => _RemindPainter(_loop.value, s),
              OnboardingScene.arrive => _ArrivePainter(_loop.value, s),
              OnboardingScene.notified => _NotifiedPainter(_loop.value, s),
              OnboardingScene.onDevice => _OnDevicePainter(_loop.value, s),
              OnboardingScene.ready => _ReadyPainter(_loop.value, s),
            },
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ helpers --

Paint _stroke(Color c, double w) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..isAntiAlias = true;

Paint _fill(Color c) => Paint()
  ..color = c
  ..isAntiAlias = true;

double _ease(double x) => Curves.easeInOutCubic.transform(x.clamp(0.0, 1.0));

/// 0 outside [a, b], rising then falling inside it.
double _window(double t, double a, double b) {
  if (t < a || t > b) return 0;
  return math.sin((t - a) / (b - a) * math.pi);
}

/// Soft terrain behind every scene: a few wobbly contour rings.
void _contours(
  Canvas c,
  Size size,
  Survey s, {
  Offset? centre,
  double drift = 0,
}) {
  final Offset o = centre ?? size.center(Offset.zero);
  final double u = size.shortestSide;
  for (int i = 1; i <= 5; i++) {
    final Path p = Path();
    final double base = u * (0.12 + i * 0.085);
    for (int k = 0; k <= 72; k++) {
      final double a = k / 72 * 2 * math.pi;
      final double r = base *
          (1 +
              0.05 * math.sin(2 * a + i + drift * 2 * math.pi) +
              0.03 * math.sin(3 * a - i * 0.7));
      final Offset q = o + Offset(math.cos(a) * r, math.sin(a) * r);
      k == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
    }
    c.drawPath(p, _stroke(s.contour.withValues(alpha: 0.9 - i * 0.12), 1.2));
  }
}

/// Ink dot with a ground-coloured halo, as on the map pin.
void _traveller(Canvas c, Offset at, double r, Survey s) {
  c.drawCircle(at, r * 1.55, _fill(s.ground));
  c.drawCircle(at, r, _fill(s.ink));
}

void _pulses(Canvas c, Offset o, double r, double t, Color color) {
  for (int i = 0; i < 3; i++) {
    final double p = (t + i / 3) % 1;
    c.drawCircle(
      o,
      r * (1 + p * 1.1),
      _stroke(color.withValues(alpha: (1 - p) * 0.55), 2),
    );
  }
}

// -------------------------------------------------------------------- scenes --

/// 1. A night's sleep as a wave. The dot rides it from the moon to the last
///    light moment, where the sun comes up and rings.
class _WakePainter extends CustomPainter {
  _WakePainter(this.t, this.s);
  final double t;
  final Survey s;

  @override
  void paint(Canvas c, Size size) {
    final double u = size.shortestSide;
    final Offset o = size.center(Offset.zero);
    _contours(c, size, s, drift: t * 0.5);

    // Deep dips early in the night, shallow ones towards morning.
    Offset wave(double x) => Offset(
          o.dx + u * (x - 0.5) * 0.92,
          o.dy +
              u *
                  (0.12 +
                      0.13 * (1 - x) -
                      0.13 * (1 - 0.45 * x) * math.cos(x * 5.2 * math.pi)),
        );
    const double top = 4 / 5.2; // The last crest.
    final Path line = Path()..moveTo(wave(0).dx, wave(0).dy);
    for (int i = 1; i <= 120; i++) {
      final Offset p = wave(i / 120);
      line.lineTo(p.dx, p.dy);
    }

    final double travel = _ease(t / 0.6);
    final double rise = _ease((t - 0.45) / 0.25);

    // The sun, hidden behind the wave until it rises.
    final double r = u * 0.13;
    final Offset crest = wave(top);
    final Offset sun = crest + Offset(0, r * 1.1 - rise * r * 1.75);
    final Path sky = Path.from(line)
      ..lineTo(o.dx + u, wave(1).dy)
      ..lineTo(o.dx + u, o.dy - u)
      ..lineTo(o.dx - u, o.dy - u)
      ..lineTo(o.dx - u, wave(0).dy)
      ..close();
    c.save();
    c.clipPath(sky);
    if (t > 0.6) _pulses(c, sun, r * 1.15, (t - 0.6) / 0.4, s.signal);
    c.drawCircle(sun, r, _fill(s.signal));
    c.restore();

    // The moon fades as morning comes.
    final Offset moon = o + Offset(-u * 0.27, -u * 0.25);
    final Path crescent = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: moon, radius: u * 0.085)),
      Path()
        ..addOval(
          Rect.fromCircle(
            center: moon + Offset(u * 0.042, -u * 0.026),
            radius: u * 0.075,
          ),
        ),
    );
    final Color night = s.ink.withValues(alpha: 1 - 0.55 * rise);
    c.drawPath(crescent, _fill(night));
    for (final (double x, double y, double d)
        in const <(double, double, double)>[
      (-0.09, -0.33, 0.009),
      (-0.02, -0.21, 0.006),
      (-0.39, -0.12, 0.007),
    ]) {
      c.drawCircle(o + Offset(u * x, u * y), u * d, _fill(night));
    }

    c.drawPath(line, _stroke(s.ink, u * 0.018));
    _traveller(c, wave(travel * top), u * 0.032, s);
  }

  @override
  bool shouldRepaint(_WakePainter old) => old.t != t || old.s != s;
}

/// 2. A clock wearing headphones: the hand reaches the hour, only the
///    earpieces ring, and the reminder is ticked off.
class _RemindPainter extends CustomPainter {
  _RemindPainter(this.t, this.s);
  final double t;
  final Survey s;

  @override
  void paint(Canvas c, Size size) {
    final double u = size.shortestSide;
    final Offset o = size.center(Offset(0, u * 0.03));
    _contours(c, size, s, centre: o, drift: t * 0.5);
    final double r = u * 0.22;
    final double turn = _ease(t / 0.5);
    final bool rings = t > 0.5;

    // Headband and earpieces.
    final double band = r * 1.28;
    c.drawArc(
      Rect.fromCircle(center: o, radius: band),
      math.pi * 1.0,
      math.pi,
      false,
      _stroke(s.ink, u * 0.028),
    );
    for (final double side in <double>[-1, 1]) {
      final Offset ear = o + Offset(side * band, u * 0.03);
      if (rings) {
        for (int i = 0; i < 3; i++) {
          final double p = ((t - 0.5) / 0.5 * 1.5 + i / 3) % 1;
          c.drawArc(
            Rect.fromCircle(center: ear, radius: u * (0.06 + 0.10 * p)),
            side > 0 ? -math.pi * 0.28 : math.pi * 0.72,
            math.pi * 0.56,
            false,
            _stroke(s.signal.withValues(alpha: (1 - p) * 0.8), u * 0.012),
          );
        }
      }
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: ear, width: u * 0.075, height: u * 0.17),
          Radius.circular(u * 0.036),
        ),
        _fill(s.signal),
      );
    }

    // The clock.
    c.drawCircle(o, r, _fill(s.surface));
    c.drawCircle(o, r, _stroke(s.ink, u * 0.018));
    for (int i = 0; i < 12; i++) {
      final double a = i / 12 * 2 * math.pi;
      c.drawLine(
        o + Offset.fromDirection(a, r * (i % 3 == 0 ? 0.74 : 0.80)),
        o + Offset.fromDirection(a, r * 0.86),
        _stroke(i % 3 == 0 ? s.ink : s.inkFaint, u * 0.009),
      );
    }
    // Twenty to three, turning to three.
    final double left = (1 - turn) / 3;
    final double hour = -math.pi / 2 + (3 - left) / 12 * 2 * math.pi;
    final double minute = -math.pi / 2 - left * 2 * math.pi;
    c.drawLine(
      o,
      o + Offset.fromDirection(hour, r * 0.45),
      _stroke(s.ink, u * 0.02),
    );
    c.drawLine(
      o,
      o + Offset.fromDirection(minute, r * 0.66),
      _stroke(s.signal, u * 0.014),
    );
    c.drawCircle(o, u * 0.016, _fill(s.ink));

    // The reminder, ticked once it has rung.
    final RRect card = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: o + Offset(0, u * 0.35),
        width: u * 0.42,
        height: u * 0.12,
      ),
      Radius.circular(u * 0.035),
    );
    c.drawRRect(card, _fill(s.surface));
    c.drawRRect(card, _stroke(s.ink, u * 0.012));
    final Offset box = Offset(card.left + u * 0.065, card.center.dy);
    final double tick = _ease((t - 0.62) / 0.12);
    c.drawCircle(box, u * 0.028, _stroke(s.inkMuted, u * 0.009));
    if (tick > 0) {
      c.drawCircle(box, u * 0.033 * tick, _fill(s.signal));
      if (tick > 0.6) {
        c.drawPath(
          Path()
            ..moveTo(box.dx - u * 0.013, box.dy + u * 0.001)
            ..lineTo(box.dx - u * 0.003, box.dy + u * 0.011)
            ..lineTo(box.dx + u * 0.014, box.dy - u * 0.010),
          _stroke(s.onSignal, u * 0.008),
        );
      }
    }
    for (final (double y, double w) in const <(double, double)>[
      (-0.018, 0.24),
      (0.020, 0.15),
    ]) {
      final Offset from = box + Offset(u * 0.06, u * y);
      c.drawLine(
        from,
        from + Offset(u * w, 0),
        _stroke(y < 0 ? s.ink : s.inkFaint, u * 0.012),
      );
    }
  }

  @override
  bool shouldRepaint(_RemindPainter old) => old.t != t || old.s != s;
}

/// 3. A dot travels a route into the destination ring, which starts ringing.
class _ArrivePainter extends CustomPainter {
  _ArrivePainter(this.t, this.s);
  final double t;
  final Survey s;

  @override
  void paint(Canvas c, Size size) {
    final double u = size.shortestSide;
    final Offset dest = Offset(size.width * 0.64, size.height * 0.38);
    _contours(c, size, s, centre: dest, drift: t);

    final Path route = Path()
      ..moveTo(size.width * 0.14, size.height * 0.88)
      ..cubicTo(
        size.width * 0.20,
        size.height * 0.52,
        size.width * 0.52,
        size.height * 0.74,
        size.width * 0.55,
        size.height * 0.50,
      )
      ..quadraticBezierTo(
        size.width * 0.57,
        size.height * 0.43,
        dest.dx,
        dest.dy,
      );
    final ui.PathMetric m = route.computeMetrics().first;
    for (double d = 0; d < m.length; d += u * 0.04) {
      c.drawPath(
        m.extractPath(d, d + u * 0.018),
        _stroke(s.inkMuted.withValues(alpha: 0.7), u * 0.012),
      );
    }

    final double ringR = u * 0.15;
    final double travel = _ease(t / 0.62);
    final bool arrived = t > 0.55;
    // The geofence: tinted disc + ring, lighting up on arrival.
    final double glow = arrived ? _window(t, 0.55, 1.0) : 0;
    c.drawCircle(
      dest,
      ringR,
      _fill(s.signal.withValues(alpha: 0.10 + 0.14 * glow)),
    );
    c.drawCircle(dest, ringR, _stroke(s.signal, u * 0.022));
    if (arrived) _pulses(c, dest, ringR, (t - 0.55) / 0.45, s.signal);

    final ui.Tangent? at = m.getTangentForOffset(m.length * travel);
    if (at != null) _traveller(c, at.position, u * 0.032, s);
  }

  @override
  bool shouldRepaint(_ArrivePainter old) => old.t != t || old.s != s;
}

/// 4. Another app's notification drops in; the words that count light up, and
///    the alarm below rings.
class _NotifiedPainter extends CustomPainter {
  _NotifiedPainter(this.t, this.s);
  final double t;
  final Survey s;

  @override
  void paint(Canvas c, Size size) {
    final double u = size.shortestSide;
    final Offset o = size.center(Offset.zero);
    _contours(c, size, s, drift: t * 0.5);
    final double drop = _ease(t / 0.28);
    final double found = _ease((t - 0.32) / 0.12);
    final double run = _ease((t - 0.44) / 0.14);
    final bool rings = t > 0.58;

    // The bell of an alarm clock, below.
    final Offset clock = o + Offset(0, u * 0.21);
    final double r = u * 0.135;
    if (rings) _pulses(c, clock, r * 1.15, (t - 0.58) / 0.42, s.signal);
    final double shake =
        rings ? math.sin(t * 90) * 0.07 * _window(t, 0.58, 1) : 0;
    c.save();
    c.translate(clock.dx, clock.dy);
    c.rotate(shake);
    for (final double side in <double>[-1, 1]) {
      c.drawArc(
        Rect.fromCircle(
          center: Offset(side * r * 0.72, -r * 0.86),
          radius: r * 0.36,
        ),
        side > 0 ? -math.pi * 0.80 : -math.pi * 1.20,
        math.pi,
        true,
        _fill(rings ? s.signal : s.ink),
      );
      c.drawLine(
        Offset(side * r * 0.62, r * 0.78),
        Offset(side * r * 0.86, r * 1.12),
        _stroke(s.ink, u * 0.02),
      );
    }
    c.drawCircle(Offset.zero, r, _fill(rings ? s.signal : s.surface));
    c.drawCircle(Offset.zero, r, _stroke(s.ink, u * 0.018));
    final Color hands = rings ? s.onSignal : s.ink;
    c.drawLine(Offset.zero, Offset(0, -r * 0.62), _stroke(hands, u * 0.016));
    c.drawLine(
      Offset.zero,
      Offset(r * 0.42, r * 0.18),
      _stroke(hands, u * 0.016),
    );
    c.restore();

    // From the message to the clock.
    final double top = o.dy - u * 0.075;
    final double end = clock.dy - r * 1.42;
    for (double y = top; y < top + (end - top) * run; y += u * 0.032) {
      c.drawLine(
        Offset(o.dx, y),
        Offset(o.dx, y + u * 0.012),
        _stroke(s.signal, u * 0.012),
      );
    }

    // The notification.
    final RRect card = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: o + Offset(0, -u * 0.20 - u * 0.16 * (1 - drop)),
        width: u * 0.68,
        height: u * 0.21,
      ),
      Radius.circular(u * 0.05),
    );
    final double seen = drop.clamp(0.0, 1.0);
    c.drawRRect(card, _fill(s.surface.withValues(alpha: seen)));
    c.drawRRect(card, _stroke(s.ink.withValues(alpha: seen), u * 0.014));
    final Rect icon = Rect.fromLTWH(
      card.left + u * 0.035,
      card.center.dy - u * 0.055,
      u * 0.11,
      u * 0.11,
    );
    c.drawRRect(
      RRect.fromRectAndRadius(icon, Radius.circular(u * 0.03)),
      _fill(s.ink.withValues(alpha: seen)),
    );
    // A speech bubble on the icon.
    final Offset b = icon.center;
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: b - Offset(0, u * 0.006),
          width: u * 0.058,
          height: u * 0.042,
        ),
        Radius.circular(u * 0.012),
      ),
      _fill(s.ground.withValues(alpha: seen)),
    );
    c.drawPath(
      Path()
        ..moveTo(b.dx - u * 0.016, b.dy + u * 0.010)
        ..lineTo(b.dx - u * 0.016, b.dy + u * 0.030)
        ..lineTo(b.dx + u * 0.006, b.dy + u * 0.010)
        ..close(),
      _fill(s.ground.withValues(alpha: seen)),
    );
    final double x = icon.right + u * 0.04;
    void words(double y, double from, double w, Color color) => c.drawLine(
          Offset(x + u * from, card.center.dy + u * y),
          Offset(x + u * (from + w), card.center.dy + u * y),
          _stroke(color.withValues(alpha: color.a * seen), u * 0.02),
        );
    words(-0.045, 0, 0.20, s.ink);
    words(0.002, 0, 0.13, s.inkFaint);
    words(0.002, 0.18, 0.21, Color.lerp(s.inkFaint, s.signal, found)!);
    words(0.047, 0, 0.30, s.inkFaint);
  }

  @override
  bool shouldRepaint(_NotifiedPainter old) => old.t != t || old.s != s;
}

/// 5. Location pings inside the phone; a dashed boundary keeps it there and
///    the cloud above is crossed out.
class _OnDevicePainter extends CustomPainter {
  _OnDevicePainter(this.t, this.s);
  final double t;
  final Survey s;

  @override
  void paint(Canvas c, Size size) {
    final double u = size.shortestSide;
    final Offset o = size.center(Offset(0, u * 0.06));
    _contours(c, size, s, drift: t * 0.5);

    // Boundary: a slowly turning dashed circle around the phone.
    final double br = u * 0.36;
    const int dashes = 36;
    for (int i = 0; i < dashes; i++) {
      final double a = i / dashes * 2 * math.pi + t * 2 * math.pi / 6;
      c.drawArc(
        Rect.fromCircle(center: o, radius: br),
        a,
        2 * math.pi / dashes * 0.5,
        false,
        _stroke(s.signal.withValues(alpha: 0.65), u * 0.012),
      );
    }

    // Phone.
    final RRect body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: o, width: u * 0.30, height: u * 0.52),
      Radius.circular(u * 0.05),
    );
    c.drawRRect(body, _fill(s.surface));
    c.drawRRect(body, _stroke(s.ink, u * 0.016));
    final RRect screen = body.deflate(u * 0.022);
    c.save();
    c.clipRRect(screen);
    c.drawRRect(screen, _fill(s.raised));
    final Offset pin = screen.center;
    _pulses(c, pin, u * 0.05, t, s.signal);
    c.restore();
    _traveller(c, pin, u * 0.026, s);

    // Lock badge.
    final Offset badge = Offset(body.right - u * 0.01, body.bottom - u * 0.06);
    c.drawCircle(badge, u * 0.065, _fill(s.signal));
    final double k = u * 0.022;
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: badge + Offset(0, k * 0.45),
          width: k * 2.0,
          height: k * 1.5,
        ),
        Radius.circular(k * 0.25),
      ),
      _fill(s.onSignal),
    );
    c.drawArc(
      Rect.fromCenter(
        center: badge - Offset(0, k * 0.35),
        width: k * 1.3,
        height: k * 1.5,
      ),
      math.pi,
      math.pi,
      false,
      _stroke(s.onSignal, k * 0.38),
    );

    // Crossed-out cloud above: nothing goes up.
    final Offset cloud = Offset(o.dx, o.dy - u * 0.42);
    final double cr = u * 0.045;
    final Path cl = Path()
      ..addOval(
        Rect.fromCircle(center: cloud + Offset(-cr, cr * 0.3), radius: cr),
      )
      ..addOval(
        Rect.fromCircle(
          center: cloud + Offset(0, -cr * 0.25),
          radius: cr * 1.25,
        ),
      )
      ..addOval(
        Rect.fromCircle(
          center: cloud + Offset(cr * 1.1, cr * 0.35),
          radius: cr * 0.9,
        ),
      );
    c.drawPath(cl, _fill(s.inkFaint.withValues(alpha: 0.35)));
    c.drawLine(
      cloud + Offset(-cr * 2.2, cr * 1.6),
      cloud + Offset(cr * 2.2, -cr * 1.6),
      _stroke(s.signal, u * 0.014),
    );
  }

  @override
  bool shouldRepaint(_OnDevicePainter old) => old.t != t || old.s != s;
}

/// 6. The app's mark playing out: the point crosses into the ring.
class _ReadyPainter extends CustomPainter {
  _ReadyPainter(this.t, this.s);
  final double t;
  final Survey s;

  @override
  void paint(Canvas c, Size size) {
    final double u = size.shortestSide;
    final Offset o = size.center(Offset.zero);
    _contours(c, size, s, drift: t * 0.5);
    final double r = u * 0.22;
    const double gap = 34 * math.pi / 180;
    const double at = 135 * math.pi / 180;

    // The point glides in from outside and settles on the ring.
    final double inT = _ease(t / 0.45);
    final Offset rest = o + Offset.fromDirection(at, r);
    final Offset from = o + Offset.fromDirection(at, r * 2.0);
    final Offset dot = Offset.lerp(from, rest, inT)!;

    // The ring closes its gap as the point arrives.
    final double g = gap * inT;
    c.drawArc(
      Rect.fromCircle(center: o, radius: r),
      at + g,
      2 * math.pi - 2 * g,
      false,
      Paint()
        ..color = s.signal
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.085
        ..strokeCap = StrokeCap.butt
        ..isAntiAlias = true,
    );
    if (t > 0.45) _pulses(c, o, r * 1.2, (t - 0.45) / 0.55, s.signal);
    c.drawCircle(dot, u * 0.085, _fill(s.ink));
  }

  @override
  bool shouldRepaint(_ReadyPainter old) => old.t != t || old.s != s;
}
