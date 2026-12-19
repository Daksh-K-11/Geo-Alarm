/// Privacy policy and terms of use, shipped inside the app.
///
/// Written to match what the app actually does (see README "Data & privacy").
/// If the app's data handling changes, these texts must change with it, and
/// so must the Google Play "Data safety" form.
///
/// Publishing: Google Play also needs the privacy policy at a public URL. The
/// same text is in `docs/privacy-policy.md`, ready to host.
library;

import '../../core/constants/app_constants.dart';

/// Who publishes the app and how to reach them. Both optional: without them
/// the texts point to the developer contact on the Google Play listing, which
/// Play requires every developer to provide.
class LegalInfo {
  const LegalInfo._();

  /// e.g. "Jane Doe" or "Acme Apps Pvt Ltd". Empty = "the developer".
  static const String publisher = '';

  /// A support address to show in the app. Empty = use the Play listing.
  static const String contactEmail = '';

  static const String effectiveDate = '12 December 2026';

  static const String googleMapsTermsUrl =
      'https://maps.google.com/help/terms_maps/';
  static const String googlePrivacyUrl = 'https://policies.google.com/privacy';

  static String get who => publisher.isEmpty
      ? 'the developer of ${AppConstants.appName}'
      : publisher;

  static String get contactLine => contactEmail.isEmpty
      ? 'Contact the developer through the email address shown on '
          '${AppConstants.appName}\'s Google Play listing.'
      : 'Email $contactEmail.';
}

class LegalLink {
  const LegalLink(this.label, this.url);
  final String label;
  final String url;
}

class LegalSection {
  const LegalSection(this.heading, this.paragraphs, {this.links = const []});
  final String heading;
  final List<String> paragraphs;
  final List<LegalLink> links;
}

class LegalDocument {
  const LegalDocument({
    required this.title,
    required this.summary,
    required this.sections,
  });
  final String title;
  final String summary;
  final List<LegalSection> sections;
}

const List<LegalLink> _googleLinks = <LegalLink>[
  LegalLink('Google Maps Additional Terms', LegalInfo.googleMapsTermsUrl),
  LegalLink('Google Privacy Policy', LegalInfo.googlePrivacyUrl),
];

