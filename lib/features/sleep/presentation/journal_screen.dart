import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/utils/time_format.dart';
import '../../settings/presentation/settings_button.dart';
import '../application/sleep_controller.dart';
import '../domain/sleep_night.dart';
import '../domain/sleep_state.dart';
import '../domain/sleep_stats.dart';
import 'night_screen.dart';
import 'sleep_shell.dart';
import 'tags_sheet.dart';
import 'widgets/charts.dart';
import 'widgets/night_tile.dart';

/// Trends and the list of nights.
class JournalScreen extends ConsumerStatefulWidget {
  const JournalScreen({super.key});

  @override
  ConsumerState<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends ConsumerState<JournalScreen> {
  int _days = 30;
  int _shown = 30;

  /// Nights being selected; null when not selecting.
  Set<String>? _selected;

  void _toggle(String id) => setState(() {
        final Set<String> next = <String>{...?_selected};
        if (!next.remove(id)) next.add(id);
        _selected = next;
      });

  Future<void> _delete(List<String> ids) async {
    setState(() => _selected = null);
    if (ids.length > 1) {
      final bool sure = await showSurveyConfirm(
        context,
        title: 'Delete ${nightsLabel(ids.length)}?',
        message: 'Their charts, notes and sound clips are deleted too.',
        confirmLabel: 'Delete',
      );
      if (!sure || !mounted) return;
    }
    await deleteWithUndo(context, ref.read(sleepControllerProvider), ids);
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final AsyncValue<List<SleepNight>> live = ref.watch(nightsProvider);
    final List<SleepNight> nights = live.value ?? const <SleepNight>[];
    final int goal = (ref.watch(sleepSnapshotProvider).value?.settings ??
            const SleepSettings())
        .goalMinutes;
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime from =
        DateTime(today.year, today.month, today.day - _days + 1);
    final List<SleepNight> period =
        nights.where((SleepNight n) => !n.day.isBefore(from)).toList();
    final SleepTrends t = SleepStats.trends(period, goal);
    final int debt = SleepStats.debt(nights, goal, now);
    final Map<DateTime, int> perDay = <DateTime, int>{};
    for (final SleepNight n in period) {
      perDay[n.day] = (perDay[n.day] ?? 0) + n.totals.asleep;
    }
    final List<String> advice = SleepStats.advice(t, debt, goal);
    String clock(int? m) => m == null ? '–' : clockLabel(m ~/ 60, m % 60);

    return TabPage(
      children: <Widget>[
        const TabTitle('Journal'),
        const SizedBox(height: 18),
        if (nights.isEmpty) ...<Widget>[
          Text(
            live.hasError
                ? 'Your nights could not be read.'
                : 'No nights yet. Track tonight, add one by hand, or bring '
                    'your history from another app: Settings, Your data.',
            style: s.sans(
              15,
              weight: FontWeight.w400,
              color: s.inkMuted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
        ] else ...<Widget>[
          RailSelector<int>(
            options: const <RailOption<int>>[
              RailOption<int>(7, '7 days'),
              RailOption<int>(30, '30 days'),
              RailOption<int>(90, '90 days'),
            ],
            value: _days,
            onChanged: (int d) => setState(() => _days = d),
          ),
          const SizedBox(height: 14),
          if (t.nights == 0)
            Text(
              'No nights in this period.',
              style: s.sans(15, color: s.inkMuted),
            )
          else ...<Widget>[
            Panel(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
              child: DayBars(
                minutesByDay: perDay,
                lastDay: today,
                days: _days,
                goalMinutes: goal,
              ),
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints box) => Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  for (final (String k, String v, String note)
                      in <(String, String, String)>[
                    (
                      'Average sleep',
                      durationLabel(t.averageAsleep.round()),
                      nightsLabel(t.nights)
                    ),
                    ('Average score', '${t.averageScore.round()}', 'of 100'),
                    (
                      'Sleep debt',
                      debt == 0 ? 'None' : durationLabel(debt),
                      'last ${SleepStats.debtDays} days'
                    ),
                    (
                      'Usual rhythm',
                      '${clock(t.bedtime)}–${clock(t.wakeTime)}',
                      t.irregularity == null
                          ? 'needs 3 nights'
                          : 'give or take ${t.irregularity!.round()} min'
                    ),
                    if (t.averageDeepShare != null)
                      (
                        'Deep sleep',
                        '${(t.averageDeepShare! * 100).round()} %',
                        'estimated'
                      ),
                    if (t.averageSnoring != null)
                      (
                        'Snoring',
                        durationLabel(t.averageSnoring!.round()),
                        'a night'
                      ),
                  ])
                    SizedBox(
                      width: (box.maxWidth - 10) / 2,
                      child: _Tile(k, v, note),
                    ),
                ],
              ),
            ),
            if (advice.isNotEmpty) ...<Widget>[
              const SizedBox(height: 26),
              const SectionLabel('Worth knowing'),
              for (final String a in advice)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(a, style: s.sans(15, height: 1.45)),
                ),
            ],
            if (t.tags.isNotEmpty) ...<Widget>[
              const SizedBox(height: 26),
              const SectionLabel('Your tags'),
              const SizedBox(height: 6),
              for (final TagEffect e in t.tags.take(6))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '#${e.tag}: ${_signed(e.scoreDelta.round())} points, '
                    '${_signed(e.minutesDelta.round())} min of sleep '
                    '(${e.nights} nights)',
                    style: s.sans(14.5),
                  ),
                ),
              Text(
                'Compared with nights without the tag. A pattern, not a cause.',
                style: s.sans(12.5, weight: FontWeight.w400, color: s.inkMuted),
              ),
            ],
          ],
          const SizedBox(height: 28),
          SectionLabel('Nights', trailing: Text('${nights.length}')),
          const SizedBox(height: 6),
          _NightTools(
            selected: _selected?.length,
            onSelect: () => setState(() => _selected = <String>{}),
            onAll: () => setState(
              () => _selected = <String>{
                for (final SleepNight n in nights) n.id,
              },
            ),
            onDelete: () => _delete(_selected!.toList()),
            onCancel: () => setState(() => _selected = null),
            onTags: nights.any((SleepNight n) => n.tags.isNotEmpty)
                ? () => showTagsSheet(context)
                : null,
          ),
          const SizedBox(height: 6),
          for (final SleepNight n in nights.take(_shown))
            NightTile(
              night: n,
              score: SleepStats.score(n, goal, earlier: nights),
              selected: _selected?.contains(n.id),
              onTap: () => _selected == null
                  ? context.push(AppRoutes.night(n.id))
                  : _toggle(n.id),
              onLongPress: () => _toggle(n.id),
              onEdit: () => context.push(AppRoutes.editNight(n.id)),
              onDelete: () => _delete(<String>[n.id]),
            ),
          if (nights.length > _shown)
            TextButton(
              onPressed: () => setState(() => _shown += 60),
              child: const Text('Show more'),
            ),
          const SizedBox(height: 10),
        ],
        SignalButton(
          label: 'Add a night by hand',
          tone: SignalButtonTone.ghost,
          onPressed: () => context.push(AppRoutes.newNight),
        ),
      ],
    );
  }

  static String _signed(int v) => v > 0 ? '+$v' : '$v';
}

