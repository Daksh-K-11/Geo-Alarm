import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/survey.dart';

/// Press and hold to confirm. A ring fills around the button; letting go
/// early rewinds it. Prevents an alarm from being stopped by a pocket or a
/// stray palm, while a deliberate hold takes under a second.
///
/// Screen-reader users get a normal single action (double-tap) instead,
/// because a timed hold is hard to perform with TalkBack.
class HoldToStop extends StatefulWidget {
  const HoldToStop({
    required this.onConfirmed,
    required this.color,
    required this.onColor,
    this.label = 'HOLD',
    this.caption = 'to stop',
    this.semanticLabel = 'Stop alarm',
    this.size = 148,
    this.duration = const Duration(milliseconds: 850),
    super.key,
  });

  final VoidCallback onConfirmed;
  final Color color;
  final Color onColor;
  final String label;
  final String caption;
  final String semanticLabel;
  final double size;
  final Duration duration;

  @override
  State<HoldToStop> createState() => _HoldToStopState();
}

class _HoldToStopState extends State<HoldToStop> with TickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: widget.duration,
    reverseDuration: const Duration(milliseconds: 380),
  )
    ..addListener(_onProgress)
    ..addStatusListener(_onStatus);

  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  bool _done = false;
  int _quarter = 0;

  /// Fingers currently down; the hold continues while any finger remains.
  int _pointers = 0;

  void _release() {
    _pointers = (_pointers - 1).clamp(0, 10);
    if (_pointers == 0) _up();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _breath.stop();
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  void _onProgress() {
    final int q = (_hold.value * 4).floor();
    if (q > _quarter && q < 4) HapticFeedback.selectionClick();
    _quarter = q;
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_done) _confirm();
  }

  void _confirm() {
    if (_done) return;
    _done = true;
    HapticFeedback.heavyImpact();
    widget.onConfirmed();
  }

  void _down() {
    if (_done) return;
    HapticFeedback.lightImpact();
    _hold.forward();
  }

  void _up() {
    if (_done || _hold.isCompleted) return;
    _hold.reverse();
  }

  @override
  void dispose() {
    _hold.dispose();
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double size = widget.size;
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      hint: 'Press and hold',
      onTap: _confirm,
      // Raw pointer events, not gesture recognisers: a tap recogniser is
      // cancelled when the long-press timeout (500 ms) wins the arena, which
      // would rewind the ring in the middle of a deliberate hold.
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          if (++_pointers == 1) _down();
        },
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[_hold, _breath]),
          builder: (BuildContext context, _) {
            final double p = Curves.easeIn.transform(_hold.value);
            final double breathe =
                1 + 0.035 * _breath.value * (1 - _hold.value);
            return SizedBox.square(
              dimension: size + 36,
              child: CustomPaint(
                painter: _HoldRingPainter(
                  progress: p,
                  color: widget.color,
                  track: widget.color.withValues(alpha: 0.22),
                ),
                child: Center(
                  child: Transform.scale(
                    scale: breathe * (1 - 0.06 * p),
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.color,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            Icons.pan_tool_alt_rounded,
                            color: widget.onColor,
                            size: 30,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.label,
                            style: TextStyle(
                              fontFamily: Survey.monoFamily,
                              fontWeight: FontWeight.w700,
                              fontSize: 17,
                              letterSpacing: 3,
                              color: widget.onColor,
                            ),
                          ),
                          Text(
                            widget.caption,
                            style: TextStyle(
                              fontFamily: Survey.sansFamily,
                              fontWeight: FontWeight.w500,
                              fontSize: 15,
                              color: widget.onColor.withValues(alpha: 0.8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HoldRingPainter extends CustomPainter {
  _HoldRingPainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double r = size.shortestSide / 2 - 5;
    final Paint base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(c, r, base..color = track);
    if (progress > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        base..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_HoldRingPainter old) =>
      old.progress != progress || old.color != color;
}
