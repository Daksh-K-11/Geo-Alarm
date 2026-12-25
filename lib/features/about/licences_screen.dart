import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/survey.dart';
import '../../core/ui/controls.dart';
import '../../core/ui/elements.dart';

/// Every licence, by package, collected once.
final Future<Map<String, List<LicenseEntry>>> _collected = _collect();

Future<Map<String, List<LicenseEntry>>> _collect() async {
  final Map<String, List<LicenseEntry>> found = <String, List<LicenseEntry>>{};
  await for (final LicenseEntry e in LicenseRegistry.licenses) {
    for (final String p in e.packages) {
      (found[p] ??= <LicenseEntry>[]).add(e);
    }
  }
  final List<String> names = found.keys.toList()
    ..sort(
      (String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()),
    );
  return <String, List<LicenseEntry>>{
    for (final String n in names) n: found[n]!
  };
}

/// The open-source software in the app, with the full text of each licence.
class LicencesScreen extends StatelessWidget {
  const LicencesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final double side = readableSide(context);
    return Scaffold(
      body: Stack(
        children: <Widget>[
          FutureBuilder<Map<String, List<LicenseEntry>>>(
            future: _collected,
            builder: (
              BuildContext context,
              AsyncSnapshot<Map<String, List<LicenseEntry>>> all,
            ) {
              final List<MapEntry<String, List<LicenseEntry>>> rows =
                  (all.data ?? const <String, List<LicenseEntry>>{})
                      .entries
                      .toList();
              return CustomScrollView(
                slivers: <Widget>[
                  const TopBarSliver(fallbackRoute: AppRoutes.settings),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 22, side, 20),
                    sliver: SliverList.list(
                      children: <Widget>[
                        Text('Open-source licences', style: s.display(46)),
                        const SizedBox(height: 14),
                        Text(
                          '${AppConstants.appName} is built with the work of '
                          'many people who share it freely. Thank you. Tap a '
                          'name to read its licence.',
                          style: s.sans(
                            15,
                            weight: FontWeight.w400,
                            color: s.inkMuted,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (all.hasError)
                          Text(
                            'The licences could not be read: ${all.error}',
                            style: s.sans(15),
                          )
                        else
                          SectionLabel(
                            'Packages',
                            trailing: Text(
                              all.hasData ? '${rows.length}' : '…',
                            ),
                          ),
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 0, side, 48),
                    sliver: SliverList.builder(
                      itemCount: rows.length,
                      itemBuilder: (BuildContext context, int i) => _Row(
                        name: rows[i].key,
                        entries: rows[i].value,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const StatusBarScrim(),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.name, required this.entries});
  final String name;
  final List<LicenseEntry> entries;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return PressScale(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _LicenceText(name: name, entries: entries),
        ),
      ),
      semanticLabel: 'Licence of $name',
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: s.hairline)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: s.sans(15.5, weight: FontWeight.w600),
              ),
            ),
            if (entries.length > 1)
              Text('${entries.length}', style: s.mono(11)),
            Icon(Icons.chevron_right_rounded, color: s.inkFaint),
          ],
        ),
      ),
    );
  }
}

class _LicenceText extends StatelessWidget {
  const _LicenceText({required this.name, required this.entries});
  final String name;
  final List<LicenseEntry> entries;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final double side = readableSide(context);
    // Flat, so that long texts are built only as they scroll in.
    final List<LicenseParagraph?> lines = <LicenseParagraph?>[
      for (final LicenseEntry e in entries) ...<LicenseParagraph?>[
        ...e.paragraphs,
        null,
      ],
    ];
    return Scaffold(
      body: Stack(
        children: <Widget>[
          CustomScrollView(
            slivers: <Widget>[
              const TopBarSliver(fallbackRoute: AppRoutes.settings),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 22, side, 48),
                sliver: SliverList.builder(
                  itemCount: lines.length + 1,
                  itemBuilder: (BuildContext context, int i) {
                    if (i == 0) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 18),
                        child: Text(name, style: s.display(36)),
                      );
                    }
                    final LicenseParagraph? p = lines[i - 1];
                    if (p == null) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: DashedRule(color: s.hairline),
                      );
                    }
                    final bool centred =
                        p.indent == LicenseParagraph.centeredIndent;
                    return Padding(
                      padding: EdgeInsets.only(
                        left: centred ? 0 : 12.0 * p.indent.clamp(0, 6),
                        bottom: 10,
                      ),
                      child: Text(
                        p.text,
                        textAlign: centred ? TextAlign.center : null,
                        style: s.sans(
                          13.5,
                          weight: centred ? FontWeight.w600 : FontWeight.w400,
                          color: s.inkMuted,
                          height: 1.5,
                        ),
                      ),
                    );
                  },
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