/// Select, delete several, edit tags.
class _NightTools extends StatelessWidget {
  const _NightTools({
    required this.selected,
    required this.onSelect,
    required this.onAll,
    required this.onDelete,
    required this.onCancel,
    this.onTags,
  });

  /// How many are selected; null when not selecting.
  final int? selected;
  final VoidCallback onSelect;
  final VoidCallback onAll;
  final VoidCallback onDelete;
  final VoidCallback onCancel;
  final VoidCallback? onTags;

  @override
  Widget build(BuildContext context) {
    final int? n = selected;
    return Wrap(
      spacing: 4,
      children: <Widget>[
        if (n == null) ...<Widget>[
          TextButton(onPressed: onSelect, child: const Text('Select')),
          if (onTags != null)
            TextButton(onPressed: onTags, child: const Text('Edit tags')),
        ] else ...<Widget>[
          TextButton(
            onPressed: n == 0 ? null : onDelete,
            child: Text(n == 0 ? 'Delete' : 'Delete $n'),
          ),
          TextButton(onPressed: onAll, child: const Text('Select all')),
          TextButton(onPressed: onCancel, child: const Text('Cancel')),
        ],
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, this.note);
  final String label;
  final String value;
  final String note;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return MergeSemantics(
      child: Panel(
        padding: const EdgeInsets.all(16),
        radius: 20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: s.sans(13, color: s.inkMuted),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 34,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: s.display(28)),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: s.sans(12, weight: FontWeight.w400, color: s.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}
