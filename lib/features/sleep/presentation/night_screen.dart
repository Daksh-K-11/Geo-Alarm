import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../settings/presentation/settings_button.dart';
import '../application/sleep_controller.dart';
import '../domain/sleep_night.dart';
import '../domain/sleep_state.dart';
import '../domain/sleep_stats.dart';
import 'sleep_shell.dart';
import 'widgets/alarm_widgets.dart';
import 'widgets/charts.dart';
import 'widgets/night_tile.dart';

const List<String> _commonTags = <String>[
  'caffeine',
  'alcohol',
  'exercise',
  'late meal',
  'stress',
  'screen in bed',
  'ill',
  'away from home',
];

/// Deletes nights and offers Undo for as long as it is possible.
Future<void> deleteWithUndo(
  BuildContext context,
  SleepController controller,
  List<String> ids,
) async {
  try {
    final Future<void> Function() undo = await controller.deleteNights(ids);
    if (!context.mounted) return;
    showSurveyToast(
      context,
      '${nightsLabel(ids.length)} deleted',
      duration: SleepController.undoTime - const Duration(seconds: 1),
      actionLabel: 'UNDO',
      onAction: undo,
    );
  } catch (e) {
    if (context.mounted) showSurveyToast(context, 'Could not delete: $e');
  }
}

/// One night. In the morning it opens by itself and asks how it felt.
class NightScreen extends ConsumerWidget {
  const NightScreen({required this.id, this.morning = false, super.key});
  final String id;
  final bool morning;

