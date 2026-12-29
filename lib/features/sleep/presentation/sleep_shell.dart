import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/survey.dart';

/// The five tabs. Tonight is first: it is where the day ends and starts.
class SleepShell extends StatelessWidget {
  const SleepShell({required this.shell, super.key});
  final StatefulNavigationShell shell;

  static const List<(IconData, String)> tabs = <(IconData, String)>[
    (Icons.bedtime_outlined, 'Tonight'),
    (Icons.alarm_rounded, 'Alarms'),
    (Icons.place_outlined, 'Places'),
    (Icons.insights_rounded, 'Journal'),
    (Icons.graphic_eq_rounded, 'Sounds'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
        body: shell,
        bottomNavigationBar: TabRail(
          index: shell.currentIndex,
          onTap: (int i) => shell.goBranch(
            i,
            initialLocation: i == shell.currentIndex,
          ),
        ),
      );
}

class TabRail extends StatelessWidget {
  const TabRail({required this.index, required this.onTap, super.key});
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Container(
      decoration: BoxDecoration(
        color: s.surface,
        border: Border(top: BorderSide(color: s.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            for (int i = 0; i < SleepShell.tabs.length; i++)
              Expanded(
                child: Semantics(
                  selected: i == index,
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onTap(i);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            SleepShell.tabs[i].$1,
                            size: 23,
                            color: i == index ? s.signal : s.inkMuted,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            SleepShell.tabs[i].$2,
                            maxLines: 1,
                            overflow: TextOverflow.fade,
                            softWrap: false,
                            style: s.sans(
                              12,
                              weight: FontWeight.w600,
                              color: i == index ? s.ink : s.inkMuted,
                            ),
                          ),
                        ],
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

/// Common frame of a tab: big title, readable column, status bar scrim.
class TabPage extends StatelessWidget {
  const TabPage({required this.children, this.home = false, super.key});
  final List<Widget> children;
  final bool home;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: home,
        onPopInvokedWithResult: (bool popped, _) {
          if (!popped) context.go('/');
        },
        child: Scaffold(body: PageBody(children: children)),
      );
}

class PageBody extends StatelessWidget {
  const PageBody({
    required this.children,
    this.header,
    this.top = 14,
    super.key,
  });
  final List<Widget> children;

  /// Stays in place while the rest scrolls: Back and Save in a long form.
  final Widget? header;
  final double top;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    double side = (MediaQuery.sizeOf(context).width - 640) / 2;
    if (side < 20) side = 20;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The ring and night clock hide the system bars: restore their look.
      value: AppTheme.overlayFor(s),
      child: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
              if (header != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(side, safe.top + top, side, 10),
                  child: header,
                ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    side,
                    header == null ? safe.top + top : 0,
                    side,
                    safe.bottom + 40,
                  ),
                  children: children,
                ),
              ),
            ],
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: safe.top,
            child: ColoredBox(color: s.ground.withValues(alpha: 0.94)),
          ),
        ],
      ),
    );
  }
}
