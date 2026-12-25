import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/survey.dart';
import '../../../../core/utils/time_format.dart';
import '../../domain/sleep_night.dart';

/// Stage colours, checked for colour-blind separation and contrast on both
/// panel colours. Each stage also has its own lane, so colour is never alone.
Color stageColor(Survey s, SleepStage stage) => switch (stage) {
      SleepStage.awake =>
        s.isDark ? const Color(0xFFD9822B) : const Color(0xFFC4631B),
      SleepStage.light =>
        s.isDark ? const Color(0xFF4FA3E3) : const Color(0xFF3D87C9),
      SleepStage.deep =>
        s.isDark ? const Color(0xFF6B4FD8) : const Color(0xFF4B3FA8),
    };

String clockOf(DateTime t) => clockLabel(t.hour, t.minute);

/// The night as three lanes, with movement and noise below on the same time
/// axis. Touch or drag to read a moment.
class NightChart extends StatefulWidget {
  const NightChart({required this.night, super.key});
  final SleepNight night;

  @override
  State<NightChart> createState() => _NightChartState();
}

class _NightChartState extends State<NightChart> {
  int? _minute;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final SleepNight n = widget.night;
    final int minutes = math.max(1, n.end.difference(n.start).inMinutes);
    final int? m = _minute;

    String readout() {
      if (m == null) return 'TOUCH THE CHART TO READ A MOMENT';
      final List<String> parts = <String>[
        clockOf(n.start.add(Duration(minutes: m))),
        if (m < n.stages.length) n.stages[m].label,
        if (m < n.movement.length) n.movement[m] < 0.5 ? 'still' : 'moving',
        if (m < n.noise.length && n.noise[m] > -89) '${n.noise[m].round()} dB',
      ];
      return parts.join(' · ').toUpperCase();
    }

    void touch(Offset p, double width) {
      final double x = (p.dx - _NightPainter.gutter) /
          math.max(1, width - _NightPainter.gutter);
      setState(
        () => _minute = (x * minutes).floor().clamp(0, minutes - 1),
      );
    }

