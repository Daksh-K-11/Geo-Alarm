import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../theme/survey.dart';

/// How the topographic field moves.
enum ContourStyle {
  /// Slow, drifting terrain. Used behind ordinary screens.
  drift,

  /// Isolines radiating out from a point, like a beacon. Used while ringing.
  beacon,
}

/// Animated topographic contour lines, the signature surface of the app.
///
/// The field is a smooth sum of sinusoids sampled on a coarse grid and traced
/// with marching squares, so it costs a couple of milliseconds per frame. The
/// drift style is throttled to ~30 fps, it pauses automatically when its route
/// is not visible (TickerMode), and it freezes entirely when the user has
/// asked the system to remove animations.
class ContourBackdrop extends StatefulWidget {
  const ContourBackdrop({
    this.style = ContourStyle.drift,
    this.color,
    this.opacity = 1,
    this.origin = const Alignment(0, -0.2),
    super.key,
  });

  final ContourStyle style;

  /// Line colour; defaults to the palette's contour colour.
  final Color? color;
  final double opacity;

  /// Beacon centre.
  final Alignment origin;

  @override
  State<ContourBackdrop> createState() => _ContourBackdropState();
}

class _ContourBackdropState extends State<ContourBackdrop>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<double> _time = ValueNotifier<double>(0);

  /// Wall-clock seed so the terrain differs between launches.
  final double _seed = (DateTime.now().millisecondsSinceEpoch % 100000) / 997;
  Duration _lastPaint = Duration.zero;
  bool _reduced = false;

  void _onTick(Duration elapsed) {
    final int frameMs = widget.style == ContourStyle.drift ? 33 : 16;
    if ((elapsed - _lastPaint).inMilliseconds < frameMs) return;
    _lastPaint = elapsed;
    _time.value = elapsed.inMicroseconds / 1e6;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _ContourPainter(
            time: _time,
            seed: _seed,
            style: widget.style,
            color: (widget.color ?? s.contour)
                .withValues(alpha: widget.opacity.clamp(0, 1)),
            origin: widget.origin,
          ),
        ),
      ),
    );
  }
}

class _ContourPainter extends CustomPainter {
  _ContourPainter({
    required this.time,
    required this.seed,
    required this.style,
    required this.color,
    required this.origin,
  }) : super(repaint: time);

  final ValueNotifier<double> time;
  final double seed;
  final ContourStyle style;
  final Color color;
  final Alignment origin;

  static const double _cell = 14;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final double t = time.value + seed;

    final int cols = (size.width / _cell).ceil() + 1;
    final int rows = (size.height / _cell).ceil() + 1;
    final int stride = cols + 1;
    final Float32List field = Float32List(stride * (rows + 1));

    final Offset centre = origin.alongSize(size);

    for (int j = 0; j <= rows; j++) {
      final double y = j * _cell;
      for (int i = 0; i <= cols; i++) {
        final double x = i * _cell;
        field[j * stride + i] = style == ContourStyle.drift
            ? _drift(x, y, t)
            : _beacon(x - centre.dx, y - centre.dy, x, y, t);
      }
    }

    final List<double> levels = style == ContourStyle.drift
        ? <double>[for (double l = -2.85; l <= 2.9; l += 0.38) l]
        : const <double>[-0.55, 0, 0.55];

    final Path minor = Path();
    final Path major = Path();
    for (int k = 0; k < levels.length; k++) {
      _trace(
        field,
        cols,
        rows,
        stride,
        levels[k],
        style == ContourStyle.drift && k % 4 == 0 ? major : minor,
      );
    }

    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true
      ..color = color;

    if (style == ContourStyle.beacon) {
      // Fade the rings out with distance from the beacon.
      paint
        ..strokeWidth = 1.6
        ..shader = RadialGradient(
          center: origin,
          radius: 0.95,
          colors: <Color>[color, color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size);
      canvas.drawPath(minor, paint);
      return;
    }

    canvas.drawPath(minor, paint..strokeWidth = 0.9);
    canvas.drawPath(
      major,
      paint
        ..strokeWidth = 1.5
        ..color = color.withValues(alpha: (color.a * 1.6).clamp(0, 1)),
    );
  }

  /// Gently rolling terrain.
  static double _drift(double x, double y, double t) {
    final double u = x / 170;
    final double v = y / 170;
    final double du = u - 1.8;
    final double dv = v - 2.6;
    return math.sin(u * 1.25 + t * 0.10) +
        math.cos(v * 1.05 - t * 0.08) +
        0.8 * math.sin(u * 0.7 - v * 1.15 + t * 0.06) +
        0.5 * math.cos(math.sqrt(du * du + dv * dv) * 1.7 - t * 0.12);
  }

  /// Concentric, slightly wobbling rings travelling outwards.
  static double _beacon(double dx, double dy, double x, double y, double t) {
    final double r = math.sqrt(dx * dx + dy * dy);
    return math.sin(r / 26 - t * 2.6) +
        0.32 * math.sin(x / 85 + t * 0.7) * math.cos(y / 105 - t * 0.5);
  }

  /// Marching squares for one iso-level, appended to [path].
  static void _trace(
    Float32List f,
    int cols,
    int rows,
    int stride,
    double level,
    Path path,
  ) {
    for (int j = 0; j < rows; j++) {
      final double y0 = j * _cell;
      final double y1 = y0 + _cell;
      for (int i = 0; i < cols; i++) {
        final double a = f[j * stride + i]; // top-left
        final double b = f[j * stride + i + 1]; // top-right
        final double c = f[(j + 1) * stride + i + 1]; // bottom-right
        final double d = f[(j + 1) * stride + i]; // bottom-left

        final int index = (a >= level ? 8 : 0) |
            (b >= level ? 4 : 0) |
            (c >= level ? 2 : 0) |
            (d >= level ? 1 : 0);
        if (index == 0 || index == 15) continue;

        final double x0 = i * _cell;
        final double x1 = x0 + _cell;

        double lerp(double p, double q) {
          final double denom = q - p;
          return denom.abs() < 1e-9 ? 0.5 : (level - p) / denom;
        }

        Offset top() => Offset(x0 + _cell * lerp(a, b), y0);
        Offset right() => Offset(x1, y0 + _cell * lerp(b, c));
        Offset bottom() => Offset(x0 + _cell * lerp(d, c), y1);
        Offset left() => Offset(x0, y0 + _cell * lerp(a, d));

        void seg(Offset p, Offset q) {
          path
            ..moveTo(p.dx, p.dy)
            ..lineTo(q.dx, q.dy);
        }

        switch (index) {
          case 1:
          case 14:
            seg(left(), bottom());
          case 2:
          case 13:
            seg(bottom(), right());
          case 3:
          case 12:
            seg(left(), right());
          case 4:
          case 11:
            seg(top(), right());
          case 5:
            seg(top(), right());
            seg(left(), bottom());
          case 6:
          case 9:
            seg(top(), bottom());
          case 7:
          case 8:
            seg(top(), left());
          case 10:
            seg(top(), left());
            seg(bottom(), right());
        }
      }
    }
  }

  @override
  bool shouldRepaint(_ContourPainter old) =>
      old.color != color ||
      old.style != style ||
      old.origin != origin ||
      old.seed != seed;
}
