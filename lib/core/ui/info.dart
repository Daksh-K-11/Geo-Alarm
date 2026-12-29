import 'package:flutter/material.dart';

import '../theme/survey.dart';
import 'controls.dart';

/// One thing worth knowing, in an [InfoButton]'s sheet.
class InfoPoint {
  const InfoPoint(this.icon, this.title, this.text);
  final IconData icon;
  final String title;
  final String text;
}

/// What an [InfoButton] explains.
class Info {
  const Info(this.title, this.points);
  final String title;
  final List<InfoPoint> points;
}

/// The small "i" next to something that needs a word of explanation.
class InfoButton extends StatelessWidget {
  const InfoButton(this.info, {super.key});
  final Info info;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Tooltip(
      message: 'About: ${info.title}',
      child: PressScale(
        onTap: () => showInfo(context, info),
        scale: 0.9,
        semanticLabel: 'About: ${info.title}',
        child: SizedBox.square(
          dimension: 40,
          child: Icon(Icons.info_outline_rounded, size: 21, color: s.signal),
        ),
      ),
    );
  }
}

/// The same with a few words, where an "i" alone would be overlooked.
class InfoLink extends StatelessWidget {
  const InfoLink(this.label, this.info, {super.key});
  final String label;
  final Info info;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return PressScale(
      onTap: () => showInfo(context, info),
      semanticLabel: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.info_outline_rounded, size: 19, color: s.signal),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                style: s.sans(14, weight: FontWeight.w600, color: s.signal),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showInfo(BuildContext context, Info info) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Survey.of(context).surface,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (BuildContext context) {
        final Survey s = Survey.of(context);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            2,
            24,
            18 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Semantics(
                        header: true,
                        child: Text(info.title, style: s.display(34)),
                      ),
                      const SizedBox(height: 18),
                      for (final InfoPoint p in info.points)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Icon(p.icon, size: 22, color: s.signal),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      p.title,
                                      style:
                                          s.sans(15.5, weight: FontWeight.w600),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      p.text,
                                      style: s.sans(
                                        14.5,
                                        weight: FontWeight.w400,
                                        color: s.inkMuted,
                                        height: 1.45,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SignalButton(
                label: 'Got it',
                tone: SignalButtonTone.ink,
                height: 52,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        );
      },
    );
