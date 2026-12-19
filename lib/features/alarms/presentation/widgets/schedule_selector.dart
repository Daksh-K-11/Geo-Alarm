import 'package:flutter/material.dart' hide RepeatMode;

import '../../../../core/theme/survey.dart';
import '../../../../core/ui/controls.dart';
import '../../domain/alarm.dart';
import '../../domain/alarm_enums.dart';

/// When the alarm may ring: once, on a date, or on repeating days, with an
/// optional daily time window.
class ScheduleSelector extends StatelessWidget {
  const ScheduleSelector({
    required this.alarm,
    required this.onChanged,
    super.key,
  });

  final Alarm alarm;
  final ValueChanged<Alarm> onChanged;

  static const List<String> _weekdays = <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];
  static const List<String> _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  Future<void> _pickDate(BuildContext context) async {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    DateTime initial = alarm.scheduledDate ?? today;
    if (initial.isBefore(today)) initial = today;
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365 * 5)),
    );
    if (picked != null) onChanged(alarm.copyWith(scheduledDate: picked));
  }

  Future<void> _pickTime(BuildContext context, {required bool start}) async {
    final TimeOfDay initial = start
        ? TimeOfDay(
            hour: alarm.startTimeHour ?? 9,
            minute: alarm.startTimeMinute ?? 0,
          )
        : TimeOfDay(
            hour: alarm.endTimeHour ?? 17,
            minute: alarm.endTimeMinute ?? 0,
          );
    final TimeOfDay? picked =
        await showTimePicker(context: context, initialTime: initial);
    if (picked == null) return;
    onChanged(
      start
          ? alarm.copyWith(
              startTimeHour: picked.hour,
              startTimeMinute: picked.minute,
              endTimeHour: alarm.endTimeHour ?? ((picked.hour + 8) % 24),
              endTimeMinute: alarm.endTimeMinute ?? picked.minute,
            )
          : alarm.copyWith(
              endTimeHour: picked.hour,
              endTimeMinute: picked.minute,
              startTimeHour: alarm.startTimeHour ?? 9,
              startTimeMinute: alarm.startTimeMinute ?? 0,
            ),
    );
  }

  void _toggleDay(int day) {
    final List<int> current = List<int>.from(alarm.effectiveRepeatDays);
    if (current.contains(day)) {
      if (current.length > 1) current.remove(day); // never zero days
    } else {
      current.add(day);
    }
    current.sort();
    onChanged(
      alarm.copyWith(repeatMode: _modeFor(current), repeatDays: current),
    );
  }

  /// Picking days by hand that happen to match a preset selects that preset.
  static RepeatMode _modeFor(List<int> days) {
    final String key = days.join(',');
    if (key == '1,2,3,4,5,6,7') return RepeatMode.daily;
    if (key == '1,2,3,4,5') return RepeatMode.weekdays;
    if (key == '6,7') return RepeatMode.weekends;
    return RepeatMode.custom;
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final DateTime? date = alarm.scheduledDate;

    final Widget detail = switch (alarm.scheduleType) {
      ScheduleType.always => const _Caption(
          key: ValueKey<String>('once'),
          text: 'Rings on your next arrival, then switches itself off.',
        ),
      ScheduleType.specificDate => _ValueTile(
          key: const ValueKey<String>('date'),
          label: 'Date',
          value: date == null
              ? 'Pick a day'
              : '${_weekdays[date.weekday - 1]}, ${date.day} ${_months[date.month - 1]} ${date.year}',
          icon: Icons.event_outlined,
          onTap: () => _pickDate(context),
        ),
      ScheduleType.repeating => Column(
          key: const ValueKey<String>('repeat'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final (RepeatMode mode, String label)
                    in <(RepeatMode, String)>[
                  (RepeatMode.daily, 'Every day'),
                  (RepeatMode.weekdays, 'Weekdays'),
                  (RepeatMode.weekends, 'Weekends'),
                ])
                  _Choice(
                    label: label,
                    selected: alarm.repeatMode == mode ||
                        (mode == RepeatMode.daily &&
                            alarm.repeatMode == RepeatMode.once),
                    onTap: () => onChanged(alarm.copyWith(repeatMode: mode)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                for (int d = 1; d <= 7; d++)
                  _DayDot(
                    label: _weekdays[d - 1].substring(0, 1),
                    fullName: _weekdays[d - 1],
                    selected: alarm.effectiveRepeatDays.contains(d),
                    onTap: () => _toggleDay(d),
                  ),
              ],
            ),
          ],
        ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        RailSelector<ScheduleType>(
          options: const <RailOption<ScheduleType>>[
            RailOption<ScheduleType>(ScheduleType.always, 'Once'),
            RailOption<ScheduleType>(ScheduleType.specificDate, 'On a date'),
            RailOption<ScheduleType>(ScheduleType.repeating, 'Repeat'),
          ],
          value: alarm.scheduleType,
          onChanged: (ScheduleType type) => onChanged(
            alarm.copyWith(
              scheduleType: type,
              scheduledDate: type == ScheduleType.specificDate
                  ? (alarm.scheduledDate ?? DateTime.now())
                  : alarm.scheduledDate,
              // "Repeat" must actually repeat; "once" here would silently make
              // it a one-time alarm.
              repeatMode: type == ScheduleType.repeating &&
                      alarm.repeatMode == RepeatMode.once
                  ? RepeatMode.daily
                  : alarm.repeatMode,
            ),
          ),
        ),
        const SizedBox(height: 16),
        AnimatedSize(
          duration: Survey.medium,
          curve: Survey.settle,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: Survey.medium,
            switchInCurve: Survey.settle,
            transitionBuilder: (Widget child, Animation<double> a) =>
                FadeTransition(opacity: a, child: child),
            layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
              alignment: Alignment.topLeft,
              children: <Widget>[...previous, if (current != null) current],
            ),
            child: detail,
          ),
        ),
        const SizedBox(height: 20),
        Container(height: 1, color: s.hairline),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Only at certain hours',
                    style: s.sans(15.5, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    alarm.hasTimeWindow
                        ? 'Quiet outside the window'
                        : 'Any time of day',
                    style:
                        s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
                  ),
                ],
              ),
            ),
            PillSwitch(
              value: alarm.hasTimeWindow,
              semanticLabel: 'Only ring between set hours',
              onChanged: (bool on) => onChanged(
                alarm.copyWith(
                  hasTimeWindow: on,
                  startTimeHour: on ? (alarm.startTimeHour ?? 9) : null,
                  startTimeMinute: on ? (alarm.startTimeMinute ?? 0) : null,
                  endTimeHour: on ? (alarm.endTimeHour ?? 17) : null,
                  endTimeMinute: on ? (alarm.endTimeMinute ?? 0) : null,
                ),
              ),
            ),
          ],
        ),
        AnimatedSize(
          duration: Survey.medium,
          curve: Survey.settle,
          alignment: Alignment.topCenter,
          child: !alarm.hasTimeWindow
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _ValueTile(
                          label: 'From',
                          value: TimeOfDay(
                            hour: alarm.startTimeHour ?? 9,
                            minute: alarm.startTimeMinute ?? 0,
                          ).format(context),
                          onTap: () => _pickTime(context, start: true),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          size: 18,
                          color: s.inkFaint,
                        ),
                      ),
                      Expanded(
                        child: _ValueTile(
                          label: 'Until',
                          value: TimeOfDay(
                            hour: alarm.endTimeHour ?? 17,
                            minute: alarm.endTimeMinute ?? 0,
                          ).format(context),
                          onTap: () => _pickTime(context, start: false),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return SizedBox(
      width: double.infinity,
      child: Text(
        text,
        style: s.sans(14, weight: FontWeight.w400, color: s.inkMuted),
      ),
    );
  }
}