LegalDocument privacyPolicy() => LegalDocument(
      title: 'Privacy policy',
      summary: 'No account, no ads, no analytics, no tracking. Your waypoints '
          'and your location stay on your phone.',
      sections: <LegalSection>[
        LegalSection('Who we are', <String>[
          'This policy explains how ${AppConstants.appName} ("the app"), '
              'published by ${LegalInfo.who} ("we"), handles your '
              'information. It applies from ${LegalInfo.effectiveDate}.',
          'We run no servers for the app. We do not receive, store or see '
              'your location, your waypoints or anything else you do in it.',
        ]),
        const LegalSection('Your location', <String>[
          'The app reads your device\'s precise location to ring an alarm '
              'when you reach a waypoint. This includes while the app is '
              'closed or not in use and while the screen is off, but only '
              'while at least one alarm is switched on. A notification is '
              'always shown while the app is watching your location.',
          'Location is compared with your waypoints on the phone itself and '
              'is never uploaded, shared or sold. The app keeps no location '
              'history: only the latest reading is held in memory, while '
              'monitoring runs.',
          'Location readings come from Android\'s location services (on most '
              'phones, Google Play services), which work according to your '
              'device settings and Google\'s privacy policy.',
        ]),
        const LegalSection('What is stored on your phone', <String>[
          'Your waypoints (name, address, coordinates, radius, schedule, sound '
              'and vibration choices), your settings, and any ringtone file '
              'you pick are stored in the app\'s private storage, which other '
              'apps cannot read.',
          'This data is excluded from Android cloud backup and device '
              'transfer, so it never leaves the phone through backups either.',
        ]),
        const LegalSection(
          'Maps and place search (Google)',
          <String>[
            'The map is provided by Google Maps. Showing it means your phone '
                'downloads map data from Google, which receives the usual '
                'technical information any app or website sends (such as your '
                'IP address and the map area shown).',
            'When online place search is on, the text you type in the search '
                'box, and the area the map is showing, are sent to the Google '
                'Places service to return suggestions and results. You can '
                'turn online search off in Settings; then nothing you type '
                'leaves your phone, and you can still pick places on the map '
                'or by coordinates.',
            'Google handles this information under its own terms and privacy '
                'policy:',
          ],
          links: _googleLinks,
        ),
        const LegalSection('Permissions and why', <String>[
          'Location (precise, and "Allow all the time"): to ring when you '
              'arrive, including with the app closed or the screen off.',
          'Notifications and full-screen alarms: to show the alarm, also over '
              'the lock screen, and the monitoring notice.',
          'Foreground service, wake lock, start at boot and battery exemption: '
              'so monitoring keeps working through Doze and after a restart.',
          'Vibration: for the alarm. Internet: for the map and place search.',
          'The app does not request your contacts, camera, microphone, files '
              'or any account.',
        ]),
        const LegalSection('Sharing and selling', <String>[
          'We do not sell, rent or share your information with anyone, and '
              'the app contains no advertising or analytics SDKs.',
        ]),
        const LegalSection('Keeping and deleting your data', <String>[
          'Your data stays on the phone until you delete it. Delete a '
              'waypoint from the list, use Settings > Erase all data to remove '
              'everything at once, or uninstall the app.',
        ]),
        const LegalSection('Security', <String>[
          'Data is kept in the app\'s private, sandboxed storage. Requests to '
              'Google use encrypted HTTPS connections, with a key restricted '
              'to this app.',
        ]),
        const LegalSection('Children', <String>[
          'The app is not directed at children under 13 and does not '
              'knowingly collect information from them.',
        ]),
        LegalSection('Changes and contact', <String>[
          'If this policy changes, the new version will be in the app and on '
              'its Play listing, with a new effective date.',
          'Questions or requests: ${LegalInfo.contactLine}',
        ]),
      ],
    );

LegalDocument termsOfUse() => LegalDocument(
      title: 'Terms of use',
      summary: 'A helpful alarm, not a guarantee. Please read the safety note.',
      sections: <LegalSection>[
        LegalSection('Agreement', <String>[
          'These terms apply to your use of ${AppConstants.appName}, published '
              'by ${LegalInfo.who}. By using the app you agree to them. If you '
              'do not agree, please uninstall it.',
        ]),
        const LegalSection('Important: alarms can be late or fail', <String>[
          'Location alarms depend on GPS and network signal, battery level, '
              'your phone\'s power-saving settings, permissions you grant, and '
              'the operating system. Any of these can delay an alarm or stop '
              'it from ringing.',
          'Do not rely on the app as your only way to wake up, to catch a '
              'stop, or for anything where a missed alarm could cause harm or '
              'loss. It is not a navigation or safety device.',
        ]),
        const LegalSection('Use it fairly', <String>[
          'Use the app only to alert yourself. Do not use it to track or '
              'monitor another person without their knowledge and consent.',
        ]),
        const LegalSection(
          'Google Maps',
          <String>[
            'The map and place search are provided by Google. Your use of '
                'them is subject to the Google Maps / Google Earth Additional '
                'Terms of Service and the Google Privacy Policy.',
          ],
          links: _googleLinks,
        ),
        const LegalSection('The app is provided "as is"', <String>[
          'The app is provided free of charge, "as is" and "as available", '
              'without warranties of any kind, express or implied, including '
              'fitness for a particular purpose.',
          'To the fullest extent permitted by law, we are not liable for any '
              'loss or damage arising from using or being unable to use the '
              'app, including missed or late alarms. Nothing in these terms '
              'limits rights you have under consumer law that cannot be '
              'limited.',
        ]),
        const LegalSection('Open source', <String>[
          'The app includes open-source software and fonts used under their '
              'own licences, listed under Settings > Open-source licences.',
        ]),
        LegalSection('Changes and contact', <String>[
          'We may update these terms; the current version is always in the '
              'app. Effective ${LegalInfo.effectiveDate}.',
          'Questions: ${LegalInfo.contactLine}',
        ]),
      ],
    );
