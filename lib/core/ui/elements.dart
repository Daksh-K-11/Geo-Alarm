import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../constants/app_constants.dart';
import '../theme/survey.dart';
import 'controls.dart';
import '../utils/time_format.dart';

/// Editorial section marker: `02 ── RADIUS ─────────`.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.label, {this.index, this.trailing, super.key});

  final String label;
  final int? index;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Semantics(
      header: true,
      child: Row(
        children: <Widget>[
          if (index != null) ...<Widget>[
            Text(
              twoDigits(index!),
              style: s.mono(11, color: s.signal, weight: FontWeight.w700),
            ),
            const SizedBox(width: 10),
            Container(width: 14, height: 1, color: s.inkFaint),
            const SizedBox(width: 10),
          ],
          // Wraps on a small screen with large text instead of overflowing.
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.44,
            ),
            child: Text(
              label.toUpperCase(),
              style: s.mono(11, color: s.inkMuted),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Container(height: 1, color: s.hairline)),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 12),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// A flat surface with a hairline border. No drop shadows anywhere: depth
/// comes from tone, like printed map panels.
class Panel extends StatelessWidget {
  const Panel({
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.color,
    this.borderColor,
    this.radius = 24,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return AnimatedContainer(
      duration: Survey.medium,
      curve: Survey.settle,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? s.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? s.hairline),
      ),
      child: child,
    );
  }
}

/// A dot that breathes, with an expanding halo, while [active].
class PulseDot extends StatefulWidget {
  const PulseDot({
    required this.color,
    this.active = true,
    this.size = 8,
    super.key,
  });

  final Color color;
  final bool active;
  final double size;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PulseDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final bool animate =
        widget.active && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_c.isAnimating) {
      _c.repeat();
    } else if (!animate && _c.isAnimating) {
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
    final double box = widget.size * 3;
    return SizedBox(
      width: box,
      height: box,
      child: AnimatedBuilder(
        animation: _c,
        builder: (BuildContext context, _) => Stack(
          alignment: Alignment.center,
          children: <Widget>[
            if (widget.active)
              Container(
                width: widget.size + (box - widget.size) * _c.value,
                height: widget.size + (box - widget.size) * _c.value,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.35 * (1 - _c.value)),
                ),
              ),
            Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `● WATCHING` style status readout.
class StatusTag extends StatelessWidget {
  const StatusTag({
    required this.label,
    required this.color,
    this.pulsing = false,
    super.key,
  });

  final String label;
  final Color color;
  final bool pulsing;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        PulseDot(color: color, active: pulsing, size: 7),
        const SizedBox(width: 2),
        Text(
          label.toUpperCase(),
          style: s.mono(10.5, color: color, weight: FontWeight.w700),
        ),
      ],
    );
  }
}

/// A dashed horizontal rule, like a cut line on a ticket.
class DashedRule extends StatelessWidget {
  const DashedRule({this.color, super.key});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color c = color ?? Survey.of(context).hairline;
    return SizedBox(
      height: 1,
      width: double.infinity,
      child: CustomPaint(painter: _DashPainter(c)),
    );
  }
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0.5), Offset(x + 3.5, 0.5), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// Small mono readout with an icon: `◎ 500 M`.
class MetaItem extends StatelessWidget {
  const MetaItem({
    required this.icon,
    required this.label,
    this.color,
    super.key,
  });

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final Color c = color ?? s.inkMuted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 13, color: c),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: s.mono(10.5, color: c),
          ),
        ),
      ],
    );
  }
}

/// Short message at the bottom of the screen, optionally with an action.
void showSurveyToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 4),
}) {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: duration,
        // Flutter keeps a snackbar that has an action on screen until it is
        // tapped (persist defaults to true then). An Undo offer must expire.
        persist: false,
        action: actionLabel == null
            ? null
            : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      ),
    );
}