/// Label + big display value, tap to change.
class _ValueTile extends StatelessWidget {
  const _ValueTile({
    required this.label,
    required this.value,
    required this.onTap,
    this.icon,
    super.key,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return PressScale(
      onTap: onTap,
      semanticLabel: '$label: $value',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 14),
        decoration: BoxDecoration(
          color: s.raised,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label.toUpperCase(),
                    style: s.mono(10, color: s.inkFaint),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value, style: s.display(28)),
                  ),
                ],
              ),
            ),
            if (icon != null) Icon(icon, color: s.inkMuted, size: 20),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Semantics(
      selected: selected,
      child: PressScale(
        onTap: onTap,
        semanticLabel: label,
        child: AnimatedContainer(
          duration: Survey.medium,
          curve: Survey.settle,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? s.ink : Colors.transparent,
            borderRadius: BorderRadius.circular(40),
            border:
                Border.all(color: selected ? s.ink : s.hairline, width: 1.2),
          ),
          child: Text(
            label,
            style: s.sans(
              14,
              weight: FontWeight.w600,
              color: selected ? s.ground : s.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({
    required this.label,
    required this.fullName,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String fullName;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Semantics(
      selected: selected,
      label: fullName,
      child: PressScale(
        onTap: onTap,
        scale: 0.88,
        child: AnimatedContainer(
          duration: Survey.medium,
          curve: Survey.snap,
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? s.signal : Colors.transparent,
            border:
                Border.all(color: selected ? s.signal : s.hairline, width: 1.2),
          ),
          child: ExcludeSemantics(
            child: Text(
              label,
              style: s.mono(
                13,
                color: selected ? s.onSignal : s.inkMuted,
                weight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
