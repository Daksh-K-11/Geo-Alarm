import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/survey.dart';
import '../../core/ui/controls.dart';
import '../../core/ui/elements.dart';
import 'legal.dart';
import '../../core/utils/time_format.dart';

/// Opens [url] in the browser; a toast if nothing can open it.
Future<void> openExternal(BuildContext context, String url) async {
  bool opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {}
  if (!opened && context.mounted) {
    showSurveyToast(context, 'No app found to open $url');
  }
}

/// The privacy policy or the terms of use, readable offline.
class LegalScreen extends StatelessWidget {
  const LegalScreen({required this.document, super.key});

  final LegalDocument document;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final double side = readableSide(context);
    return Scaffold(
      body: Stack(
        children: <Widget>[
          CustomScrollView(
            slivers: <Widget>[
              const TopBarSliver(fallbackRoute: AppRoutes.settings),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 22, side, 48),
                sliver: SliverList.list(
                  children: <Widget>[
                    Text(document.title, style: s.display(46)),
                    const SizedBox(height: 6),
                    Text(
                      'EFFECTIVE ${LegalInfo.effectiveDate.toUpperCase()}',
                      style: s.mono(10, color: s.inkFaint),
                    ),
                    const SizedBox(height: 18),
                    Panel(
                      color: Color.alphaBlend(
                        s.signal.withValues(alpha: 0.08),
                        s.surface,
                      ),
                      child: Text(
                        document.summary,
                        style: s.sans(16, weight: FontWeight.w600, height: 1.4),
                      ),
                    ),
                    const SizedBox(height: 26),
                    for (int i = 0; i < document.sections.length; i++)
                      _Section(index: i + 1, section: document.sections[i]),
                  ],
                ),
              ),
            ],
          ),
          const StatusBarScrim(),
        ],
      ),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person(this.person);

  final LegalPerson person;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return MergeSemantics(
      child: Panel(
        child: Row(
          children: <Widget>[
            ExcludeSemantics(
              child: Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: s.signal.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Text(
                  person.name[0],
                  style: s.display(26, color: s.signal),
                  textScaler: TextScaler.noScaling,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(person.name, style: s.display(24)),
                  const SizedBox(height: 2),
                  Text(
                    person.thanks,
                    style: s.sans(
                      14,
                      weight: FontWeight.w400,
                      color: s.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.index, required this.section});

  final int index;
  final LegalSection section;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  twoDigits(index),
                  style: s.mono(11, color: s.signal, weight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(section.heading, style: s.display(24)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final String p in section.paragraphs)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SelectableText(
                p,
                style: s.sans(
                  14.5,
                  weight: FontWeight.w400,
                  color: s.inkMuted,
                  height: 1.55,
                ),
              ),
            ),
          for (final LegalPerson p in section.people)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _Person(p),
            ),
          for (final LegalLink link in section.links)
            PressScale(
              onTap: () => openExternal(context, link.url),
              semanticLabel: '${link.label}, opens in browser',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.open_in_new_rounded, size: 16, color: s.signal),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        link.label,
                        style: s.sans(
                          14.5,
                          weight: FontWeight.w600,
                          color: s.signal,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
