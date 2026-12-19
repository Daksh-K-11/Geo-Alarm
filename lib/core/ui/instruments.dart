import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../theme/survey.dart';

/// A compass-rose glyph whose fence ring is drawn to (log) scale for the
/// alarm's radius. While [sweeping], a radar beam rotates around it.
class RadiusGlyph extends StatefulWidget {
  const RadiusGlyph({
    required this.radiusMetres,
    required this.color,
    this.sweeping = false,
    this.size = 64,
    super.key,
  });

  final double radiusMetres;
  final Color color;
  final bool sweeping;
  final double size;

  @override
  State<RadiusGlyph> createState() => _RadiusGlyphState();
}

class _RadiusGlyphState extends State<RadiusGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(RadiusGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final bool run =
        widget.sweeping && !MediaQuery.disableAnimationsOf(context);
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
    final Survey s = Survey.of(context);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (BuildContext context, _) => CustomPaint(
            painter: _GlyphPainter(
              fraction: _fraction(widget.radiusMetres),
              color: widget.color,
              hairline: s.hairline,
              ink: s.ink,
              sweep: widget.sweeping ? _c.value : null,
            ),
          ),
        ),
      ),
    );
  }

  static double _fraction(double metres) {
    const double lo = AppConstants.minTriggerDistance;
    const double hi = AppConstants.maxTriggerDistance;
    final double f = (math.log(metres.clamp(lo, hi)) - math.log(lo)) /
        (math.log(hi) - math.log(lo));
    return 0.32 + 0.6 * f;
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter({
    required this.fraction,
    required this.color,
    required this.hairline,
    required this.ink,
    required this.sweep,
  });

  final double fraction;
  final Color color;
  final Color hairline;
  final Color ink;
  final double? sweep;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double r = size.width / 2;

    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = hairline;

    canvas.drawCircle(c, r - 0.5, line);
    canvas.drawCircle(c, r * 0.62, line);

    // Cardinal ticks.
    for (int i = 0; i < 4; i++) {
      final double a = i * math.pi / 2;
      final Offset dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + dir * (r - 6), c + dir * (r - 1), line);
    }

    if (sweep != null) {
      final double start = sweep! * 2 * math.pi;
      final Rect rect = Rect.fromCircle(center: c, radius: r - 1);
      canvas.drawArc(
        rect,
        start - 1.1,
        1.1,
        true,
        Paint()
          ..shader = SweepGradient(
            startAngle: start - 1.1,
            endAngle: start,
            colors: <Color>[
              color.withValues(alpha: 0),
              color.withValues(alpha: 0.32),
            ],
            transform: const GradientRotation(0),
          ).createShader(rect),
      );
      canvas.drawLine(
        c,
        c + Offset(math.cos(start), math.sin(start)) * (r - 1),
        Paint()
          ..color = color.withValues(alpha: 0.7)
          ..strokeWidth = 1.2,
      );
    }

    // The fence, to scale.
    final double fence = r * fraction;
    canvas.drawCircle(
      c,
      fence,
      Paint()..color = color.withValues(alpha: 0.12),
    );
    canvas.drawCircle(
      c,
      fence,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = color,
    );

    // The waypoint.
    canvas.drawCircle(c, 3.2, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.sweep != sweep ||
      old.fraction != fraction ||
      old.color != color ||
      old.hairline != hairline;
}

/// Draws a vibration pattern (`[wait, buzz, wait, buzz, ...]` in ms) as the
/// rhythm it actually is, so users can *see* the difference between presets.
class PatternBars extends StatelessWidget {
  const PatternBars({
    required this.pattern,
    required this.color,
    this.height = 18,
    super.key,
  });

  final List<int> pattern;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _PatternPainter(pattern, color)),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  _PatternPainter(this.pattern, this.color);

  final List<int> pattern;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double mid = size.height / 2;
    final Paint base = Paint()
      ..color = color.withValues(alpha: 0.28)
      ..strokeWidth = 1;

    if (pattern.isEmpty) {
      for (double x = 0; x < size.width; x += 6) {
        canvas.drawLine(Offset(x, mid), Offset(x + 3, mid), base);
      }
      return;
    }

    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), base);
    final int total = pattern.fold<int>(0, (int a, int b) => a + b);
    if (total <= 0) return;

    final Paint bar = Paint()..color = color;
    double x = 0;
    for (int i = 0; i < pattern.length; i++) {
      final double w = size.width * pattern[i] / total;
      if (i.isOdd && w > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, 0, math.max(w, 2.5), size.height),
            const Radius.circular(3),
          ),
          bar,
        );
      }
      x += w;
    }
  }

  @override
  bool shouldRepaint(_PatternPainter old) =>
      old.color != color || !_same(old.pattern, pattern);

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Four bars that dance while a tone is previewing; still otherwise.
class Equalizer extends StatefulWidget {
  const Equalizer({
    required this.playing,
    required this.color,
    this.size = 18,
    super.key,
  });

  final bool playing;
  final Color color;
  final double size;

  @override
  State<Equalizer> createState() => _EqualizerState();
}

class _EqualizerState extends State<Equalizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(Equalizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final bool run = widget.playing && !MediaQuery.disableAnimationsOf(context);
    if (run && !_c.isAnimating) _c.repeat();
    if (!run && _c.isAnimating) {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (BuildContext context, _) => Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (int i = 0; i < 4; i++)
                Container(
                  width: widget.size / 6,
                  height: widget.size *
                      (widget.playing
                          ? 0.25 +
                              0.75 *
                                  (0.5 +
                                      0.5 *
                                          math.sin(
                                            _c.value *
                                                    2 *
                                                    math.pi *
                                                    (1 + i * 0.37) +
                                                i * 1.7,
                                          ))
                          : <double>[0.35, 0.7, 0.5, 0.85][i]),
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