  /// Leaves first, so the screen never shows a night that is gone. The toast
  /// is on the messenger above both screens, and so is its Undo.
  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    SleepNight n,
  ) async {
    final SleepController c = ref.read(sleepControllerProvider);
    final BuildContext app = rootNavigatorKey.currentContext ?? context;
    context.canPop() ? context.pop() : context.go(AppRoutes.journal);
    await deleteWithUndo(app, c, <String>[n.id]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final AsyncValue<SleepNight?> value = ref.watch(nightProvider(id));
    final SleepNight? n = value.value;
    if (n == null) {
      return Scaffold(
        body: PageBody(
          children: <Widget>[
            const _Back(),
            const SizedBox(height: 40),
            if (!value.isLoading) Text('Night not found', style: s.display(32)),
          ],
        ),
      );
    }
    final int goal = (ref.watch(sleepSnapshotProvider).value?.settings ??
            const SleepSettings())
        .goalMinutes;
    final SleepScore score = SleepStats.score(
      n,
      goal,
      earlier: ref.watch(nightsProvider).value ?? const <SleepNight>[],
    );
    final NightTotals t = n.totals;
    String share(int? minutes) => minutes == null || t.asleep == 0
        ? ''
        : ' · ${(minutes * 100 / t.asleep).round()} %';

    return Scaffold(
      body: PageBody(
        top: 10,
        children: <Widget>[
          Row(
            children: <Widget>[
              const _Back(),
              const Spacer(),
              RoundIconButton(
                icon: Icons.edit_outlined,
                tooltip: 'Edit times',
                filled: true,
                onPressed: () => context.push(AppRoutes.editNight(n.id)),
              ),
              const SizedBox(width: 10),
              RoundIconButton(
                icon: Icons.delete_outline_rounded,
                tooltip: 'Delete night',
                filled: true,
                onPressed: () => _delete(context, ref, n),
              ),
              const SizedBox(width: 10),
              const SettingsButton(),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            morning ? 'Good morning' : isoDateLabelOf(n.end),
            style: s.display(46),
          ),
          Text(
            '${durationLabel(t.asleep)} asleep',
            style: s.display(32, color: s.signal),
          ),
          const SizedBox(height: 22),
          if (n.quality == NightQuality.noMovement)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Panel(
                child: Text(
                  'The phone felt no movement, so it was probably not on the '
                  'mattress. Only the times are counted; no stages are made up.',
                  style: s.sans(14, height: 1.45),
                ),
              ),
            ),
          if (n.movement.isNotEmpty)
            Panel(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: NightChart(night: n),
            ),
          const SizedBox(height: 14),
          _RatePanel(night: n),
          const SizedBox(height: 26),
          const SectionLabel('Figures'),
          const SizedBox(height: 8),
          for (final (String k, String v) in <(String, String)>[
            (
              'In bed',
              '${clockOf(n.start)} – ${clockOf(n.end)}, ${durationLabel(t.inBed)}'
            ),
            ('Asleep', durationLabel(t.asleep)),
            if (t.deep != null)
              ('Deep, estimated', '${durationLabel(t.deep!)}${share(t.deep)}'),
            if (t.light != null)
              (
                'Light, estimated',
                '${durationLabel(t.light!)}${share(t.light)}'
              ),
            if (n.stages.isNotEmpty) ...<(String, String)>[
              ('Fell asleep after', durationLabel(t.latency)),
              ('Long awakenings', '${t.awakenings}'),
            ],
            if (t.snoring != null) ('Snoring', durationLabel(t.snoring!)),
          ])
            _Figure(k, v),
          const SizedBox(height: 26),
          SectionLabel(
            'Score',
            trailing: Text(
              '${score.value} / 100',
              style: s.mono(11, color: s.ink),
            ),
          ),
          const SizedBox(height: 8),
          for (final ScorePart p in score.parts) _PartRow(p),
          if (n.sounds.isNotEmpty) ...<Widget>[
            const SizedBox(height: 26),
            SectionLabel('Sounds', trailing: Text('${n.sounds.length}')),
            const SizedBox(height: 6),
            _Clips(night: n),
          ],
          const SizedBox(height: 28),
          Text(
            'Stages are estimated from movement. This is not a medical device.',
            style: s.sans(12.5, weight: FontWeight.w400, color: s.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _Back extends StatelessWidget {
  const _Back();

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: RoundIconButton(
          icon: Icons.arrow_back_rounded,
          tooltip: 'Back',
          filled: true,
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(AppRoutes.home),
        ),
      );
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: s.hairline)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(label, style: s.sans(14.5, color: s.inkMuted)),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: s.sans(14.5, weight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PartRow extends StatelessWidget {
  const _PartRow(this.part);
  final ScorePart part;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    part.label,
                    style: s.sans(14.5, weight: FontWeight.w600),
                  ),
                ),
                Text('${part.points} / ${part.max}', style: s.mono(11)),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: part.points / part.max,
              minHeight: 5,
              color: s.ink,
              borderRadius: BorderRadius.circular(4),
            ),
            const SizedBox(height: 5),
            Text(
              part.detail,
              style: s.sans(12.5, weight: FontWeight.w400, color: s.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _RatePanel extends ConsumerStatefulWidget {
  const _RatePanel({required this.night});
  final SleepNight night;

  @override
  ConsumerState<_RatePanel> createState() => _RatePanelState();
}

class _RatePanelState extends ConsumerState<_RatePanel> {
  late final TextEditingController _note =
      TextEditingController(text: widget.night.note);
  late SleepNight _night = widget.night;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(SleepNight n) {
    setState(() => _night = n);
    return ref.read(sleepRepositoryProvider).saveSummary(
          // Totals may have changed meanwhile (Fix times): take the latest.
          widget.night.copyWith(rating: n.rating, tags: n.tags, note: n.note),
        );
  }

  Future<void> _addTag() async {
    final TextEditingController text = TextEditingController();
    final String? tag = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('New tag'),
        content: TextField(
          controller: text,
          autofocus: true,
          maxLength: 24,
          onSubmitted: (String v) => Navigator.of(context).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(text.text),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    final String clean = SleepController.cleanTag(tag ?? '');
    if (clean.isEmpty || _night.tags.contains(clean)) return;
    await _save(_night.copyWith(tags: <String>[..._night.tags, clean]));
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final Set<String> tags = <String>{..._night.tags, ..._commonTags};
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('How do you feel?', style: s.sans(16, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              for (int i = 1; i <= 5; i++)
                Flexible(
                  child: IconButton(
                    tooltip: '$i of 5',
                    onPressed: () => _save(
                      _night.copyWith(rating: _night.rating == i ? 0 : i),
                    ),
                    icon: Icon(
                      i <= _night.rating
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 30,
                      color: i <= _night.rating ? s.signal : s.inkFaint,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: <Widget>[
              for (final String t in tags)
                ChoicePill(
                  label: t,
                  selected: _night.tags.contains(t),
                  onTap: () => _save(
                    _night.copyWith(
                      tags: _night.tags.contains(t)
                          ? (List<String>.of(_night.tags)..remove(t))
                          : <String>[..._night.tags, t],
                    ),
                  ),
                ),
              ChoicePill(label: '+ Tag', onTap: _addTag),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _note,
            minLines: 1,
            maxLines: 4,
            decoration:
                const InputDecoration(hintText: 'A dream, a noise, a reason'),
            onChanged: (String v) => _save(_night.copyWith(note: v)),
          ),
        ],
      ),
    );
  }
}

class _Clips extends ConsumerStatefulWidget {
  const _Clips({required this.night});
  final SleepNight night;

  @override
  ConsumerState<_Clips> createState() => _ClipsState();
}

class _ClipsState extends ConsumerState<_Clips> {
  AudioPlayer? _player;
  SoundEvent? _playing;
  bool _all = false;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _remove(SoundEvent e) async {
    if (_playing == e) await _player?.stop();
    try {
      final Future<void> Function() undo = await ref
          .read(sleepControllerProvider)
          .deleteSound(widget.night.id, e);
      if (!mounted) return;
      showSurveyToast(
        context,
        '${e.kind.label} at ${clockOf(e.at)} deleted',
        duration: SleepController.undoTime - const Duration(seconds: 1),
        actionLabel: 'UNDO',
        onAction: undo,
      );
    } catch (error) {
      if (mounted) showSurveyToast(context, 'Could not delete: $error');
    }
  }

  Future<void> _toggle(SoundEvent e) async {
    final AudioPlayer player = _player ??= AudioPlayer();
    if (_playing == e) {
      await player.stop();
      if (mounted) setState(() => _playing = null);
      return;
    }
    setState(() => _playing = e);
    try {
      await player.setFilePath(e.clipPath!);
      await player.play();
      await player.stop();
    } catch (_) {
      if (mounted) showSurveyToast(context, 'This clip cannot be played.');
    }
    if (mounted && _playing == e) setState(() => _playing = null);
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final List<SoundEvent> sounds = widget.night.sounds;
    final List<SoundEvent> shown = _all ? sounds : sounds.take(8).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final SoundEvent e in shown)
          Row(
            children: <Widget>[
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  child: Text(
                    '${clockOf(e.at)}  ${e.kind.label}, '
                    '${e.duration.inSeconds < 1 ? 1 : e.duration.inSeconds} s',
                    style: s.sans(14.5),
                  ),
                ),
              ),
              if (e.clipPath != null && File(e.clipPath!).existsSync())
                IconButton(
                  tooltip: _playing == e ? 'Stop' : 'Play',
                  onPressed: () => _toggle(e),
                  icon: Icon(
                    _playing == e
                        ? Icons.stop_rounded
                        : Icons.play_arrow_rounded,
                    color: s.signal,
                  ),
                ),
              IconButton(
                tooltip: 'Delete ${e.kind.label} at ${clockOf(e.at)}',
                onPressed: () => _remove(e),
                icon: Icon(Icons.close_rounded, size: 20, color: s.inkMuted),
              ),
            ],
          ),
        if (!_all && sounds.length > shown.length)
          TextButton(
            onPressed: () => setState(() => _all = true),
            child: Text('Show all ${sounds.length}'),
          ),
      ],
    );
  }
}
