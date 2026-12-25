import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Licences Flutter does not know about: the fonts, and the Android libraries
/// that Gradle adds. (Dart and Flutter packages register themselves.) Listed
/// from `gradlew :app:dependencies --configuration releaseRuntimeClasspath`;
/// check it again when a plugin is added.
void registerBundledLicences() {
  LicenseRegistry.addLicense(() async* {
    Future<LicenseEntry> file(String package, String path,
        [String? about]) async {
      final String text = await rootBundle.loadString(path);
      return LicenseEntryWithLineBreaks(
        <String>[package],
        about == null ? text : '$about\n\n$text',
      );
    }

    yield await file('Instrument Sans', 'assets/fonts/OFL-instrumentsans.txt');
    yield await file(
      'Big Shoulders Display',
      'assets/fonts/OFL-bigshouldersdisplay.txt',
    );
    yield await file('JetBrains Mono', 'assets/fonts/OFL-jetbrainsmono.txt');
    yield await file(
      'Android libraries',
      'assets/licences/apache-2.0.txt',
      'AndroidX and Media3 (The Android Open Source Project), Kotlin and '
          'kotlinx (JetBrains), Gson, Guava and Maps Utils (Google), '
          'ReLinker (KeepSafe), Apache Commons IO and Apache Tika (The Apache '
          'Software Foundation) and JSpecify are used under the Apache '
          'License 2.0.',
    );
    yield await file(
      'Java library backport',
      'assets/licences/gpl-2.0-ce.txt',
      'Parts of the OpenJDK class library, from Google\'s desugar_jdk_libs, '
          'let newer Java features work on older Android versions. Source: '
          'https://github.com/google/desugar_jdk_libs. Used under the GNU '
          'General Public License version 2 with the Classpath Exception, '
          'which does not extend to the rest of this app.',
    );
    yield const LicenseEntryWithLineBreaks(<String>['SQLite'], '''
SQLite is in the public domain. See https://www.sqlite.org/copyright.html''');
    yield const LicenseEntryWithLineBreaks(<String>['SLF4J'], '''
Copyright (c) 2004-2022 QOS.ch Sarl (Switzerland)
All rights reserved.

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.''');
    yield const LicenseEntryWithLineBreaks(<String>['Google Play services'], '''
The map, location and place search use Google Play services and the Google Maps SDK for Android, which are not open source. They are used under the Google APIs Terms of Service (https://developers.google.com/terms) and the Google Maps Platform Terms of Service (https://cloud.google.com/maps-platform/terms). Open-source components inside them are listed at https://developers.google.com/android/guides/opensource''');
  });
}