    final bool sound = n.noise.isNotEmpty;
    final double height =
        (n.stages.isEmpty ? 0 : 108) + 44 + (sound ? 48 : 0) + 20;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          readout(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: s.mono(10.5, color: m == null ? s.inkFaint : s.ink),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) => Semantics(
            label: 'Night chart from ${clockOf(n.start)} to ${clockOf(n.end)}. '
                'The same figures are listed below.',
            child: GestureDetector(
              onTapDown: (TapDownDetails d) =>
                  touch(d.localPosition, box.maxWidth),
              onHorizontalDragUpdate: (DragUpdateDetails d) =>
                  touch(d.localPosition, box.maxWidth),
              child: CustomPaint(
                size: Size(box.maxWidth, height),
                painter: _NightPainter(n, s, minutes, m),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NightPainter extends CustomPainter {
  _NightPainter(this.n, this.s, this.minutes, this.selected);

  final SleepNight n;
  final Survey s;
  final int minutes;
  final int? selected;

  static const double gutter = 50;

  void _text(Canvas c, String t, Offset at, {bool centre = false}) {
    final TextPainter p = TextPainter(
      text: TextSpan(
        text: t,
        style: s.mono(9.5, color: s.inkMuted, tracking: 0.4),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(c, centre ? at - Offset(p.width / 2, 0) : at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width - gutter;
    double x(num minute) => gutter + w * minute / minutes;
    final Paint grid = Paint()
      ..color = s.hairline
      ..strokeWidth = 1;
    double top = 0;

    if (n.stages.isNotEmpty) {
      const double lane = 36;
      for (final SleepStage stage in SleepStage.values) {
        final double y = top + stage.index * lane;
        _text(canvas, stage.label, Offset(0, y + 11));
        canvas.drawLine(
          Offset(gutter, y + lane - 1),
          Offset(size.width, y + lane - 1),
          grid,
        );
      }
      for (int i = 0; i < n.stages.length;) {
        int j = i;
        while (j < n.stages.length && n.stages[j] == n.stages[i]) {
          j++;
        }
        final SleepStage stage = n.stages[i];
        final double y = top + stage.index * lane + 7;
        canvas.drawRRect(
          RRect.fromLTRBR(
            x(i),
            y,
            math.max(x(i) + 1.5, x(j)),
            y + lane - 15,
            const Radius.circular(3),
          ),
          Paint()..color = stageColor(s, stage),
        );
        i = j;
      }
      top += 108;
    }

    // Movement: one hue, height is the value. Binned to at least 2 px.
    _text(canvas, 'Moves', Offset(0, top + 20));
    _strip(
      canvas,
      n.movement,
      top + 6,
      34,
      x,
      (double v) => v / 20,
      s.inkMuted,
    );
    top += 44;

    if (n.noise.isNotEmpty) {
      _text(canvas, 'Sound', Offset(0, top + 22));
      _strip(
        canvas,
        n.noise,
        top + 6,
        34,
        x,
        (double v) => (v + 75) / 50,
        s.inkFaint,
      );
      for (final SoundEvent e in n.sounds) {
        final double at = x(e.at.difference(n.start).inSeconds / 60);
        if (at < gutter || at > size.width) continue;
        canvas.drawCircle(Offset(at, top + 5), 2.5, Paint()..color = s.signal);
      }
      top += 48;
    }

    // Whole hours, thinned until the labels fit.
    canvas.drawLine(Offset(gutter, top), Offset(size.width, top), grid);
    final int hours = minutes ~/ 60 + 1;
    final int step = math.max(1, (hours * 42 / math.max(1, w)).ceil());
    DateTime tick =
        DateTime(n.start.year, n.start.month, n.start.day, n.start.hour + 1);
    while (!tick.isAfter(n.end)) {
      final double at = x(tick.difference(n.start).inMinutes);
      if (tick.hour % step == 0 && at < size.width - 8 && at > gutter + 8) {
        canvas.drawLine(Offset(at, top), Offset(at, top + 4), grid);
        _text(canvas, twoDigits(tick.hour), Offset(at, top + 7), centre: true);
      }
      tick = tick.add(const Duration(hours: 1));
    }

    if (selected != null) {
      final double at = x(selected! + 0.5);
      canvas.drawLine(
        Offset(at, 0),
        Offset(at, top),
        Paint()
          ..color = s.ink
          ..strokeWidth = 1,
      );
    }
  }

  void _strip(
    Canvas canvas,
    List<double> values,
    double top,
    double height,
    double Function(num) x,
    double Function(double) unit,
    Color color,
  ) {
    if (values.isEmpty) return;
    final double perMinute = x(1) - x(0);
    final int bin = math.max(1, (2.5 / perMinute).ceil());
    final Paint p = Paint()..color = color;
    for (int i = 0; i < values.length; i += bin) {
      final double v = unit(
        values.sublist(i, math.min(values.length, i + bin)).reduce(math.max),
      ).clamp(0, 1);
      if (v <= 0) continue;
      final double h = math.max(1, v * height);
      canvas.drawRect(
        Rect.fromLTRB(
          x(i),
          top + height - h,
          math.max(x(i) + 1, x(math.min(values.length, i + bin)) - 0.8),
          top + height,
        ),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_NightPainter old) =>
      old.n != n || old.selected != selected || old.s != s;
}

/// Hours asleep per day with the goal as a reference line. Tap a bar to read
/// it; days without data stay empty instead of dropping to zero.
class DayBars extends StatefulWidget {
  const DayBars({
    required this.minutesByDay,
    required this.lastDay,
    required this.days,
    required this.goalMinutes,
    super.key,
  });

  final Map<DateTime, int> minutesByDay;
  final DateTime lastDay;
  final int days;
  final int goalMinutes;

  @override
  State<DayBars> createState() => _DayBarsState();
}

class _DayBarsState extends State<DayBars> {
  int? _index;

  DateTime _day(int i) => DateTime(
        widget.lastDay.year,
        widget.lastDay.month,
        widget.lastDay.day - widget.days + 1 + i,
      );

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final int? i = _index;
    final int? value =
        i == null || i >= widget.days ? null : widget.minutesByDay[_day(i)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          i == null || i >= widget.days
              ? 'HOURS ASLEEP · TAP A DAY'
              : '${isoDateLabel(_day(i))} · '
                  '${value == null ? 'NO DATA' : durationLabel(value).toUpperCase()}',
          style: s.mono(10.5, color: i == null ? s.inkFaint : s.ink),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) => Semantics(
            label: 'Hours asleep for the last ${widget.days} days. '
                'Each night is listed under Nights.',
            child: GestureDetector(
              onTapDown: (TapDownDetails d) => setState(() {
                final double w = box.maxWidth - _DayPainter.gutter;
                _index = ((d.localPosition.dx - _DayPainter.gutter) /
                        w *
                        widget.days)
                    .floor()
                    .clamp(0, widget.days - 1);
              }),
              child: CustomPaint(
                size: Size(box.maxWidth, 168),
                painter: _DayPainter(
                  <int?>[
                    for (int d = 0; d < widget.days; d++)
                      widget.minutesByDay[_day(d)],
                  ],
                  _day,
                  widget.goalMinutes,
                  s,
                  i,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DayPainter extends CustomPainter {
  _DayPainter(this.values, this.day, this.goal, this.s, this.selected);

  final List<int?> values;
  final DateTime Function(int) day;
  final int goal;
  final Survey s;
  final int? selected;

  static const double gutter = 28;

  @override
  void paint(Canvas canvas, Size size) {
    const double foot = 20;
    final double h = size.height - foot;
    final int most = values.whereType<int>().fold(goal + 60, math.max);
    final int topHours = ((most / 60) / 4).ceil() * 4;
    double y(num minutes) => h - h * minutes / (topHours * 60);
    final double slot = (size.width - gutter) / values.length;

    void text(String t, Offset at, {bool right = false, Color? color}) {
      final TextPainter p = TextPainter(
        text: TextSpan(
          text: t,
          style: s.mono(9.5, color: color ?? s.inkMuted, tracking: 0.3),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(canvas, right ? at - Offset(p.width, 0) : at);
    }

    for (int hour = 0; hour <= topHours; hour += 4) {
      canvas.drawLine(
        Offset(gutter, y(hour * 60)),
        Offset(size.width, y(hour * 60)),
        Paint()..color = s.hairline,
      );
      text('$hour h', Offset(0, (y(hour * 60) - 6).clamp(0, h - 6)));
    }

    final double bar = math.min(24, math.max(1.5, slot - 2));
    for (int i = 0; i < values.length; i++) {
      final double x = gutter + slot * i + (slot - bar) / 2;
      final int? v = values[i];
      if (v != null) {
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            x,
            y(v),
            x + bar,
            h,
            topLeft: Radius.circular(math.min(4, bar / 2)),
            topRight: Radius.circular(math.min(4, bar / 2)),
          ),
          Paint()
            ..color = stageColor(s, SleepStage.light)
                .withValues(alpha: selected == null || selected == i ? 1 : 0.4),
        );
      }
      final DateTime d = day(i);
      final bool label = values.length <= 7 || i % (values.length ~/ 5) == 0;
      if (label && gutter + slot * i + 30 < size.width + 8) {
        text(
          values.length <= 7
              ? const <String>['M', 'T', 'W', 'T', 'F', 'S', 'S'][d.weekday - 1]
              : '${d.day}.${d.month}',
          Offset(
            values.length <= 7 ? x + bar / 2 - 3 : x,
            h + 7,
          ),
        );
      }
    }

    // The goal: dashed, in text ink, named at its end.
    final Paint dash = Paint()
      ..color = s.inkMuted
      ..strokeWidth = 1.5;
    for (double x = gutter; x < size.width; x += 10) {
      canvas.drawLine(
        Offset(x, y(goal)),
        Offset(math.min(x + 6, size.width), y(goal)),
        dash,
      );
    }
    text(
      'Goal ${durationLabel(goal)}',
      Offset(size.width, y(goal) - 15),
      right: true,
      color: s.ink,
    );
  }

  @override
  bool shouldRepaint(_DayPainter old) => true;
}

/// Tonight's movement so far, a quiet live strip.
class LiveMovement extends StatelessWidget {
  const LiveMovement({required this.values, required this.color, super.key});
  final List<double> values;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          size: const Size(double.infinity, 40),
          painter: _LivePainter(values, color),
        ),
      );
}

class _LivePainter extends CustomPainter {
  _LivePainter(this.values, this.color);
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()..color = color;
    const int slots = 120;
    final double w = size.width / slots;
    for (int i = 0; i < slots; i++) {
      final int j = values.length - slots + i;
      final double v = j < 0 ? 0 : (values[j] / 12).clamp(0, 1).toDouble();
      final double h = math.max(1.5, v * size.height);
      canvas.drawRect(
        Rect.fromLTWH(i * w, (size.height - h) / 2, math.max(1, w - 1.2), h),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_LivePainter old) =>
      old.values != values || old.color != color;
}