/// Two-button confirmation in the Survey style. Resolves to `true` only when
/// the destructive/confirming action is chosen.
Future<bool> showSurveyConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = true,
  bool barrierDismissible = true,
  Widget? details,
}) async {
  final bool? result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'Dismiss',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: Survey.medium,
    pageBuilder: (BuildContext context, _, __) {
      final Survey s = Survey.of(context);
      return SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(16),
            // A sheet-like card on phones; a centred dialog width on tablets.
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Material(
                color: Colors.transparent,
                child: Panel(
                  padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
                  radius: 30,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(title, style: s.display(32)),
                              const SizedBox(height: 10),
                              Text(
                                message,
                                style: s.sans(
                                  15,
                                  weight: FontWeight.w400,
                                  color: s.inkMuted,
                                  height: 1.45,
                                ),
                              ),
                              if (details != null) ...<Widget>[
                                const SizedBox(height: 14),
                                details,
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: SignalButton(
                              label: cancelLabel,
                              tone: SignalButtonTone.ghost,
                              height: 52,
                              onPressed: () => Navigator.of(context).pop(false),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SignalButton(
                              label: confirmLabel,
                              tone: destructive
                                  ? SignalButtonTone.signal
                                  : SignalButtonTone.ink,
                              height: 52,
                              onPressed: () => Navigator.of(context).pop(true),
                            ),
                          ),
                        ],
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
    transitionBuilder: (_, Animation<double> a, __, Widget child) {
      final Animation<double> curved =
          CurvedAnimation(parent: a, curve: Survey.settle);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.15),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
  return result ?? false;
}

/// Fades + lifts a child into place after [delay]; used for staggered lists.
class Reveal extends StatelessWidget {
  const Reveal({required this.child, this.delay = Duration.zero, super.key});

  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final int delayMs = delay.inMilliseconds;
    final int total = delayMs + Survey.slow.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      builder: (BuildContext context, double raw, Widget? child) {
        final double t = Survey.settle.transform(
          ((raw * total - delayMs) / Survey.slow.inMilliseconds).clamp(0, 1),
        );
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 24 * (1 - t)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// A ground-coloured band behind the transparent status bar, so content
/// scrolled up never runs under the clock and icons. Place it last in a
/// full-screen [Stack].
class StatusBarScrim extends StatelessWidget {
  const StatusBarScrim({super.key});

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final double top = MediaQuery.paddingOf(context).top;
    // Solid behind the icons, then a short fade so text slides out of view
    // instead of being cut by a hard edge.
    const double fade = 18;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: top + fade,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: <double>[0, top / (top + fade), 1],
              colors: <Color>[
                s.ground.withValues(alpha: 0.96),
                s.ground.withValues(alpha: 0.9),
                s.ground.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Back on the root screen asks for a second press within [window] before
/// leaving the app, so a stray back gesture never closes it.
class DoubleBackToExit extends StatefulWidget {
  const DoubleBackToExit({
    required this.child,
    this.window = const Duration(seconds: 2),
    super.key,
  });

  final Widget child;
  final Duration window;

  @override
  State<DoubleBackToExit> createState() => _DoubleBackToExitState();
}

class _DoubleBackToExitState extends State<DoubleBackToExit> {
  DateTime? _lastBack;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (didPop) return;
        final DateTime now = DateTime.now();
        final DateTime? last = _lastBack;
        if (last != null && now.difference(last) <= widget.window) {
          ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
          SystemNavigator.pop();
          return;
        }
        _lastBack = now;
        showSurveyToast(
          context,
          'Press back again to exit',
          duration: widget.window,
        );
      },
      child: widget.child,
    );
  }
}

/// Widest a column of text and controls should get (tablets, landscape).
const double readableWidth = 640;

/// Side padding that keeps a screen's content in a centred, readable column
/// of at most [maxWidth] on tablets and in landscape, and is [base] on
/// phones. One rule for every scrolling screen, so they line up.
double readableSide(
  BuildContext context, {
  double base = 20,
  double maxWidth = readableWidth,
}) {
  final double width = MediaQuery.sizeOf(context).width;
  final double centred = (width - maxWidth) / 2;
  return centred > base ? centred : base;
}

/// "GEO • ALARM", the app's wordmark. Shrinks rather than overflowing on
/// narrow screens or with large text.
class Wordmark extends StatelessWidget {
  const Wordmark({this.trailing, this.size = 12, super.key});

  /// Shown after the wordmark in the same line (e.g. today's date).
  final Widget? trailing;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final TextStyle style = s.mono(
      size,
      color: s.ink,
      weight: FontWeight.w700,
      tracking: 3,
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            AppConstants.appName.split(' ').first.toUpperCase(),
            style: style,
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 8),
            width: size / 2,
            height: size / 2,
            decoration: BoxDecoration(color: s.signal, shape: BoxShape.circle),
          ),
          // The dot sits between two words, or closes a single one.
          if (AppConstants.appName.contains(' '))
            Text(
              AppConstants.appName.split(' ').skip(1).join(' ').toUpperCase(),
              style: style,
            ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 14),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// The top row of a scrolling screen: Back (to [fallbackRoute] when there is
/// nothing to pop, or [onBack]), an optional centred [title] and [trailing].
/// Shares the screen's readable column ([readableSide]).
class TopBarSliver extends StatelessWidget {
  const TopBarSliver({
    this.fallbackRoute = '/',
    this.onBack,
    this.title,
    this.trailing,
    super.key,
  });

  final String fallbackRoute;
  final VoidCallback? onBack;
  final String? title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final double side = readableSide(context) - 4;
    return SliverSafeArea(
      bottom: false,
      sliver: SliverPadding(
        padding: EdgeInsets.fromLTRB(side, 10, side, 0),
        sliver: SliverToBoxAdapter(
          child: Row(
            children: <Widget>[
              RoundIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                filled: true,
                onPressed: onBack ??
                    () => context.canPop()
                        ? context.pop()
                        : context.go(fallbackRoute),
              ),
              Expanded(
                child: title == null
                    ? const SizedBox.shrink()
                    : Text(
                        title!,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: s.mono(
                          11.5,
                          color: s.ink,
                          weight: FontWeight.w700,
                          tracking: 2.4,
                        ),
                      ),
              ),
              trailing ??
                  (title == null
                      ? const SizedBox.shrink()
                      : const SizedBox(width: 46)),
            ],
          ),
        ),
      ),
    );
  }
}
