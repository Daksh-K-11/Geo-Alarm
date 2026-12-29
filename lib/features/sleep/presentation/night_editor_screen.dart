import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../settings/presentation/settings_button.dart';
import '../application/sleep_controller.dart';
import '../domain/sleep_night.dart';
import '../domain/wake_alarm.dart';
import 'sleep_shell.dart';
import 'widgets/charts.dart';

/// Adds a night by hand, or corrects the times of one. Says at once why a
/// night cannot be saved; nothing changes until Save.
class NightEditorScreen extends ConsumerStatefulWidget {
  const NightEditorScreen({this.id, super.key});

  /// Null adds a new night.
  final String? id;

  @override
  ConsumerState<NightEditorScreen> createState() => _NightEditorScreenState();
}

class _NightEditorScreenState extends ConsumerState<NightEditorScreen> {
  SleepNight? _night;
  DateTime? _start;
  DateTime? _end;

  /// Null = the whole time in bed.
  int? _asleep;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.id == null) {
      final DateTime now = DateTime.now();
      _start = DateTime(now.year, now.month, now.day - 1, 23);
      _end = DateTime(now.year, now.month, now.day, 7);
      // Before 7 in the morning, "last night" is the one before.
      if (_end!.isAfter(now)) {
        _start = DateTime(now.year, now.month, now.day - 2, 23);
        _end = DateTime(now.year, now.month, now.day - 1, 7);
      }
    }
  }

  Future<void> _pickDay({required bool start}) async {
    final DateTime old = start ? _start! : _end!;
    final DateTime now = DateTime.now();
    final DateTime? d = await showDatePicker(
      context: context,
      initialDate: old.isAfter(now) ? now : old,
      firstDate: DateTime(2000),
      lastDate: now,
      helpText: start ? 'WENT TO BED ON' : 'WOKE UP ON',
    );
    if (d == null || !mounted) return;
    setState(() {
      final DateTime at =
          DateTime(d.year, d.month, d.day, old.hour, old.minute);
      if (start) {
        _start = at;
      } else {
        // Moving the morning moves the whole night with it.
        _start = DateTime(
          d.year,
          d.month,
          d.day - _nights(_start!, old),
          _start!.hour,
          _start!.minute,
        );
        _end = at;
      }
    });
  }

  static int _nights(DateTime from, DateTime to) =>
      DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays;

  Future<void> _pickTime({required bool start}) async {
    final DateTime old = start ? _start! : _end!;
    final TimeOfDay? t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(old),
      helpText: start ? 'WENT TO SLEEP AT' : 'WOKE UP AT',
    );
    if (t == null || !mounted) return;
    setState(() {
      final DateTime end = _end!;
      if (start) {
        // Bedtime belongs to the morning: later than it means the day before.
        final bool sameDay =
            t.hour * 60 + t.minute < end.hour * 60 + end.minute;
        _start = DateTime(
          end.year,
          end.month,
          end.day - (sameDay ? 0 : 1),
          t.hour,
          t.minute,
        );
      } else {
        _end = DateTime(old.year, old.month, old.day, t.hour, t.minute);
      }
    });
  }

  Future<void> _save(int? asleep) async {
    setState(() => _saving = true);
    final SleepController c = ref.read(sleepControllerProvider);
    try {
      if (_night case final SleepNight n) {
        await c.retime(n, _start!, _end!, asleep: asleep);
        if (mounted) _leave();
      } else {
        final String id = await c.addManual(_start!, _end!, asleep: asleep);
        // On to rating, tags and note.
        if (mounted) context.pushReplacement(AppRoutes.night(id));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSurveyToast(context, 'Not saved: $e');
    }
  }

  void _leave() =>
      context.canPop() ? context.pop() : context.go(AppRoutes.journal);

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    if (widget.id != null && _night == null) {
      final AsyncValue<SleepNight?> value =
          ref.watch(nightProvider(widget.id!));
      final SleepNight? n = value.value;
      if (n == null) {
        return Scaffold(
          body: PageBody(
            top: 10,
            children: <Widget>[
              _Header(onBack: _leave),
              const SizedBox(height: 30),
              if (!value.isLoading)
                Text('Night not found', style: s.display(32)),
            ],
          ),
        );
      }
      _night = n;
      _start = n.start;
      _end = n.end;
      if (n.totals.asleep < n.totals.inBed) _asleep = n.totals.asleep;
    }

    final DateTime start = _start!;
    final DateTime end = _end!;
    final int inBed = end.difference(start).inMinutes;
    // With a recording, sleep is read from it and cannot be typed in.
    final bool recorded = _night?.stages.isNotEmpty ?? false;
    final int asleep = inBed <= 0 ? 0 : (_asleep ?? inBed).clamp(0, inBed);
    final String? problem = SleepController.problemWith(
      start,
      end,
      now: DateTime.now(),
      nights: ref.watch(nightsProvider).value ?? const <SleepNight>[],
      except: widget.id,
    );
    final DateTime now = DateTime.now();

    Widget moment(String label, DateTime at, {required bool start}) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SectionLabel(label),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: PressScale(
                      onTap: () => _pickTime(start: start),
                      semanticLabel: '$label at ${clockOf(at)}. Change',
                      child: Text(clockOf(at), style: s.display(64)),
                    ),
                  ),
                  PressScale(
                    onTap: () => _pickDay(start: start),
                    semanticLabel:
                        '$label on ${WakeAlarm.dateLabel(at, now)}. Change',
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: s.raised,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Text(
                        WakeAlarm.dateLabel(at, now),
                        style: s.sans(14.5, weight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );

    return Scaffold(
      body: PageBody(
        top: 10,
        children: <Widget>[
          _Header(
            onBack: _leave,
            busy: _saving,
            onSave:
                problem == null ? () => _save(recorded ? null : asleep) : null,
          ),
          const SizedBox(height: 18),
          Text(
            widget.id == null ? 'Add a night' : 'Edit night',
            style: s.display(44),
          ),
          const SizedBox(height: 20),
          moment('Went to sleep', start, start: true),
          moment('Woke up', end, start: false),
          if (problem != null)
            Panel(
              borderColor: s.signal,
              child: Text(problem, style: s.sans(15)),
            )
          else if (recorded)
            Text(
              '${durationLabel(inBed)} in bed. How much of it you slept is '
              'worked out again from the recording; time you add counts as '
              'awake.',
              style: s.sans(
                14.5,
                weight: FontWeight.w400,
                color: s.inkMuted,
                height: 1.45,
              ),
            )
          else ...<Widget>[
            SectionLabel(
              'Asleep',
              trailing: Text(
                'OF ${durationLabel(inBed).toUpperCase()}',
                style: s.mono(11),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                RoundIconButton(
                  icon: Icons.remove_rounded,
                  tooltip: '5 minutes less',
                  onPressed: asleep <= 5
                      ? null
                      : () => setState(() => _asleep = asleep - 5),
                ),
                Expanded(
                  child: Text(
                    durationLabel(asleep),
                    textAlign: TextAlign.center,
                    style: s.display(40),
                  ),
                ),
                RoundIconButton(
                  icon: Icons.add_rounded,
                  tooltip: '5 minutes more',
                  onPressed: asleep >= inBed
                      ? null
                      : () => setState(() => _asleep = asleep + 5),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack, this.onSave, this.busy = false});
  final VoidCallback onBack;
  final VoidCallback? onSave;
  final bool busy;

  @override
  Widget build(BuildContext context) => Row(
        children: <Widget>[
          RoundIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Back',
            filled: true,
            onPressed: onBack,
          ),
          const Spacer(),
          const SettingsButton(),
          const SizedBox(width: 10),
          SizedBox(
            width: 130,
            child: SignalButton(
              label: 'Save',
              height: 48,
              busy: busy,
              onPressed: onSave,
            ),
          ),
        ],
      );
}
