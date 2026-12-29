import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../providers/app_providers.dart';
import '../application/sleep_controller.dart';
import '../domain/app_trigger.dart';

/// Google Play's "prominent disclosure" for app alarms: what is read, why and
/// when, agreed to with a tap *before* Android's own switch is opened.
/// Leaving any other way is not consent.
///
/// Pops true once app alarms can ring. With [manage] (from Settings) it stays
/// open and offers to take the consent back.
class AppAccessScreen extends ConsumerStatefulWidget {
  const AppAccessScreen({this.manage = false, super.key});
  final bool manage;

  @override
  ConsumerState<AppAccessScreen> createState() => _AppAccessScreenState();
}

class _AppAccessScreenState extends ConsumerState<AppAccessScreen>
    with WidgetsBindingObserver {
  /// Android's switch was opened from here.
  bool _asked = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(sleepSnapshotProvider);
    }
  }

  void _close(bool ready) {
    if (_done) return;
    _done = true;
    context.canPop() ? context.pop(ready) : context.go(AppRoutes.alarms);
  }

  Future<void> _agree(AppAccess access) async {
    try {
      await ref.read(sleepEngineProvider).setAppConsent(agreed: true);
      if (access.granted) {
        ref.invalidate(sleepSnapshotProvider);
        return;
      }
      final bool opened = await ref.read(sleepEngineProvider).openAppAccess();
      if (!mounted) return;
      if (opened) {
        setState(() => _asked = true);
      } else {
        showSurveyToast(context, 'This phone has no such setting.');
      }
    } catch (e) {
      if (mounted) showSurveyToast(context, 'That did not work: $e');
    }
  }

  Future<void> _withdraw() async {
    try {
      await ref.read(sleepEngineProvider).setAppConsent(agreed: false);
      ref.invalidate(sleepSnapshotProvider);
      if (mounted) {
        showSurveyToast(context, 'Off. No notification is read any more.');
      }
    } catch (e) {
      if (mounted) showSurveyToast(context, 'That did not work: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final AppAccess access =
        ref.watch(sleepSnapshotProvider).value?.appAccess ?? const AppAccess();
    ref.listen(sleepSnapshotProvider, (_, AsyncValue<Object?> next) {
      final bool ready =
          ref.read(sleepSnapshotProvider).value?.appAccess.ready ?? false;
      if (ready && !widget.manage && mounted) _close(true);
    });
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    final double side = readableSide(context);
    final bool stuck = _asked && !access.granted;

    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(icon, size: 21, color: s.signal),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  text,
                  style: s.sans(15, weight: FontWeight.w400, height: 1.45),
                ),
              ),
            ],
          ),
        );

    return Scaffold(
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(side, safe.top + 10, side, 20),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    RoundIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Back',
                      filled: true,
                      onPressed: () => _close(false),
                    ),
                    const Spacer(),
                    if (MediaQuery.sizeOf(context).width > 340)
                      const _Picture(),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  !access.supported
                      ? 'Not on this phone.'
                      : access.ready
                          ? 'App alarms are on.'
                          : 'Let an app ring your alarm.',
                  style: s.display(40),
                ),
                const SizedBox(height: 12),
                if (!access.supported)
                  Text(
                    'Android gives phones with little memory no notification '
                    'access before Android 11. Everything else works.',
                    style: s.sans(16, height: 1.45),
                  )
                else ...<Widget>[
                  Text(
                    '${AppConstants.appName} reads your notifications to ring '
                    'app alarms when an app you chose shows one, even when '
                    '${AppConstants.appName} is closed or not in use.',
                    style: s.sans(17, weight: FontWeight.w600, height: 1.4),
                  ),
                  const SizedBox(height: 20),
                  if (stuck) ...<Widget>[
                    _Stuck(
                      onInfo: ref
                          .read(permissionServiceProvider)
                          .openSystemSettings,
                    ),
                    const SizedBox(height: 18),
                  ],
                  point(
                    Icons.filter_alt_outlined,
                    'Title, sender and text are read only for apps you chose. '
                    'Android\'s switch covers every app, but notifications '
                    'from the others are dropped unread.',
                  ),
                  point(
                    Icons.phone_android_rounded,
                    'They are compared with your alarm on this phone, and '
                    'forgotten at once. Never saved, uploaded, shared or '
                    'sold.',
                  ),
                  point(
                    Icons.apps_rounded,
                    'You pick from the list of apps on this phone. The list '
                    'is not kept or sent; only the apps you pick are saved.',
                  ),
                  point(
                    Icons.toggle_off_outlined,
                    'Only while an app alarm is on, or when you tap "Try '
                    'it". Stop it any time in '
                    'Settings > App alarms.',
                  ),
                  point(
                    Icons.info_outline_rounded,
                    'Android shows every app the same warning next, about '
                    'answering, dismissing and Do Not Disturb too. '
                    '${AppConstants.appName} does none of that.',
                  ),
                  Wrap(
                    spacing: 18,
                    children: <Widget>[
                      _Link(
                        'Privacy policy',
                        () => context.push(AppRoutes.privacy),
                      ),
                      _Link(
                        'Terms of use',
                        () => context.push(AppRoutes.terms),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: s.surface,
              border: Border(top: BorderSide(color: s.hairline)),
            ),
            padding: EdgeInsets.fromLTRB(side, 14, side, safe.bottom + 14),
            child: !access.supported
                ? SignalButton(
                    label: 'Back',
                    height: 52,
                    onPressed: () => _close(false),
                  )
                : access.ready
                    ? SignalButton(
                        label: 'Stop reading notifications',
                        tone: SignalButtonTone.ghost,
                        height: 52,
                        onPressed: _withdraw,
                      )
                    : Row(
                        children: <Widget>[
                          Expanded(
                            flex: 2,
                            child: SignalButton(
                              label: 'Not now',
                              tone: SignalButtonTone.ghost,
                              height: 52,
                              onPressed: () => _close(false),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 3,
                            child: SignalButton(
                              label: 'Agree',
                              height: 52,
                              onPressed: () => _agree(access),
                            ),
                          ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}

/// Another app's notification on the left, the alarm on the right.
class _Picture extends StatelessWidget {
  const _Picture();

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    Widget tile(IconData icon, Color back, Color front) => Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: back,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: front),
        );
    return ExcludeSemantics(
      child: Row(
        children: <Widget>[
          tile(Icons.chat_bubble_outline_rounded, s.raised, s.ink),
          const SizedBox(width: 8),
          SizedBox(width: 44, child: DashedRule(color: s.signal)),
          const SizedBox(width: 8),
          tile(Icons.alarm_rounded, s.signal, s.onSignal),
        ],
      ),
    );
  }
}

/// Back from Android's settings with the switch still off.
class _Stuck extends StatelessWidget {
  const _Stuck({required this.onInfo});
  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Panel(
      borderColor: s.signal.withValues(alpha: 0.5),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Still off', style: s.sans(16, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            'Tap Agree again and switch ${AppConstants.appName} on. If the '
            'switch is grey, open App info, tap ⋮ at the top, choose "Allow '
            'restricted settings", and come back.',
            style: s.sans(
              14,
              weight: FontWeight.w400,
              color: s.inkMuted,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 6),
          _Link('Open App info', onInfo),
        ],
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return PressScale(
      onTap: onTap,
      semanticLabel: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          label,
          style: s.sans(14.5, weight: FontWeight.w600, color: s.signal),
        ),
      ),
    );
  }
}
