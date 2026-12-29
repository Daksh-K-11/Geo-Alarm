import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/ui/info.dart';
import '../../../providers/app_providers.dart';
import '../../../services/audio_service.dart';
import '../../../services/vibration_service.dart';
import '../../alarms/domain/alarm.dart';
import '../../alarms/domain/alarm_enums.dart' as tones;
import '../../alarms/presentation/widgets/ringtone_selector.dart';
import '../../alarms/presentation/widgets/vibration_selector.dart';
import '../../settings/application/readiness.dart';
import '../../settings/presentation/permissions_screen.dart';
import '../../settings/presentation/settings_button.dart';
import '../application/sleep_controller.dart';
import '../domain/app_trigger.dart';
import '../domain/sleep_state.dart';
import '../domain/wake_alarm.dart';
import 'sleep_shell.dart';
import 'widgets/alarm_widgets.dart';
import 'widgets/app_widgets.dart';
import 'widgets/explanations.dart';

/// Create or edit a wake alarm, an alarm, a reminder or an app alarm; each shows only what
/// makes sense for it. Nothing is saved until Save.
class WakeEditorScreen extends ConsumerStatefulWidget {
  const WakeEditorScreen({
    this.alarmId,
    this.kind = AlarmKind.wake,
    this.minutes,
    super.key,
  });
  final String? alarmId;

  /// For a new one: what it is, and how many minutes from now.
  final AlarmKind kind;
  final int? minutes;

  @override
  ConsumerState<WakeEditorScreen> createState() => _WakeEditorScreenState();
}

class _WakeEditorScreenState extends ConsumerState<WakeEditorScreen> {
  final TextEditingController _label = TextEditingController();
  final TextEditingController _note = TextEditingController();
  late final AudioService _audio = ref.read(audioServiceProvider);
  late final VibrationService _vibration = ref.read(vibrationServiceProvider);
  WakeAlarm? _draft;

