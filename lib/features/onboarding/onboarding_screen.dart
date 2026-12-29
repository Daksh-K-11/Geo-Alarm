import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/survey.dart';
import '../../core/ui/contour_backdrop.dart';
import '../../core/ui/controls.dart';
import '../../core/ui/elements.dart';
import '../../core/ui/info.dart';
import '../../providers/app_providers.dart';
import '../settings/application/settings_controller.dart';
import '../sleep/presentation/widgets/explanations.dart';
import 'onboarding_art.dart';

class _PageData {
  const _PageData(this.scene, this.title, this.body, {this.info});
  final OnboardingScene scene;
  final String title;
  final String body;

  /// The small print, behind an "i".
  final Info? info;
}

const List<_PageData> _pages = <_PageData>[
  _PageData(
    OnboardingScene.wake,
    'Wake up\ngently.',
    'Track your night and the alarm can ring early, at a light moment. '
        'The journal shows how you slept.',
  ),
  _PageData(
    OnboardingScene.remind,
    'Alarms for\nthe day, too.',
    'Set alarms and reminders for anything, once or on repeat. They can '
        'ring only in your earphones.',
  ),
  _PageData(
    OnboardingScene.arrive,
    'Nap until\nyour stop.',
    'Pick a place on the map and the alarm rings when you get there.',
  ),
  _PageData(
    OnboardingScene.notified,
    'Let an app\nring it.',
    'Pick an app and what its notification must say, and that rings your '
        'alarm. Optional, and off until you allow it.',
    info: appAlarmInfo,
  ),
  _PageData(
    OnboardingScene.onDevice,
    'What is yours\nstays here.',
    'No account, no ads. Alarms, nights, sounds, notifications and '
        'location stay on your phone. Only the map and place search go online.',
  ),
  _PageData(
    OnboardingScene.ready,
    'Ready when\nyou are.',
    // Google Play's prominent disclosure for background location.
    '${AppConstants.appName} collects location data to ring place alarms '
        'when you arrive, even when the app is closed or not in use. It never '
        'leaves your phone. Everything else works without it.',
  ),
];

