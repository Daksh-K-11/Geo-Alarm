// What only the publisher can fill in, checked before a release:
//
//   flutter test tool/release/release_check_test.dart
//
// It fails until everything is there. That is its job: it is not part of
// `flutter test`, which looks in test/ only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/constants/app_constants.dart';
import 'package:geo_alarm/features/about/legal.dart';

void main() {
  test('the terms name who they are with', () {
    expect(
      LegalInfo.publisher.trim(),
      isNotEmpty,
      reason: 'Set LegalInfo.publisher in lib/features/about/legal.dart to '
          'your legal name or company.',
    );
    expect(
      LegalInfo.contactEmail,
      matches(RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')),
      reason: 'Set LegalInfo.contactEmail in lib/features/about/legal.dart.',
    );
  });

  test('the hosted legal pages are the ones in the app', () {
    for (final String file in <String>['privacy-policy', 'terms-of-use']) {
      expect(
        File('docs/$file.md').readAsStringSync(),
        allOf(
          contains(LegalInfo.effectiveDate),
          contains(LegalInfo.contactLine),
          contains(AppConstants.appName),
        ),
        reason: 'Run: flutter test tool/legal/export_legal_test.dart',
      );
    }
  });

  test('the name is the same in Dart and under the icon', () {
    expect(
      File('android/app/src/main/res/values/strings.xml').readAsStringSync(),
      contains('<string name="app_name">${AppConstants.appName}</string>'),
    );
  });

  test('a release key and a Maps key are configured', () {
    // Only whether they exist: their contents are nobody's business here.
    expect(File('android/key.properties').existsSync(), isTrue);
    expect(
      File('android/local.properties')
          .readAsLinesSync()
          .any((String l) => RegExp(r'^MAPS_API_KEY=\S+').hasMatch(l)),
      isTrue,
    );
  });
}
