import 'package:flutter/material.dart';

import '../../../../core/theme/survey.dart';
import '../../../../core/ui/controls.dart';
import '../../../../core/ui/elements.dart';
import '../../../../core/ui/instruments.dart';
import '../../../../core/utils/distance_utils.dart';
import '../../domain/alarm.dart';
import '../../domain/alarm_enums.dart';
import '../../../../core/utils/time_format.dart';

/// What the alarm is doing right now, in words and colour.
class AlarmStatus {
  const AlarmStatus(this.label, this.color, {this.pulsing = false});

  final String label;
  final Color color;
  final bool pulsing;

  /// [waitingToLeave]: the monitor reports the device is inside this fence
  /// already and the alarm rings again only after leaving and returning.
  static AlarmStatus of(Alarm a, Survey s, {bool waitingToLeave = false}) {
    final DateTime now = DateTime.now();
    if (!a.isEnabled) return AlarmStatus('Off', s.inkFaint);
    if (a.state == AlarmState.ringing) {
      return AlarmStatus('Ringing', s.signal, pulsing: true);
    }
    if (a.state == AlarmState.completed) {
      return AlarmStatus('Completed', s.inkFaint);
    }
    if (a.isDistanceSnoozed && !a.isSnoozeExpired(now)) {
      return AlarmStatus(
        'Snoozed · ${DistanceUtils.format(a.snoozeTargetMetres!)}',
        s.caution,
        pulsing: true,
      );
    }
    if (a.isSnoozedToday) return AlarmStatus('Snoozed today', s.caution);
    if (a.snoozeUntil != null && a.snoozeUntil!.isAfter(now)) {
      final int mins = a.snoozeUntil!.difference(now).inMinutes + 1;
      return AlarmStatus('Snoozed · $mins min', s.caution);
    }
    if (a.isDoneToday) return AlarmStatus('Done today', s.inkMuted);
    if (!a.isScheduleActive()) return AlarmStatus('Standby', s.caution);
    if (waitingToLeave) return AlarmStatus('Leave to re-arm', s.caution);
    return AlarmStatus('Watching', s.live, pulsing: true);
  }
}

/// One alarm on the home list: a "waypoint ticket".
///
/// Tap to edit, long-press for every action, swipe right to duplicate, swipe
/// left to delete (the home screen offers Undo).
class AlarmCard extends StatelessWidget {
  const AlarmCard({
    required this.alarm,
    required this.index,
    required this.onTap,
    required this.onToggle,
    required this.onDelete,
    required this.onDuplicate,
    required this.onMore,
    this.liveDistance,
    this.waitingToLeave = false,
    super.key,
  });

  final Alarm alarm;
  final int index;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;
  final VoidCallback onDuplicate;
  final VoidCallback onMore;

  /// Metres from the device at the monitor's last fix; null when unknown.
  final double? liveDistance;
  final bool waitingToLeave;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final AlarmStatus status =
        AlarmStatus.of(alarm, s, waitingToLeave: waitingToLeave);
    final bool on = alarm.isEnabled && alarm.state != AlarmState.completed;
    final String title =
        alarm.title.isEmpty ? 'Untitled waypoint' : alarm.title;
    final String place = alarm.address.isEmpty
        ? '${alarm.latitude.toStringAsFixed(4)}, ${alarm.longitude.toStringAsFixed(4)}'
        : alarm.address;

