import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/survey.dart';

/// Shrinks its child slightly while pressed and gives a light haptic tick.
/// The single "press" language used by every tappable surface.
class PressScale extends StatefulWidget {
  const PressScale({
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.97,
    this.haptic = true,
    this.semanticLabel,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;
  final String? semanticLabel;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool down) {
    if (_down == down) return;
    setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null || widget.onLongPress != null;
    return Semantics(
      // Its own element for screen readers, not merged with the text beside it.
      container: enabled,
      button: enabled,
      label: widget.semanticLabel,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: () => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) HapticFeedback.selectionClick();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                _set(false);
                HapticFeedback.mediumImpact();
                widget.onLongPress!();
              },
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: _down ? Survey.quick : Survey.medium,
          curve: _down ? Curves.easeOut : Survey.snap,
          child: widget.child,
        ),
      ),
    );
  }
}

/// A physical-feeling toggle: the thumb slides with a small overshoot and the
/// track lights up in the *live* colour.
class PillSwitch extends StatelessWidget {
  const PillSwitch({
    required this.value,
    required this.onChanged,
    this.semanticLabel,
    super.key,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  static const double _w = 54;
  static const double _h = 32;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final bool enabled = onChanged != null;

    return Semantics(
      toggled: value,
      enabled: enabled,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: !enabled
            ? null
            : () {
                HapticFeedback.lightImpact();
                onChanged!(!value);
              },
        // 48 dp touch target around the 32 dp track.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: AnimatedContainer(
            duration: Survey.medium,
            curve: Survey.settle,
            width: _w,
            height: _h,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: value ? s.live : s.raised,
              borderRadius: BorderRadius.circular(_h),
              border: Border.all(
                color: value ? s.live : s.hairline,
                width: 1,
              ),
            ),
            child: AnimatedAlign(
              duration: Survey.medium,
              curve: Survey.snap,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: AnimatedContainer(
                duration: Survey.medium,
                width: _h - 8,
                height: _h - 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: value ? s.onLive : s.inkFaint,
                ),
                child: AnimatedOpacity(
                  duration: Survey.quick,
                  opacity: value ? 1 : 0,
                  child: Center(
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: s.live,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum SignalButtonTone { signal, ink, ghost }

/// The one primary button. Full-width pill, 58 dp tall, with a busy state.
class SignalButton extends StatelessWidget {
  const SignalButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.tone = SignalButtonTone.signal,
    this.height = 58,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  final SignalButtonTone tone;
  final double height;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final bool enabled = onPressed != null && !busy;

    final (Color bg, Color fg, BoxBorder? border) = switch (tone) {
      SignalButtonTone.signal => (s.signal, s.onSignal, null),
      SignalButtonTone.ink => (s.ink, s.ground, null),
      SignalButtonTone.ghost => (
          Colors.transparent,
          s.ink,
          Border.all(color: s.hairline, width: 1.2),
        ),
    };

    return PressScale(
      onTap: enabled ? onPressed : null,
      semanticLabel: label,
      child: AnimatedOpacity(
        duration: Survey.quick,
        opacity: onPressed == null ? 0.45 : 1,
        child: Container(
          height: height,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          decoration: BoxDecoration(
            color: bg,
            border: border,
            borderRadius: BorderRadius.circular(height),
          ),
          child: AnimatedSwitcher(
            duration: Survey.quick,
            child: busy
                ? _BusyDots(color: fg, key: const ValueKey<String>('busy'))
                : Row(
                    key: ValueKey<String>(label),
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
                          style: s.sans(16, weight: FontWeight.w600, color: fg),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _BusyDots extends StatefulWidget {
  const _BusyDots({required this.color, super.key});

  final Color color;

  @override
  State<_BusyDots> createState() => _BusyDotsState();
}

class _BusyDotsState extends State<_BusyDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Working',
      child: AnimatedBuilder(
        animation: _c,
        builder: (BuildContext context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < 3; i++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(
                    alpha: 0.25 +
                        0.75 * (1 - ((_c.value * 3 - i) % 3).clamp(0.0, 1.0)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Circular outlined icon button (back, settings, overflow).
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.filled = false,
    this.size = 46,
    this.color,
    super.key,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final bool filled;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Tooltip(
      message: tooltip,
      child: PressScale(
        onTap: onPressed,
        scale: 0.9,
        semanticLabel: tooltip,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: filled ? s.surface : Colors.transparent,
            border: Border.all(color: s.hairline, width: 1.2),
          ),
          child: Icon(icon, size: size * 0.44, color: color ?? s.ink),
        ),
      ),
    );
  }
}

/// One option in a [RailSelector].
class RailOption<T> {
  const RailOption(this.value, this.label, {this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// Segmented selector whose ink "puck" slides between options.
class RailSelector<T> extends StatelessWidget {
  const RailSelector({
    required this.options,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final List<RailOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final int index = options
        .indexWhere((RailOption<T> o) => o.value == value)
        .clamp(0, options.length - 1);

    return Container(
      height: 50,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: s.raised,
        borderRadius: BorderRadius.circular(50),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final double w = box.maxWidth / options.length;
          return Stack(
            children: <Widget>[
              AnimatedPositioned(
                duration: Survey.medium,
                curve: Survey.snap,
                left: w * index,
                top: 0,
                bottom: 0,
                width: w,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: s.ink,
                    borderRadius: BorderRadius.circular(50),
                  ),
                ),
              ),
              Row(
                children: <Widget>[
                  for (int i = 0; i < options.length; i++)
                    Expanded(
                      child: Semantics(
                        selected: i == index,
                        button: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (i == index) return;
                            HapticFeedback.selectionClick();
                            onChanged(options[i].value);
                          },
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: Survey.medium,
                              style: s.sans(
                                14,
                                weight: FontWeight.w600,
                                color: i == index ? s.ground : s.inkMuted,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (options[i].icon != null) ...<Widget>[
                                    TweenAnimationBuilder<Color?>(
                                      duration: Survey.medium,
                                      tween: ColorTween(
                                        end: i == index ? s.ground : s.inkMuted,
                                      ),
                                      builder: (_, Color? c, __) => Icon(
                                        options[i].icon,
                                        size: 17,
                                        color: c,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Flexible(
                                    // Smaller, never cut: "Earphones" and
                                    // "Earphones only" must stay different.
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        options[i].label,
                                        maxLines: 1,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A setting: title, one line of explanation, and a [PillSwitch].
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.last = false,
    super.key,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: s.hairline)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: s.sans(16, weight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: s.sans(
                      13,
                      weight: FontWeight.w400,
                      color: s.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            PillSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// One of a few choices that need a sentence each. [child] shows below it.
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    required this.icon,
    required this.title,
    required this.about,
    required this.selected,
    required this.onTap,
    this.child,
    super.key,
  });
  final IconData icon;
  final String title;
  final String about;
  final bool selected;
  final VoidCallback onTap;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return AnimatedContainer(
      duration: Survey.medium,
      decoration: BoxDecoration(
        color: selected ? s.surface : s.ground,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: selected ? s.ink : s.hairline,
          width: selected ? 1.6 : 1,
        ),
      ),
      child: AnimatedSize(
        duration: Survey.medium,
        curve: Survey.settle,
        alignment: Alignment.topCenter,
        child: Column(
          children: <Widget>[
            Semantics(
              selected: selected,
              inMutuallyExclusiveGroup: true,
              child: PressScale(
                onTap: onTap,
                semanticLabel: '$title. $about',
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Row(
                    children: <Widget>[
                      Icon(icon, color: selected ? s.signal : s.inkMuted),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              title,
                              style: s.sans(16, weight: FontWeight.w600),
                            ),
                            Text(
                              about,
                              style: s.sans(
                                13,
                                weight: FontWeight.w400,
                                color: s.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(
                        selected
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: selected ? s.signal : s.inkFaint,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (child != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: child,
              ),
          ],
        ),
      ),
    );
  }
}