  /// As it was opened, to notice unsaved changes.
  String _before = '';
  bool _leaving = false;
  bool _previewing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Touch the late fields: dispose must not read ref.
    _audio;
    _vibration;
    if (widget.alarmId == null) {
      _open(_fresh());
    }
  }

  WakeAlarm _fresh() {
    final DateTime now = DateTime.now();
    final WakeAlarm a = WakeAlarm.fresh(widget.kind, const Uuid().v4(), now);
    final int? minutes = widget.minutes;
    if (minutes == null || minutes < 1 || minutes > 1440) return a;
    final DateTime at = now.add(Duration(minutes: minutes));
    return a.copyWith(hour: at.hour, minute: at.minute);
  }

  void _open(WakeAlarm a) {
    _draft = a;
    _label.text = a.label;
    _note.text = a.note;
    _before = jsonEncode(a.toJson());
  }

  /// The draft with what is typed in the fields.
  WakeAlarm get _current => _draft!.copyWith(
        label: _label.text.trim(),
        note: _note.text.trim(),
      );

  bool get _changed => jsonEncode(_current.toJson()) != _before;

  void _leave() {
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.canPop()
          ? context.pop()
          : context.go(_draft!.isWake ? AppRoutes.home : AppRoutes.alarms);
    });
  }

  Future<void> _back() async {
    if (_changed) {
      final bool sure = await showSurveyConfirm(
        context,
        title: 'Leave without saving?',
        message: 'Your changes will be lost.',
        confirmLabel: 'Leave',
        cancelLabel: 'Stay',
      );
      if (!sure || !mounted) return;
    }
    _leave();
  }

  Future<void> _delete(WakeAlarm a) async {
    final bool sure = await showSurveyConfirm(
      context,
      title:
          'Delete ${a.isReminder ? 'this reminder' : a.isApp ? 'this app alarm' : 'the ${a.time} alarm'}?',
      message: 'It will not ring again.',
      confirmLabel: 'Delete',
    );
    if (!sure || !mounted) return;
    try {
      await ref.read(sleepEngineProvider).deleteAlarm(a.id);
      if (mounted) _leave();
    } catch (e) {
      if (mounted) showSurveyToast(context, 'Not deleted: $e');
    }
  }

  Future<void> _pickDate(WakeAlarm a) async {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime old = a.date ?? a.nextRing(now) ?? today;
    final DateTime? d = await showDatePicker(
      context: context,
      initialDate: old.isBefore(today) ? today : old,
      firstDate: today,
      lastDate: DateTime(now.year + 5, now.month, now.day),
    );
    if (d == null) return;
    _set(_draft!.copyWith(date: () => d, days: const <int>{}));
  }

  @override
  void dispose() {
    _audio.stop();
    _vibration.stop();
    _label.dispose();
    _note.dispose();
    super.dispose();
  }

  void _set(WakeAlarm a) => setState(() => _draft = a);

  Future<void> _pickTime(WakeAlarm a) async {
    final TimeOfDay? t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: a.hour, minute: a.minute),
    );
    if (t != null) _set(_draft!.copyWith(hour: t.hour, minute: t.minute));
  }

  Future<void> _pickApp() async {
    if (!await ensureAppAccess(context, ref) || !mounted) return;
    final InstalledApp? app = await pickApp(context);
    if (app == null || !mounted) return;
    _set(
      _draft!.copyWith(
        trigger:
            _draft!.trigger!.copyWith(package: app.package, name: app.name),
      ),
    );
  }

  Future<void> _pickHours(AppTrigger t) async {
    Future<int?> ask(String help, int minutes) async {
      final TimeOfDay? at = await showTimePicker(
        context: context,
        helpText: help,
        initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      );
      return at == null ? null : at.hour * 60 + at.minute;
    }

    final int? from = await ask('From', t.from ?? 22 * 60);
    if (from == null || !mounted) return;
    final int? to = await ask('Until', t.to ?? 7 * 60);
    if (to == null || !mounted) return;
    _set(
      _draft!.copyWith(
        trigger: _draft!.trigger!.copyWith(hours: () => (from, to)),
      ),
    );
  }

  /// The whole rule of an app alarm in one sentence.
  static String _sentence(WakeAlarm a) {
    final AppTrigger t = a.trigger!;
    if (t.problem case final String problem) return problem;
    final String when = <String>[
      if (a.days.isNotEmpty) a.daysLabel,
      if (!t.allDay) t.hours,
    ].join(', ');
    return 'Rings for '
        '${t.match == AppMatch.any ? t.what : 'notifications ${t.what}'}'
        '${t.calls ? ', calls too' : ''}'
        '${t.never.isEmpty ? '' : ', ${t.never}'}'
        '${when.isEmpty ? '' : ' · $when'}.';
  }

  Future<void> _preview(WakeAlarm a) async {
    setState(() => _previewing = true);
    try {
      await _audio.preview(
        Alarm(
          id: 'preview',
          title: '',
          latitude: 0,
          longitude: 0,
          createdAt: DateTime.now(),
          ringtoneSource: a.toneSource,
          ringtoneName: a.toneName,
          ringtonePath: a.tonePath,
          ringInEarphones: a.output != RingOutput.speaker,
        ),
      );
      await Future<void>.delayed(AudioService.previewDuration);
    } catch (_) {
      if (mounted) showSurveyToast(context, 'Could not play that sound.');
    }
    if (mounted) setState(() => _previewing = false);
  }

  Future<void> _stopPreview() async {
    await _audio.stop();
    if (mounted) setState(() => _previewing = false);
  }

  Future<void> _save() async {
    final WakeAlarm a = _current;
    if (a.isApp) {
      if (a.trigger!.problem case final String problem) {
        showSurveyToast(context, problem);
        return;
      }
      if (!await ensureAppAccess(context, ref)) {
        if (mounted) {
          showSurveyToast(context, 'Not saved: it could not ring yet.');
        }
        return;
      }
      if (!mounted) return;
    } else if (a.nextRing(DateTime.now()) == null) {
      showSurveyToast(context, 'That moment has passed. Pick another.');
      return;
    }
    setState(() => _saving = true);
    try {
      final WakeAlarm saved = a.copyWith(enabled: true, skipUntil: 0);
      await ref.read(sleepEngineProvider).saveAlarm(saved);
      // Asked only once the alarm is safe: the question can stay open while
      // the app is closed or the phone dies.
      try {
        await Permission.notification.request();
      } catch (_) {}
      if (!mounted) return;
      final DateTime? next = saved.nextRing(DateTime.now());
      if (a.isApp) {
        showSurveyToast(context, 'Waiting for ${a.trigger!.name}');
      } else if (next != null) {
        showSurveyToast(context, 'Rings ${untilLabel(next, DateTime.now())}');
      }
      // Saved, but would it be heard and seen? If not, the next screen is
      // the one that puts it right.
      if (await guideToPermissions(
        context,
        ref,
        a.isApp ? Feature.app : Feature.alarm,
        replace: true,
      )) {
        return;
      }
      if (mounted) _leave();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSurveyToast(context, 'Not saved: $e');
    }
  }

  List<Widget> _appRule(Survey s, WakeAlarm a) {
    final AppTrigger t = a.trigger!;
    void change(AppTrigger next) => _set(_draft!.copyWith(trigger: next));
    return <Widget>[
      AppTriggerForm(
        trigger: t,
        summary: _sentence(a),
        onPick: _pickApp,
        onChanged: change,
        onTry: () => ref.read(sleepEngineProvider).tryAppAlarm(_current),
      ),
      const SizedBox(height: 28),
      const SectionLabel('Only at these times'),
      const SizedBox(height: 14),
      _days(a),
      const SizedBox(height: 8),
      Text(
        a.days.isEmpty ? 'Every day. Pick days to limit it.' : a.daysLabel,
        style: s.sans(13, color: s.inkMuted),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          ChoicePill(
            label: 'All day',
            selected: t.allDay,
            onTap: () => change(t.copyWith(hours: () => null)),
          ),
          ChoicePill(
            label: t.allDay ? 'Between…' : t.hours,
            selected: !t.allDay,
            onTap: () => _pickHours(t),
          ),
        ],
      ),
      const SizedBox(height: 28),
      const SectionLabel('After it rang'),
      _title(
        s,
        'Stay quiet for',
        'So ten messages in a row do not ring ten times.',
      ),
      _rail(
        const <int, String>{
          0: 'Off',
          1: '1 m',
          5: '5 m',
          15: '15 m',
          60: '1 h',
        },
        t.gapMinutes,
        (int v) => change(t.copyWith(gapMinutes: v)),
      ),
      const SizedBox(height: 6),
      SwitchRow(
        title: 'Only once',
        subtitle: 'Switches itself off after it rang.',
        value: t.once,
        last: true,
        onChanged: (bool v) => change(t.copyWith(once: v)),
      ),
    ];
  }

  Widget _title(Survey s, String text, String about) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(text, style: s.sans(16, weight: FontWeight.w600)),
            Text(
              about,
              style: s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
            ),
          ],
        ),
      );

  Widget _rail(Map<int, String> options, int value, ValueChanged<int> set) =>
      RailSelector<int>(
        options: <RailOption<int>>[
          for (final MapEntry<int, String> e in options.entries)
            RailOption<int>(e.key, e.value),
        ],
        value: value,
        onChanged: set,
      );

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    if (_draft == null) {
      final SleepSnapshot? snap = ref.watch(sleepSnapshotProvider).value;
      if (snap == null) return const Scaffold(body: SizedBox.shrink());
      _open(
        snap.alarms
                .where((WakeAlarm a) => a.id == widget.alarmId)
                .firstOrNull ??
            _fresh(),
      );
    }
    final WakeAlarm a = _draft!;
    final DateTime? next = a.nextRing(DateTime.now());

    final bool silent = a.toneSource == tones.RingtoneSource.none;

    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (bool popped, _) {
        if (!popped) _back();
      },
      child: Scaffold(
        body: PageBody(
          top: 10,
          header: Row(
            children: <Widget>[
              RoundIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                filled: true,
                onPressed: _back,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    if (widget.alarmId != null) ...<Widget>[
                      RoundIconButton(
                        icon: Icons.delete_outline_rounded,
                        tooltip: 'Delete',
                        filled: true,
                        onPressed: () => _delete(a),
                      ),
                      const SizedBox(width: 10),
                    ],
                    const SettingsButton(),
                    const SizedBox(width: 10),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 130),
                        child: SignalButton(
                          label: 'Save',
                          height: 48,
                          busy: _saving,
                          onPressed: _save,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          children: <Widget>[
            const SizedBox(height: 8),
            Text(
              switch (a.kind) {
                AlarmKind.wake => 'WAKE ALARM',
                AlarmKind.alarm => 'ALARM',
                AlarmKind.reminder => 'REMINDER',
                AlarmKind.app => 'APP ALARM',
              },
              style: s.mono(11),
            ),
            if (a.isReminder) ...<Widget>[
              const SizedBox(height: 10),
              _labelField(s, 'Remind me to…'),
            ],
            const SizedBox(height: 8),
            if (a.isApp)
              ..._appRule(s, a)
            else ...<Widget>[
              PressScale(
                onTap: () => _pickTime(a),
                semanticLabel: 'Time ${a.time}. Change',
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(a.time, style: s.display(96)),
                ),
              ),
              Text(
                next == null
                    ? 'That moment has passed. Pick another day or time.'
                    : 'Rings ${untilLabel(next, DateTime.now())}',
                style: s.sans(15, color: s.signal, weight: FontWeight.w600),
              ),
              const SizedBox(height: 18),
              _days(a),
              const SizedBox(height: 8),
              Text(
                a.date != null
                    ? 'Rings once, on this day.'
                    : a.days.isEmpty
                        ? 'Rings once. Pick days to repeat, or one date.'
                        : a.daysLabel,
                style: s.sans(13, color: s.inkMuted),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  ChoicePill(
                    label: a.date == null
                        ? 'On a date'
                        : WakeAlarm.dateLabel(a.date!, DateTime.now()),
                    selected: a.date != null,
                    onTap: () => _pickDate(a),
                  ),
                  if (a.date != null)
                    ChoicePill(
                      label: 'No date',
                      onTap: () => _set(a.copyWith(date: () => null)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            if (!a.isReminder) _labelField(s, 'Label (optional)'),
            if (!a.isWake) ...<Widget>[
              const SizedBox(height: 10),
              TextField(
                controller: _note,
                maxLength: 300,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Note, shown when it rings (optional)',
                  counterText: '',
                ),
                style: s.sans(16),
              ),
            ],
            const SizedBox(height: 28),
            if (a.isWake) ...<Widget>[
              const SectionLabel(
                'Smart wake',
                trailing: InfoButton(smartWakeInfo),
              ),
              _title(
                s,
                'Ring early in light sleep',
                'Up to this long before ${a.time}. Works on nights you track; '
                    'otherwise it rings on time.',
              ),
              _rail(
                const <int, String>{
                  0: 'Off',
                  10: '10 m',
                  20: '20 m',
                  30: '30 m',
                  45: '45 m',
                },
                a.smartMinutes,
                (int v) => _set(a.copyWith(smartMinutes: v)),
              ),
              if (a.smartMinutes > 0) ...<Widget>[
                _title(
                  s,
                  'If light sleep does not come by ${a.time}',
                  'Should it ring all the same?',
                ),
                ChoiceCard(
                  icon: Icons.alarm_on_rounded,
                  title: 'Always ring',
                  about: 'At ${a.time} at the latest.',
                  selected: !a.smartOnly,
                  onTap: () => _set(a.copyWith(smartOnly: false)),
                ),
                const SizedBox(height: 10),
                ChoiceCard(
                  icon: Icons.bedtime_outlined,
                  title: 'Only in light sleep',
                  about: 'Lets you sleep on, and leaves a notice.',
                  selected: a.smartOnly,
                  onTap: () => _set(a.copyWith(smartOnly: true)),
                  child: a.smartOnly
                      ? Text(
                          'It may not ring at all. Do not use it for anything '
                          'you cannot miss.',
                          style: s.sans(13.5, color: s.caution, height: 1.4),
                        )
                      : null,
                ),
                const SizedBox(height: 8),
              ],
              SwitchRow(
                title: 'Sunrise screen',
                subtitle:
                    'The display brightens slowly in warm light as it rings.',
                value: a.sunrise,
                last: true,
                onChanged: (bool v) => _set(a.copyWith(sunrise: v)),
              ),
              const SizedBox(height: 22),
            ],
            SectionLabel(
              switch (a.kind) {
                AlarmKind.wake => 'Getting up',
                AlarmKind.alarm || AlarmKind.app => 'Stopping it',
                AlarmKind.reminder => 'If you do not answer',
              },
            ),
            if (a.isReminder)
              SwitchRow(
                title: 'Keep reminding me',
                subtitle: a.insist
                    ? 'Rings for a minute, then again after each snooze, until '
                        'you press Done or no snoozes are left.'
                    : 'Rings for a minute, then stays as a notification.',
                value: a.insist,
                last: true,
                onChanged: (bool v) => _set(
                  a.copyWith(
                    insist: v,
                    maxSnoozes: v && a.maxSnoozes == 0 ? 5 : a.maxSnoozes,
                  ),
                ),
              )
            else ...<Widget>[
              _title(s, 'Puzzle to stop', a.puzzle.about),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final WakePuzzle p in WakePuzzle.values)
                    ChoicePill(
                      label: p.label,
                      selected: p == a.puzzle,
                      onTap: () => _set(a.copyWith(puzzle: p)),
                    ),
                ],
              ),
              if (a.puzzle != WakePuzzle.none) ...<Widget>[
                const SizedBox(height: 14),
                _rail(
                  const <int, String>{0: 'Easy', 1: 'Medium', 2: 'Hard'},
                  a.puzzleLevel,
                  (int v) => _set(a.copyWith(puzzleLevel: v)),
                ),
                const SizedBox(height: 12),
                SignalButton(
                  label: 'Try it now',
                  tone: SignalButtonTone.ghost,
                  height: 48,
                  onPressed: () => context
                      .push(AppRoutes.puzzle(a.puzzle.name, a.puzzleLevel)),
                ),
              ],
            ],
            const SizedBox(height: 6),
            if (a.isWake)
              SwitchRow(
                title: 'Check I stayed up',
                subtitle:
                    'Asks "Still up?" after 5 minutes. No answer within 3 '
                    'minutes and it rings again.',
                value: a.wakeCheck,
                last: true,
                onChanged: (bool v) => _set(a.copyWith(wakeCheck: v)),
              ),
            _title(
              s,
              'Snoozes allowed',
              'After the last one, only ${a.isReminder ? 'Done' : 'Stop'} is left.',
            ),
            _rail(
              const <int, String>{0: 'None', 1: '1', 2: '2', 3: '3', 5: '5'},
              a.maxSnoozes,
              (int v) => _set(
                a.copyWith(maxSnoozes: v, insist: v == 0 ? false : a.insist),
              ),
            ),
            if (a.maxSnoozes > 0) ...<Widget>[
              _title(s, 'Snooze for', 'Each time.'),
              _rail(
                const <int, String>{
                  5: '5 m',
                  9: '9 m',
                  10: '10 m',
                  15: '15 m',
                  20: '20 m',
                },
                a.snoozeMinutes,
                (int v) => _set(a.copyWith(snoozeMinutes: v)),
              ),
            ],
            const SizedBox(height: 28),
            const SectionLabel('Sound'),
            const SizedBox(height: 6),
            RingtoneSelector(
              choice: RingtoneChoice(
                source: a.toneSource,
                name: a.toneName,
                path: a.tonePath,
              ),
              isPreviewing: _previewing,
              onPreview: () => _preview(a),
              onStopPreview: _stopPreview,
              onChanged: (RingtoneChoice c) async {
                await _stopPreview();
                _set(_draft!.withTone(c.source, c.name, c.path));
              },
            ),
            if (!silent) ...<Widget>[
              _title(s, 'Heard on', a.output.about),
              RailSelector<RingOutput>(
                options: <RailOption<RingOutput>>[
                  for (final RingOutput o in RingOutput.values)
                    RailOption<RingOutput>(o, o.label),
                ],
                value: a.output,
                onChanged: (RingOutput o) async {
                  _set(_draft!.copyWith(output: o));
                  await _stopPreview();
                },
              ),
              if (a.isWake && a.output == RingOutput.earphonesOnly) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  'Earphones slip out and run flat at night. If it matters that '
                  'you wake up, choose "Earphones" instead: it falls back to '
                  'the speaker.',
                  style: s.sans(13.5, color: s.caution, height: 1.4),
                ),
              ],
              if (a.output != RingOutput.speaker)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'In earphones it plays at your media volume, raised to '
                    '40 % if it is lower.',
                    style:
                        s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
                  ),
                ),
            ],
            if (!silent && a.output != RingOutput.earphonesOnly) ...<Widget>[
              _title(
                s,
                a.output == RingOutput.speaker
                    ? 'Volume ${a.volume} %'
                    : 'Volume without earphones ${a.volume} %',
                'Set by the alarm, whatever the phone is at.',
              ),
              Slider(
                value: a.volume.toDouble(),
                min: 10,
                max: 100,
                divisions: 9,
                label: '${a.volume} %',
                onChanged: (double v) => _set(a.copyWith(volume: v.round())),
              ),
            ],
            if (!silent) ...<Widget>[
              _title(
                s,
                'Rise gently over',
                'Vibration joins at the end.',
              ),
              _rail(
                const <int, String>{
                  0: 'Off',
                  30: '30 s',
                  60: '1 m',
                  180: '3 m',
                  300: '5 m',
                },
                a.rampSeconds,
                (int v) => _set(a.copyWith(rampSeconds: v)),
              ),
            ],
            const SizedBox(height: 28),
            const SectionLabel('Vibration'),
            const SizedBox(height: 14),
            VibrationSelector(
              preset: a.vibration,
              onChanged: (tones.VibrationPreset v) {
                _vibration.preview(v);
                _set(a.copyWith(vibration: v));
              },
            ),
            if (silent && a.vibration == tones.VibrationPreset.none)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  'No sound and no vibration: you will only see it.',
                  style: s.sans(13.5, color: s.caution),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _days(WakeAlarm a) => Row(
        children: <Widget>[
          for (int d = 1; d <= 7; d++)
            Expanded(
              child: _DayDot(
                day: d,
                selected: a.days.contains(d),
                onTap: () => _set(
                  a.copyWith(
                    date: () => null,
                    days: a.days.contains(d)
                        ? (Set<int>.of(a.days)..remove(d))
                        : <int>{...a.days, d},
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _labelField(Survey s, String hint) => TextField(
        controller: _label,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint, counterText: ''),
        style: s.sans(16),
      );
}

class _DayDot extends StatelessWidget {
  const _DayDot({
    required this.day,
    required this.selected,
    required this.onTap,
  });
  final int day;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Semantics(
      selected: selected,
      child: PressScale(
        onTap: onTap,
        semanticLabel: WakeAlarm.dayNames[day - 1],
        child: Container(
          height: 46,
          margin: const EdgeInsets.symmetric(horizontal: 2.5),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? s.ink : s.raised,
            borderRadius: BorderRadius.circular(23),
          ),
          child: ExcludeSemantics(
            child: FittedBox(
              child: Text(
                WakeAlarm.dayNames[day - 1].substring(0, 2),
                style: s.sans(
                  14.5,
                  weight: FontWeight.w600,
                  color: selected ? s.ground : s.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
