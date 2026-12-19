import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/survey.dart';
import '../../core/ui/contour_backdrop.dart';
import '../../core/ui/controls.dart';
import '../../core/ui/elements.dart';
import '../../providers/app_providers.dart';
import '../settings/application/settings_controller.dart';
import 'onboarding_art.dart';

class _PageData {
  const _PageData(this.scene, this.title, this.body);
  final OnboardingScene scene;
  final String title;
  final String body;
}

const List<_PageData> _pages = <_PageData>[
  _PageData(
    OnboardingScene.arrive,
    'Wake up when\nyou arrive.',
    'An alarm for places, not times. Nap on the train: it rings at your stop.',
  ),
  _PageData(
    OnboardingScene.onDevice,
    'Your location\nstays here.',
    'Checked on your phone only. Never uploaded, shared or sold.',
  ),
  _PageData(
    OnboardingScene.offline,
    'No internet?\nNo problem.',
    'Alarms run on GPS. Only searching for a place goes online.',
  ),
  _PageData(
    OnboardingScene.ready,
    'Ready when\nyou are.',
    // Google Play's prominent disclosure for background location.
    'Geo Alarm uses your location to ring when you arrive, even when the '
        'app is closed or not in use. It never leaves your phone.',
  ),
];

/// The first-run introduction: four visual pages, minimal words. The last
/// page carries the location disclosure and asks for the two permissions an
/// alarm needs. [replay] (from Settings > How it works) only shows it again.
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
      context.canPop() ? context.pop() : context.go(AppRoutes.settings);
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
    final Survey s = Survey.of(context);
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
          compact: box.maxHeight < 520,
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
                  child: art,
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * 0.55),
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
          child: Text(data.title, style: s.display(compact ? 40 : 50)),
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
        if (showLegal) ...<Widget>[
          const SizedBox(height: 14),
          const _LegalLine(),
        ],
      ],
    );
  }
}

/// "By continuing you agree to the Terms and Privacy policy." One paragraph,
/// so it wraps like a sentence; the two names are tappable.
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
        s.sans(13, weight: FontWeight.w400, color: s.inkFaint);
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
          const TextSpan(text: 'By continuing you agree to the '),
          TextSpan(text: 'Terms', style: link, recognizer: _terms),
          const TextSpan(text: ' and '),
          TextSpan(text: 'Privacy policy', style: link, recognizer: _privacy),
          const TextSpan(text: '.'),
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
          const SizedBox(width: 12),
          // "Later" keeps its words; the button takes whatever room is left
          // (and gives way on very narrow screens).
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (last && !replay)
                  Flexible(
                    child: PressScale(
                      onTap: busy ? null : onLater,
                      semanticLabel: 'Maybe later',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                        child: Text(
                          'Later',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: s.sans(15, color: s.inkMuted),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Flexible(
                  flex: 2,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: last ? 200 : 140),
                    child: SignalButton(
                      label: last ? (replay ? 'Done' : 'Get started') : 'Next',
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
