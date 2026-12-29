// Writes the in-app privacy policy and terms as Markdown, ready to host.
//
//   flutter test tool/legal/export_legal_test.dart
//
// Google Play needs the privacy policy at a public URL; exporting it from the
// same source the app shows keeps the two from ever drifting apart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/constants/app_constants.dart';
import 'package:geo_alarm/features/about/legal.dart';

String markdown(LegalDocument doc) {
  final StringBuffer b = StringBuffer()
    ..writeln('# ${AppConstants.appName}: ${doc.title}')
    ..writeln()
    ..writeln('_Effective ${LegalInfo.effectiveDate}_')
    ..writeln()
    ..writeln('**${doc.summary}**')
    ..writeln();
  for (final LegalSection s in doc.sections) {
    b
      ..writeln('## ${s.heading}')
      ..writeln();
    for (final String p in s.paragraphs) {
      b
        ..writeln(p)
        ..writeln();
    }
    for (final LegalPerson p in s.people) {
      b.writeln('- **${p.name}** · ${p.thanks}');
    }
    if (s.people.isNotEmpty) b.writeln();
    for (final LegalLink l in s.links) {
      b.writeln('- [${l.label}](${l.url})');
    }
    if (s.links.isNotEmpty) b.writeln();
  }
  return b.toString();
}

void main() {
  test('export legal texts', () {
    File('docs/privacy-policy.md').writeAsStringSync(markdown(privacyPolicy()));
    File('docs/terms-of-use.md').writeAsStringSync(markdown(termsOfUse()));
  });
}