/// The first-run introduction: one page for each kind of alarm, one on
/// privacy, minimal words. The last page carries the location disclosure and asks for the two permissions an
/// alarm needs. [replay] (from How it works) only shows it again.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({this.replay = false, super.key});

  final bool replay;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pager = PageController();
  int _index = 0;
  bool _busy = false;

  bool get _last => _index == _pages.length - 1;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _goTo(int page) => _pager.animateToPage(
        page,
        duration: Survey.slow,
        curve: Survey.settle,
      );

  Future<void> _finish({required bool accepted}) async {
    if (_busy) return;
    if (widget.replay) {
      context.canPop() ? context.pop() : context.go(AppRoutes.help);
      return;
    }
    setState(() => _busy = true);
    await ref
        .read(settingsControllerProvider)
        .completeOnboarding(acceptedDisclosure: accepted);
    if (accepted) await ref.read(permissionServiceProvider).requestEssentials();
    ref.invalidate(permissionStatusProvider);
    if (mounted) context.go(AppRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlayFor(s),
      child: Scaffold(
        body: Stack(
          children: <Widget>[
            const Positioned.fill(child: ContourBackdrop(opacity: 0.45)),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1040),
                  child: Column(
                    children: <Widget>[
                      _TopBar(
                        showSkip: !_last,
                        onSkip: () => _goTo(_pages.length - 1),
                      ),
                      Expanded(
                        child: PageView.builder(
                          controller: _pager,
                          itemCount: _pages.length,
                          onPageChanged: (int i) {
                            HapticFeedback.selectionClick();
                            setState(() => _index = i);
                          },
                          itemBuilder: (BuildContext context, int i) => _Page(
                            data: _pages[i],
                            showLegal: i == _pages.length - 1 && !widget.replay,
                          ),
                        ),
                      ),
                      _BottomBar(
                        index: _index,
                        count: _pages.length,
                        last: _last,
                        replay: widget.replay,
                        busy: _busy,
                        onNext: () => _goTo(_index + 1),
                        onStart: () => _finish(accepted: true),
                        onLater: () => _finish(accepted: false),
                      ),
                    ],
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

class _TopBar extends StatelessWidget {
  const _TopBar({required this.showSkip, required this.onSkip});

  final bool showSkip;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          children: <Widget>[
            const Expanded(child: Wordmark(size: 13)),
            AnimatedOpacity(
              duration: Survey.medium,
              opacity: showSkip ? 1 : 0,
              child: IgnorePointer(
                ignoring: !showSkip,
                child: PressScale(
                  onTap: onSkip,
                  semanticLabel: 'Skip',
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      'SKIP',
                      style: s.mono(
                        11,
                        color: s.inkMuted,
                        weight: FontWeight.w700,
                        tracking: 2.4,
                      ),
                    ),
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

/// One page: art and words, stacked on phones, side by side when wide.
class _Page extends StatelessWidget {
  const _Page({required this.data, required this.showLegal});

  final _PageData data;
  final bool showLegal;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final bool wide = box.maxWidth > box.maxHeight * 1.15;
        final Widget art = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 460),
            child: OnboardingArt(scene: data.scene),
          ),
        );
        final Widget words = _Words(
          data: data,
          showLegal: showLegal,
          compact:
              MediaQuery.textScalerOf(context).scale(1) * 520 > box.maxHeight,
        );
        if (wide) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Padding(padding: const EdgeInsets.all(12), child: art),
                ),
                const SizedBox(width: 28),
                Expanded(child: SingleChildScrollView(child: words)),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            children: <Widget>[
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  // Too small to make out, it is only a speck.
                  child: LayoutBuilder(
                    builder: (_, BoxConstraints room) =>
                        room.maxHeight < 64 ? const SizedBox.expand() : art,
                  ),
                ),
              ),
              ConstrainedBox(
                // What is agreed to must be on screen with the button, so on
                // that page the words may push the picture aside.
                constraints: BoxConstraints(
                  maxHeight: box.maxHeight * (showLegal ? 0.94 : 0.55),
                ),
                child: SingleChildScrollView(child: words),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({
    required this.data,
    required this.showLegal,
    required this.compact,
  });

  final _PageData data;
  final bool showLegal;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Semantics(
          header: true,
          // Short of room, the agreement matters more than a big title.
          child: showLegal && compact
              ? Text(data.title.replaceAll('\n', ' '), style: s.display(25))
              : Text(data.title, style: s.display(compact ? 40 : 50)),
        ),
        const SizedBox(height: 12),
        Text(
          data.body,
          style: s.sans(
            compact ? 15 : 16.5,
            weight: FontWeight.w400,
            color: s.inkMuted,
            height: 1.45,
          ),
        ),
        if (data.info case final Info info)
          InfoLink('Strictly by notification: how it works', info),
        if (showLegal) ...<Widget>[
          const SizedBox(height: 14),
          const _LegalLine(),
        ],
      ],
    );
  }
}

/// What both buttons agree to. One paragraph, so it wraps like a sentence; the
/// two names are tappable.
class _LegalLine extends StatefulWidget {
  const _LegalLine();

  @override
  State<_LegalLine> createState() => _LegalLineState();
}

class _LegalLineState extends State<_LegalLine> {
  late final TapGestureRecognizer _terms = TapGestureRecognizer()
    ..onTap = () => context.push(AppRoutes.terms);
  late final TapGestureRecognizer _privacy = TapGestureRecognizer()
    ..onTap = () => context.push(AppRoutes.privacy);

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final TextStyle base =
        s.sans(13, weight: FontWeight.w400, color: s.inkMuted);
    final TextStyle link = base.copyWith(
      color: s.signal,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
      decorationColor: s.signal.withValues(alpha: 0.5),
    );
    return Text.rich(
      TextSpan(
        style: base,
        children: <InlineSpan>[
          const TextSpan(text: 'With either button you accept the '),
          TextSpan(text: 'Terms of use', style: link, recognizer: _terms),
          const TextSpan(text: ' and confirm you have read the '),
          TextSpan(text: 'Privacy policy', style: link, recognizer: _privacy),
          const TextSpan(
            text: '. Under 18, a parent or guardian must accept for you.',
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.index,
    required this.count,
    required this.last,
    required this.replay,
    required this.busy,
    required this.onNext,
    required this.onStart,
    required this.onLater,
  });

  final int index;
  final int count;
  final bool last;
  final bool replay;
  final bool busy;
  final VoidCallback onNext;
  final VoidCallback onStart;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
      child: Row(
        children: <Widget>[
          // The last page needs the room for two readable choices.
          if (!last || replay)
            Semantics(
              label: 'Page ${index + 1} of $count',
              child: Row(
                children: <Widget>[
                  for (int i = 0; i < count; i++)
                    AnimatedContainer(
                      duration: Survey.medium,
                      curve: Survey.settle,
                      margin: const EdgeInsets.only(right: 6),
                      width: i == index ? 26 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == index
                            ? s.signal
                            : s.inkFaint.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                ],
              ),
            ),
          if (!last || replay) const SizedBox(width: 12),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (last && !replay)
                  Flexible(
                    child: PressScale(
                      onTap: busy ? null : onLater,
                      semanticLabel: 'Accept, without location',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                        child: Text(
                          'Accept without location',
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          style: s.sans(13.5, color: s.ink, height: 1.2),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Flexible(
                  flex: last && !replay ? 1 : 2,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: last ? 200 : 140),
                    child: SignalButton(
                      label: last ? (replay ? 'Done' : 'Accept') : 'Next',
                      icon: last ? null : Icons.arrow_forward_rounded,
                      height: 54,
                      busy: busy,
                      onPressed: last ? onStart : onNext,
                    ),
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
