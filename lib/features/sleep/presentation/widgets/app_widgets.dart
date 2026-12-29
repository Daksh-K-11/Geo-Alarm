import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/theme/survey.dart';
import '../../../../core/ui/controls.dart';
import '../../../../core/ui/elements.dart';
import '../../../../core/ui/info.dart';
import '../../../../core/utils/time_format.dart';
import '../../application/sleep_controller.dart';
import '../../domain/app_trigger.dart';
import '../../domain/wake_alarm.dart';
import 'explanations.dart';

final installedAppsProvider = FutureProvider.autoDispose<List<InstalledApp>>(
  (Ref ref) => ref.watch(sleepEngineProvider).installedApps(),
);

final appIconProvider = FutureProvider.family<Uint8List?, String>(
  (Ref ref, String package) => ref.watch(sleepEngineProvider).appIcon(package),
);

/// Asks for what app alarms need, explaining it first. True when they can
/// ring; at once if everything is already in place.
Future<bool> ensureAppAccess(BuildContext context, WidgetRef ref) async {
  final AppAccess access =
      ref.read(sleepSnapshotProvider).value?.appAccess ?? const AppAccess();
  if (access.ready) return true;
  return await context.push<bool>(AppRoutes.appAccess) ?? false;
}

/// The icon of an app, or its first letter until (or unless) there is one.
class AppIcon extends ConsumerWidget {
  const AppIcon(this.package, this.name, {this.size = 48, super.key});
  final String package;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final Uint8List? png =
        package.isEmpty ? null : ref.watch(appIconProvider(package)).value;
    final String letter =
        name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: png != null
            ? Image.memory(
                png,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: s.raised,
                  borderRadius: BorderRadius.circular(size * 0.28),
                ),
                child: Center(
                  child: Text(
                    letter,
                    textScaler: TextScaler.noScaling,
                    style: s.display(size * 0.5, color: s.inkMuted),
                  ),
                ),
              ),
      ),
    );
  }
}

/// One app alarm in the list: tap to edit, swipe left to delete.
class AppAlarmRow extends StatelessWidget {
  const AppAlarmRow({
    required this.alarm,
    required this.onTap,
    required this.onToggle,
    required this.onDelete,
    super.key,
  });
  final WakeAlarm alarm;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  static String _rang(DateTime at, DateTime now) {
    final String time = clockLabel(at.hour, at.minute);
    final DateTime day = DateTime(at.year, at.month, at.day);
    return day == DateTime(now.year, now.month, now.day)
        ? 'Rang today, $time'
        : 'Rang ${WakeAlarm.dateLabel(at, now)}, $time';
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final WakeAlarm a = alarm;
    final AppTrigger t = a.trigger!;
    final bool on = a.enabled && !a.appMissing;
    final String what = '${t.what[0].toUpperCase()}${t.what.substring(1)}';
    final String facts = <String>[
      if (a.label.isNotEmpty) t.name,
      if (t.calls) 'Calls too',
      if (t.never.isNotEmpty)
        '${t.never[0].toUpperCase()}${t.never.substring(1)}',
      if (a.days.isNotEmpty) a.daysLabel,
      if (!t.allDay) t.hours,
      if (t.once) 'Once',
      if (a.puzzle != WakePuzzle.none) a.puzzle.label,
      if (a.output != RingOutput.speaker) a.output.label,
    ].join(' · ');
    return Dismissible(
      key: ValueKey<String>('app-${a.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        child: Icon(Icons.delete_outline_rounded, color: s.signal),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: s.hairline)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: PressScale(
                onTap: onTap,
                semanticLabel: 'Edit ${a.title}. $what. $facts',
                child: Row(
                  children: <Widget>[
                    Opacity(
                      opacity: on ? 1 : 0.45,
                      child: AppIcon(t.package, t.name),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            a.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style:
                                s.display(26, color: on ? s.ink : s.inkFaint),
                          ),
                          Text(
                            what,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: s.sans(
                              14.5,
                              weight: FontWeight.w600,
                              color: on ? s.ink : s.inkMuted,
                            ),
                          ),
                          if (facts.isNotEmpty)
                            Text(
                              facts,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: s.sans(13.5, color: s.inkMuted),
                            ),
                          if (a.appMissing)
                            Text(
                              'This app is not on the phone.',
                              style: s.sans(13.5, color: s.caution),
                            )
                          else if (a.rangAt != null)
                            Text(
                              _rang(a.rangAt!, DateTime.now()),
                              style: s.sans(13.5, color: s.inkMuted),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            PillSwitch(
              value: a.enabled,
              semanticLabel: a.title,
              onChanged: onToggle,
            ),
          ],
        ),
      ),
    );
  }
}

/// All apps with an icon in the launcher, to pick one. Null if closed.
Future<InstalledApp?> pickApp(BuildContext context) =>
    showModalBottomSheet<InstalledApp>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Survey.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => const FractionallySizedBox(
        heightFactor: 0.92,
        child: _AppPicker(),
      ),
    );

