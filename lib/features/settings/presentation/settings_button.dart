import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../application/readiness.dart';

/// The way to Settings, the same on every screen. A dot says that something
/// an alarm needs is not allowed yet.
class SettingsButton extends ConsumerWidget {
  const SettingsButton({this.size = 46, super.key});
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final bool alert = ref.watch(readinessProvider).urgent.isNotEmpty;
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        RoundIconButton(
          icon: Icons.tune_rounded,
          tooltip: alert ? 'Settings: a permission is missing' : 'Settings',
          filled: true,
          size: size,
          onPressed: () => context.push(AppRoutes.settings),
        ),
        if (alert)
          Positioned(
            top: 1,
            right: 1,
            child: IgnorePointer(
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: s.signal,
                  shape: BoxShape.circle,
                  border: Border.all(color: s.ground, width: 2),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The big title of a tab with the way to Settings next to it.
class TabTitle extends StatelessWidget {
  const TabTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        children: <Widget>[
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(text, style: Survey.of(context).display(48)),
            ),
          ),
          const SizedBox(width: 12),
          const SettingsButton(),
        ],
      );
}
