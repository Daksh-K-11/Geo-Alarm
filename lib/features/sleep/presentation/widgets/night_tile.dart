import 'package:flutter/material.dart';

import '../../../../core/theme/survey.dart';
import '../../../../core/ui/controls.dart';
import '../../../../core/ui/elements.dart';
import '../../domain/sleep_night.dart';
import '../../domain/sleep_stats.dart';
import '../../domain/wake_alarm.dart';
import 'charts.dart';

/// One night in a list: when, how long, how good.
class NightTile extends StatelessWidget {
  const NightTile({
    required this.night,
    required this.score,
    required this.onTap,
    this.onLongPress,
    this.onEdit,
    this.onDelete,
    this.selected,
    super.key,
  });
  final SleepNight night;
  final SleepScore score;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// With these the tile has a menu.
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// Null when nothing is being selected.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final SleepNight n = night;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PressScale(
        onTap: onTap,
        onLongPress: onLongPress,
        semanticLabel: 'Night ending ${isoDateLabelOf(n.end)}, '
            'asleep ${durationLabel(n.totals.asleep)}, score ${score.value}'
            '${selected == null ? '' : selected! ? ', selected' : ', not selected'}',
        child: Panel(
          borderColor: selected ?? false ? s.signal : null,
          padding: EdgeInsets.fromLTRB(18, 14, onEdit == null ? 18 : 6, 14),
          child: Row(
            children: <Widget>[
              if (selected != null) ...<Widget>[
                Icon(
                  selected!
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  color: selected! ? s.signal : s.inkFaint,
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${isoDateLabelOf(n.end)} · ${clockOf(n.start)}–${clockOf(n.end)}',
                      style: s.mono(10.5, tracking: 0.4),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${durationLabel(n.totals.asleep)}'
                      '${n.isNap ? ' nap' : ''}',
                      style: s.display(27),
                    ),
                    if (n.tags.isNotEmpty)
                      Text(
                        n.tags.map((String t) => '#$t').join(' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: s.sans(12.5, color: s.inkMuted),
                      ),
                  ],
                ),
              ),
              if (!n.isNap)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text('${score.value}', style: s.display(34)),
                    Text(score.word, style: s.sans(12, color: s.inkMuted)),
                  ],
                ),
              if (selected == null && onEdit != null && onDelete != null)
                PopupMenuButton<VoidCallback>(
                  tooltip: 'Edit or delete',
                  icon: Icon(Icons.more_vert_rounded, color: s.inkMuted),
                  onSelected: (VoidCallback run) => run(),
                  itemBuilder: (_) => <PopupMenuEntry<VoidCallback>>[
                    PopupMenuItem<VoidCallback>(
                      value: onEdit,
                      child: const Text('Edit'),
                    ),
                    PopupMenuItem<VoidCallback>(
                      value: onDelete,
                      child: const Text('Delete'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String isoDateLabelOf(DateTime d) =>
    '${WakeAlarm.dayNames[d.weekday - 1]} ${d.day}.${d.month}.';