class _AppPicker extends ConsumerStatefulWidget {
  const _AppPicker();

  @override
  ConsumerState<_AppPicker> createState() => _AppPickerState();
}

class _AppPickerState extends ConsumerState<_AppPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final AsyncValue<List<InstalledApp>> apps =
        ref.watch(installedAppsProvider);
    final String q = _query.trim().toLowerCase();
    final List<InstalledApp> found = <InstalledApp>[
      for (final InstalledApp a in apps.value ?? const <InstalledApp>[])
        if (a.name.toLowerCase().contains(q)) a,
    ];
    final double line = MediaQuery.textScalerOf(context).scale(12.5) * 1.3;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text('Which app?', style: s.display(34))),
              RoundIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Close',
                filled: true,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            onChanged: (String v) => setState(() => _query = v),
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Search',
              prefixIcon: Icon(Icons.search_rounded),
            ),
            style: s.sans(16),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: apps.isLoading && !apps.hasValue
                ? Center(child: CircularProgressIndicator(color: s.signal))
                : apps.hasError
                    ? const NoticeText('Could not read the list of apps.')
                    : found.isEmpty
                        ? const NoticeText('No app by that name.')
                        : GridView.builder(
                            padding: const EdgeInsets.only(bottom: 28),
                            gridDelegate:
                                SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 104,
                              mainAxisExtent: 82 + line * 2,
                              crossAxisSpacing: 6,
                            ),
                            itemCount: found.length,
                            itemBuilder: (_, int i) {
                              final InstalledApp a = found[i];
                              return PressScale(
                                onTap: () => Navigator.pop(context, a),
                                semanticLabel: a.name,
                                child: Column(
                                  children: <Widget>[
                                    const SizedBox(height: 10),
                                    AppIcon(a.package, a.name, size: 54),
                                    const SizedBox(height: 7),
                                    Text(
                                      a.name,
                                      maxLines: 2,
                                      textAlign: TextAlign.center,
                                      overflow: TextOverflow.ellipsis,
                                      style: s
                                          .sans(12.5, weight: FontWeight.w500)
                                          .copyWith(height: 1.25),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}

class NoticeText extends StatelessWidget {
  const NoticeText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(text, style: s.sans(15, color: s.inkMuted)),
    );
  }
}

/// Which app, and which of its notifications.
class AppTriggerForm extends StatelessWidget {
  const AppTriggerForm({
    required this.trigger,
    required this.summary,
    required this.onPick,
    required this.onChanged,
    required this.onTry,
    super.key,
  });
  final AppTrigger trigger;

  /// The whole rule in one sentence.
  final String summary;
  final VoidCallback onPick;
  final ValueChanged<AppTrigger> onChanged;

  /// How many notifications of the app are showing, and how many of them
  /// would ring. Null if Android did not answer.
  final Future<(int, int)?> Function() onTry;

  static const Map<AppMatch, IconData> _icons = <AppMatch, IconData>{
    AppMatch.any: Icons.notifications_none_rounded,
    AppMatch.title: Icons.person_outline_rounded,
    AppMatch.words: Icons.short_text_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final AppTrigger t = trigger;
    final bool picked = t.package.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        PressScale(
          onTap: onPick,
          semanticLabel: picked ? '${t.name}. Change app' : 'Choose an app',
          child: Panel(
            padding: const EdgeInsets.all(18),
            borderColor: picked ? null : s.signal,
            child: Row(
              children: <Widget>[
                if (picked)
                  AppIcon(t.package, t.name, size: 60)
                else
                  Icon(Icons.apps_rounded, size: 44, color: s.signal),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        picked ? t.name : 'Choose an app',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: s.display(34),
                      ),
                      Text(
                        picked
                            ? 'Tap to change'
                            : 'Its notifications will ring the alarm',
                        style: s.sans(13.5, color: s.inkMuted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: s.inkFaint),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Semantics(
          liveRegion: true,
          child: Text(
            summary,
            style: s.sans(
              15,
              color: s.signal,
              weight: FontWeight.w600,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: 26),
        const SectionLabel(
          'Which notifications',
          trailing: InfoButton(appAlarmInfo),
        ),
        const SizedBox(height: 14),
        for (final AppMatch m in AppMatch.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ChoiceCard(
              icon: _icons[m]!,
              title: m.label,
              about: m.about,
              selected: m == t.match,
              onTap: () => onChanged(t.copyWith(match: m)),
              child: m == t.match && m != AppMatch.any
                  ? WordsField(
                      key: ValueKey<AppMatch>(m),
                      words: t.words,
                      hint: m == AppMatch.title ? 'Name' : 'Word or phrase',
                      onChanged: (List<String> w) =>
                          onChanged(t.copyWith(words: w)),
                    )
                  : null,
            ),
          ),
        SwitchRow(
          title: 'Calls and meetings too',
          subtitle: t.calls
              ? 'Rings once per call, not when people join or leave.'
              : 'Off: a call stays silent, only messages ring.',
          value: t.calls,
          last: true,
          onChanged: (bool v) => onChanged(t.copyWith(calls: v)),
        ),
        const SizedBox(height: 16),
        Text(
          'But never if it is from',
          style: s.sans(16, weight: FontWeight.w600),
        ),
        Text(
          'Optional. A person, a group or a mail address.',
          style: s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
        ),
        const SizedBox(height: 10),
        WordsField(
          words: t.exceptFrom,
          hint: 'Name',
          onChanged: (List<String> w) => onChanged(t.copyWith(exceptFrom: w)),
        ),
        const SizedBox(height: 22),
        Text(
          'And never if it says',
          style: s.sans(16, weight: FontWeight.w600),
        ),
        Text(
          'Optional. Any of these, exactly as typed, keeps it silent.',
          style: s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
        ),
        const SizedBox(height: 10),
        WordsField(
          words: t.except,
          hint: 'Word or phrase',
          onChanged: (List<String> w) => onChanged(t.copyWith(except: w)),
        ),
        if (picked) ...<Widget>[
          const SizedBox(height: 22),
          _TryIt(trigger: t, onTry: onTry),
        ],
        if (t.package == 'com.google.android.gm') ...<Widget>[
          const SizedBox(height: 12),
          Text(
            'If some mails do not ring: open Gmail, Settings, your account, '
            'Inbox notifications, and switch on "Notify for every message".',
            style: s.sans(
              13,
              weight: FontWeight.w400,
              color: s.inkMuted,
              height: 1.45,
            ),
          ),
        ],
      ],
    );
  }
}

/// Checks the rule against what the app is showing right now, so nobody has
/// to wait for the next message to find out.
class _TryIt extends StatefulWidget {
  const _TryIt({required this.trigger, required this.onTry});
  final AppTrigger trigger;
  final Future<(int, int)?> Function() onTry;

  @override
  State<_TryIt> createState() => _TryItState();
}

class _TryItState extends State<_TryIt> {
  bool _busy = false;
  String? _answer;
  bool _good = false;

  @override
  void didUpdateWidget(_TryIt old) {
    super.didUpdateWidget(old);
    // The answer was about another rule.
    if (!identical(old.trigger, widget.trigger)) _answer = null;
  }

  Future<void> _try() async {
    if (widget.trigger.problem case final String problem) {
      setState(() {
        _good = false;
        _answer = problem;
      });
      return;
    }
    setState(() => _busy = true);
    (int, int)? found;
    try {
      found = await widget.onTry();
    } catch (_) {}
    if (!mounted) return;
    final String app = widget.trigger.name;
    setState(() {
      _busy = false;
      _good = found != null && found.$2 > 0;
      _answer = switch (found) {
        null => 'Android did not answer. Try again in a moment.',
        (0, _) => '$app is not showing a notification right now. Leave one in '
            'the notification bar, then try again.',
        (final int all, 0) => all == 1
            ? 'It would not ring for the one $app is showing.'
            : 'It would ring for none of the $all $app is showing.',
        (1, _) => 'Works: it would ring for the one $app is showing.',
        (final int all, final int hits) =>
          'Works: it would ring for $hits of the $all $app is showing.',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SignalButton(
          label: 'Try it on what is showing now',
          tone: SignalButtonTone.ghost,
          height: 50,
          busy: _busy,
          onPressed: _try,
        ),
        if (_answer case final String answer)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                answer,
                style: s.sans(14.5, color: _good ? s.live : s.caution),
              ),
            ),
          ),
      ],
    );
  }
}

/// Words as removable pills with a field to add more. What is typed counts
/// at once, so nobody loses a word by not pressing "add".
class WordsField extends StatefulWidget {
  const WordsField({
    required this.words,
    required this.hint,
    required this.onChanged,
    super.key,
  });
  final List<String> words;
  final String hint;
  final ValueChanged<List<String>> onChanged;

  @override
  State<WordsField> createState() => _WordsFieldState();
}

class _WordsFieldState extends State<WordsField> {
  final TextEditingController _field = TextEditingController();
  final FocusNode _focus = FocusNode();
  late List<String> _pills = List<String>.of(widget.words);

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _tell() {
    final String typed = _field.text.trim();
    widget.onChanged(<String>[
      ..._pills,
      if (typed.isNotEmpty && !_pills.contains(typed)) typed,
    ]);
  }

  void _add() {
    final String typed = _field.text.trim();
    if (typed.isEmpty) return;
    setState(() {
      if (!_pills.contains(typed)) _pills = <String>[..._pills, typed];
      _field.clear();
    });
    _tell();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (_pills.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final String w in _pills)
                  PressScale(
                    onTap: () {
                      setState(
                        () => _pills = <String>[
                          for (final String o in _pills)
                            if (o != w) o,
                        ],
                      );
                      _tell();
                    },
                    semanticLabel: 'Remove $w',
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsets.fromLTRB(16, 10, 11, 10),
                      decoration: BoxDecoration(
                        color: s.ink,
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              w,
                              style: s.sans(
                                14.5,
                                weight: FontWeight.w600,
                                color: s.ground,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(Icons.close_rounded, size: 17, color: s.ground),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (_pills.length < AppTrigger.maxWords)
          TextField(
            controller: _field,
            focusNode: _focus,
            maxLength: 60,
            onChanged: (_) => setState(_tell),
            onEditingComplete: _add,
            decoration: InputDecoration(
              hintText: _pills.isEmpty ? widget.hint : 'Add another',
              counterText: '',
              suffixIcon: _field.text.trim().isEmpty
                  ? null
                  : IconButton(
                      icon: Icon(Icons.add_circle_rounded, color: s.signal),
                      tooltip: 'Add',
                      onPressed: _add,
                    ),
            ),
            style: s.sans(16),
          ),
      ],
    );
  }
}
