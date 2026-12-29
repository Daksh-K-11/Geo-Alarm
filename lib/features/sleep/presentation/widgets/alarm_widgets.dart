import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/theme/survey.dart';
import '../../../../core/ui/controls.dart';
import '../../../../core/ui/elements.dart';
import '../../../../providers/app_providers.dart';
import '../../../../services/permission_service.dart';
import '../../../settings/application/readiness.dart';
import '../../../settings/application/settings_controller.dart';
import '../../../settings/presentation/permissions_screen.dart';
import '../../application/sleep_controller.dart';
import '../../domain/sleep_engine.dart';
import '../../domain/sleep_night.dart';
import '../../domain/sleep_state.dart';
import '../../domain/wake_alarm.dart';
import 'app_widgets.dart';
import 'charts.dart';

/// `in 7 h 20`, `now`.
String untilLabel(DateTime at, DateTime now) {
  final int m = (at.difference(now).inSeconds / 60).ceil();
  if (m <= 0) return 'now';
  if (m >= 48 * 60) return 'in ${m ~/ 1440} days';
  return 'in ${durationLabel(m)}';
}

/// What Tonight and Alarms both do with an alarm. Commands that fail say so:
/// nothing may look set when it is not.
mixin AlarmActions<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  SleepEngine get engine => ref.read(sleepEngineProvider);

  Future<bool> attempt(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } catch (e) {
      if (mounted) showSurveyToast(context, 'That did not work: $e');
      return false;
    }
  }

  Future<void> deleteAlarm(WakeAlarm a) async {
    if (!await attempt(() => engine.deleteAlarm(a.id)) || !mounted) return;
    showSurveyToast(
      context,
      '${a.isReminder || a.isApp ? a.title : a.time} deleted',
      actionLabel: 'UNDO',
      onAction: () => attempt(() => engine.saveAlarm(a)),
    );
  }

  Future<void> _toggle(WakeAlarm a, bool on) async {
    if (on && a.isApp && !await ensureAppAccess(context, ref)) return;
    final DateTime now = DateTime.now();
    final WakeAlarm next = a.switched(on: on, now: now);
    if (!await attempt(() => engine.saveAlarm(next)) || !on || !mounted) return;
    final DateTime? at = next.nextRing(now);
    if (at != null) showSurveyToast(context, 'Rings ${untilLabel(at, now)}');
    await guideToPermissions(
      context,
      ref,
      a.isApp ? Feature.app : Feature.alarm,
    );
  }

  Widget alarmRow(WakeAlarm a) => a.isApp
      ? AppAlarmRow(
          alarm: a,
          onTap: () => context.push(AppRoutes.editWake(a.id)),
          onToggle: (bool on) => _toggle(a, on),
          onDelete: () => deleteAlarm(a),
        )
      : AlarmRow(
          alarm: a,
          onTap: () => context.push(AppRoutes.editWake(a.id)),
          onToggle: (bool on) => _toggle(a, on),
          onSkip: () => attempt(() => engine.skipNext(a.id)),
          onUnskip: () =>
              attempt(() => engine.saveAlarm(a.copyWith(skipUntil: 0))),
          onDelete: () => deleteAlarm(a),
        );

  Widget snoozeNotice(SnoozeState z) => NoticeCard(
        title: 'Snoozed until ${clockOf(z.until)}',
        body: z.alarm.title,
        action: z.alarm.isReminder
            ? 'Done'
            : z.alarm.isWake
                ? "I'm up"
                : 'Stop',
        onTap: () async {
          // The puzzle cannot be dodged by snoozing first.
          if (z.alarm.puzzle != WakePuzzle.none) {
            final bool? solved = await context.push<bool>(
              AppRoutes.puzzle(z.alarm.puzzle.name, z.alarm.puzzleLevel),
            );
            if (solved != true) return;
          }
          await attempt(() => engine.stopSnoozed(z.alarm.id));
        },
      );
}

/// A selectable pill, also used as a plain button.
class ChoicePill extends StatelessWidget {
  const ChoicePill({
    required this.label,
    required this.onTap,
    this.selected = false,
    super.key,
  });
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Semantics(
      selected: selected,
      child: PressScale(
        onTap: onTap,
        semanticLabel: label,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? s.ink : s.raised,
            borderRadius: BorderRadius.circular(30),
          ),
          child: Text(
            label,
            style: s.sans(
              14.5,
              weight: FontWeight.w600,
              color: selected ? s.ground : s.ink,
            ),
          ),
        ),
      ),
    );
  }
}