    return Dismissible(
      key: ValueKey<String>('dismiss-${alarm.id}'),
      background: _SwipeBackground(
        color: s.raised,
        foreground: s.ink,
        icon: Icons.copy_all_rounded,
        label: 'Duplicate',
        alignment: Alignment.centerLeft,
      ),
      secondaryBackground: _SwipeBackground(
        color: s.signal,
        foreground: s.onSignal,
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
        alignment: Alignment.centerRight,
      ),
      confirmDismiss: (DismissDirection direction) async {
        if (direction == DismissDirection.startToEnd) {
          onDuplicate();
          return false;
        }
        return true;
      },
      onDismissed: (_) => onDelete(),
      child: PressScale(
        onTap: onTap,
        onLongPress: onMore,
        scale: 0.985,
        semanticLabel: '$title, ${status.label}',
        child: Panel(
          padding: const EdgeInsets.fromLTRB(20, 14, 12, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    twoDigits(index),
                    style:
                        s.mono(11, color: s.inkFaint, weight: FontWeight.w700),
                  ),
                  const SizedBox(width: 12),
                  StatusTag(
                    label: status.label,
                    color: status.color,
                    pulsing: status.pulsing,
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'More actions',
                    visualDensity: VisualDensity.compact,
                    onPressed: onMore,
                    icon: Icon(Icons.more_horiz_rounded, color: s.inkMuted),
                  ),
                  PillSwitch(
                    value: alarm.isEnabled,
                    onChanged: onToggle,
                    semanticLabel: 'Alarm enabled',
                  ),
                ],
              ),
              AnimatedOpacity(
                duration: Survey.medium,
                opacity: on ? 1 : 0.5,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const SizedBox(height: 6),
                      Row(
                        children: <Widget>[
                          RadiusGlyph(
                            radiusMetres: alarm.triggerDistance,
                            color: on ? status.color : s.inkFaint,
                            sweeping: status.pulsing,
                            size: 58,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: s.display(30),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  place,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: s.sans(
                                    13.5,
                                    weight: FontWeight.w400,
                                    color: s.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const DashedRule(),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 16,
                        runSpacing: 8,
                        children: <Widget>[
                          if (on && liveDistance != null)
                            MetaItem(
                              icon: Icons.near_me_rounded,
                              label:
                                  '${DistanceUtils.format(liveDistance!)} away',
                              color: status.color,
                            ),
                          MetaItem(
                            icon: Icons.radio_button_checked_rounded,
                            label: DistanceUtils.format(alarm.triggerDistance),
                            color: s.ink,
                          ),
                          MetaItem(
                            icon: Icons.event_repeat_rounded,
                            label: alarm.scheduleSummary,
                          ),
                          MetaItem(
                            icon: alarm.ringtoneSource == RingtoneSource.none
                                ? Icons.volume_off_rounded
                                : alarm.ringInEarphones
                                    ? Icons.headphones_rounded
                                    : Icons.graphic_eq_rounded,
                            label: alarm.ringtoneSource == RingtoneSource.none
                                ? 'Silent'
                                : alarm.ringtoneName,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({
    required this.color,
    required this.foreground,
    required this.icon,
    required this.label,
    required this.alignment,
  });

  final Color color;
  final Color foreground;
  final IconData icon;
  final String label;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(24),
      ),
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, color: foreground, size: 26),
          const SizedBox(height: 6),
          Text(
            label.toUpperCase(),
            style: s.mono(10.5, color: foreground, weight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Actions offered by [showWaypointActions].
enum WaypointAction { edit, duplicate, resetToday, snoozeToday, delete }

/// Bottom sheet with every action for one alarm.
Future<WaypointAction?> showWaypointActions(
  BuildContext context,
  Alarm alarm,
) {
  return showModalBottomSheet<WaypointAction>(
    context: context,
    useSafeArea: true,
    builder: (BuildContext context) {
      final Survey s = Survey.of(context);
      final bool canReset = alarm.isDoneToday || alarm.isSnoozedToday;
      final bool canSnooze = alarm.isRepeating &&
          alarm.isEnabled &&
          !alarm.isDoneToday &&
          !alarm.isSnoozedToday;

      Widget row(
        WaypointAction action,
        IconData icon,
        String label,
        String hint, {
        Color? color,
      }) =>
          PressScale(
            onTap: () => Navigator.of(context).pop(action),
            semanticLabel: label,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: s.hairline),
                    ),
                    child: Icon(icon, size: 20, color: color ?? s.ink),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          label,
                          style: s.sans(
                            16,
                            weight: FontWeight.w600,
                            color: color ?? s.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hint.toUpperCase(),
                          style: s.mono(10, color: s.inkFaint),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );

      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(
                alarm.title.isEmpty ? 'Untitled waypoint' : alarm.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: s.display(30),
              ),
            ),
            if (canReset)
              row(
                WaypointAction.resetToday,
                Icons.replay_rounded,
                'Reset for today',
                'Watch again from now',
              ),
            if (canSnooze)
              row(
                WaypointAction.snoozeToday,
                Icons.bedtime_outlined,
                'Skip today',
                'Back on watch tomorrow',
                color: s.caution,
              ),
            row(
              WaypointAction.edit,
              Icons.edit_outlined,
              'Edit',
              'Place, radius, schedule, sound',
            ),
            row(
              WaypointAction.duplicate,
              Icons.copy_all_rounded,
              'Duplicate',
              'Same settings, new waypoint',
            ),
            row(
              WaypointAction.delete,
              Icons.delete_outline_rounded,
              'Delete',
              'You can undo for a few seconds',
              color: s.signal,
            ),
          ],
        ),
      );
    },
  );
}
