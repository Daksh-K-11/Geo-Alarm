import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme/survey.dart';

/// Looping illustrations for the introduction. Each is a painter over a
/// 0..1 loop phase [t]; [OnboardingArt] drives it (and freezes it on a
/// pleasing frame when the system asks for reduced motion).
enum OnboardingScene { arrive, onDevice, offline, ready }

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
              OnboardingScene.arrive => _ArrivePainter(_loop.value, s),
              OnboardingScene.onDevice => _OnDevicePainter(_loop.value, s),
              OnboardingScene.offline => _OfflinePainter(_loop.value, s),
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

/// 1. A dot travels a route into the destination ring, which starts ringing.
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

/// 2. Location pings inside the phone; a dashed boundary keeps it there and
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

/// 3. A satellite signals straight to the pin; Wi-Fi is crossed out.
class _OfflinePainter extends CustomPainter {
  _OfflinePainter(this.t, this.s);
  final double t;
  final Survey s;

  @override
  void paint(Canvas c, Size size) {
    final double u = size.shortestSide;
    final Offset ground = Offset(size.width / 2, size.height * 0.74);
    _contours(c, size, s, centre: ground, drift: t * 0.5);

    // Orbit and satellite.
    final Rect orbit = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.30),
      width: u * 0.82,
      height: u * 0.36,
    );
    c.drawArc(
      orbit,
      math.pi * 1.05,
      math.pi * 0.9,
      false,
      _stroke(s.inkFaint.withValues(alpha: 0.6), u * 0.008),
    );
    final double a =
        math.pi * (1.15 + 0.7 * (0.5 - 0.5 * math.cos(t * 2 * math.pi)));
    final Offset sat = orbit.center +
        Offset(math.cos(a) * orbit.width / 2, math.sin(a) * orbit.height / 2);
    c.save();
    c.translate(sat.dx, sat.dy);
    c.rotate(0.5);
    final double w = u * 0.045;
    c.drawRect(
      Rect.fromCenter(center: Offset.zero, width: w, height: w),
      _fill(s.ink),
    );
    for (final double side in <double>[-1, 1]) {
      c.drawRect(
        Rect.fromCenter(
          center: Offset(side * w * 1.35, 0),
          width: w * 1.3,
          height: w * 0.55,
        ),
        _fill(s.signal),
      );
    }
    c.restore();

    // Signal waves travelling down to the pin.
    for (int i = 0; i < 3; i++) {
      final double p = (t * 1.5 + i / 3) % 1;
      final Offset at = Offset.lerp(sat, ground, p)!;
      c.drawArc(
        Rect.fromCircle(center: at, radius: u * 0.05),
        math.pi * 0.15,
        math.pi * 0.7,
        false,
        _stroke(s.signal.withValues(alpha: (1 - p) * 0.9), u * 0.012),
      );
    }

    // The pin on the ground.
    c.drawOval(
      Rect.fromCenter(
        center: ground + Offset(0, u * 0.03),
        width: u * 0.16,
        height: u * 0.05,
      ),
      _fill(s.ink.withValues(alpha: 0.12)),
    );
    final double pr = u * 0.07;
    final Offset head = ground - Offset(0, pr * 1.4);
    final Path pin = Path()
      ..addArc(
        Rect.fromCircle(center: head, radius: pr),
        math.pi * 0.80,
        math.pi * 1.40,
      )
      ..lineTo(ground.dx, ground.dy)
      ..close();
    c.drawPath(pin, _fill(s.signal));
    c.drawCircle(head, pr * 0.38, _fill(s.ground));

    // Wi-Fi, crossed out: no internet needed.
    final Offset wifi = Offset(size.width * 0.80, size.height * 0.62);
    for (int i = 1; i <= 3; i++) {
      c.drawArc(
        Rect.fromCircle(center: wifi, radius: u * 0.022 * i),
        -math.pi * 0.75,
        math.pi * 0.5,
        false,
        _stroke(s.inkFaint, u * 0.01),
      );
    }
    c.drawCircle(wifi, u * 0.007, _fill(s.inkFaint));
    c.drawLine(
      wifi + Offset(-u * 0.06, -u * 0.075),
      wifi + Offset(u * 0.06, u * 0.01),
      _stroke(s.signal, u * 0.012),
    );
  }

  @override
  bool shouldRepaint(_OfflinePainter old) => old.t != t || old.s != s;
}

/// 4. The app's mark playing out: the point crosses into the ring.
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