/// Something that needs an answer, with at most one button.
class NoticeCard extends StatelessWidget {
  const NoticeCard({
    required this.title,
    required this.body,
    this.action,
    this.onTap,
    super.key,
  });
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        borderColor: s.signal.withValues(alpha: 0.5),
        padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: s.sans(16, weight: FontWeight.w600),
                  ),
                  Text(
                    body,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: s.sans(13, color: s.inkMuted),
                  ),
                ],
              ),
            ),
            if (action != null && onTap != null) ...<Widget>[
              const SizedBox(width: 10),
              ChoicePill(label: action!, onTap: onTap!, selected: true),
            ],
          ],
        ),
      ),
    );
  }
}

/// Whatever would keep an alarm from being heard or seen, most serious first.
/// Shows nothing when all is well.
class AlarmHealth extends ConsumerWidget {
  const AlarmHealth({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PermissionStatusSnapshot? p =
        ref.watch(permissionStatusProvider).value;
    final SleepSnapshot? snap = ref.watch(sleepSnapshotProvider).value;
    final PermissionService service = ref.read(permissionServiceProvider);
    Future<void> fix(Future<void> Function() action) async {
      await action();
      ref
        ..invalidate(permissionStatusProvider)
        ..invalidate(sleepSnapshotProvider);
    }

    if (snap != null && !snap.exact) {
      return NoticeCard(
        title: 'Alarms may ring late',
        body: 'Allow "Alarms & reminders" so they ring at the exact minute.',
        action: 'Fix',
        onTap: () =>
            fix(() => service.fixPermission(Permission.scheduleExactAlarm)),
      );
    }
    if (snap != null && snap.silenced) {
      return const NoticeCard(
        title: 'Total silence is on',
        body: 'This Do Not Disturb mode mutes alarms too. Choose "Alarms '
            'only" or "Priority only" instead, and they ring.',
      );
    }
    if (p != null && !p.notifications) {
      return NoticeCard(
        title: 'Notifications are off',
        body: 'It rings, but there is no Stop button outside the app.',
        action: 'Fix',
        onTap: () => fix(() => service.fixPermission(Permission.notification)),
      );
    }
    if (p != null && !p.fullScreenIntent) {
      return NoticeCard(
        title: 'Full-screen alarms are off',
        body: 'It rings, but the alarm will not open over the lock screen.',
        action: 'Fix',
        onTap: () => fix(service.requestFullScreenIntentPermission),
      );
    }
    return const SizedBox.shrink();
  }
}

/// One alarm or reminder in a list: tap to edit, swipe left to delete.
class AlarmRow extends StatelessWidget {
  const AlarmRow({
    required this.alarm,
    required this.onTap,
    required this.onToggle,
    required this.onSkip,
    required this.onUnskip,
    required this.onDelete,
    super.key,
  });
  final WakeAlarm alarm;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback onSkip;
  final VoidCallback onUnskip;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final WakeAlarm a = alarm;
    final DateTime now = DateTime.now();
    final bool skipping =
        a.enabled && a.repeats && a.skipUntil > now.millisecondsSinceEpoch;
    final bool on = a.enabled && !skipping && a.nextRing(now) != null;
    final List<String> facts = <String>[
      a.daysLabel,
      if (a.onlyInLightSleep)
        'Only in light sleep'
      else if (a.isWake && a.smartMinutes > 0)
        'Smart ${a.smartMinutes} min',
      if (a.puzzle != WakePuzzle.none) a.puzzle.label,
      if (a.output != RingOutput.speaker) a.output.label,
      if (a.insist && a.isReminder) 'Until done',
    ];
    return Dismissible(
      key: ValueKey<String>('wake-${a.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        child: Icon(Icons.delete_outline_rounded, color: s.signal),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: s.hairline)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: PressScale(
                    onTap: onTap,
                    semanticLabel:
                        'Edit ${a.time} ${a.label} ${facts.join(', ')}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          a.time,
                          style: s.display(40, color: on ? s.ink : s.inkFaint),
                        ),
                        if (a.label.isNotEmpty)
                          Text(
                            a.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: s.sans(
                              15.5,
                              weight: FontWeight.w600,
                              color: on ? s.ink : s.inkMuted,
                            ),
                          ),
                        Text(
                          facts.join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: s.sans(13.5, color: s.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                PillSwitch(
                  value: a.enabled,
                  semanticLabel: '${a.title} ${a.time}',
                  onChanged: onToggle,
                ),
              ],
            ),
            if (a.enabled && a.repeats && a.nextAt != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: skipping ? onUnskip : onSkip,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    skipping
                        ? 'Skipping one · back ${WakeAlarm.dayNames[a.nextAt!.weekday - 1]} ${clockOf(a.nextAt!)} · Undo'
                        : 'Skip ${WakeAlarm.dayNames[a.nextAt!.weekday - 1]}',
                    style: s.sans(
                      13,
                      weight: FontWeight.w600,
                      color: skipping ? s.caution : s.signal,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
