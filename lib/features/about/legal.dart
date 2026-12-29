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

/// Who publishes the app and how to reach them. **Fill in [publisher] and
/// [contactEmail] before the first release** (`flutter test
/// tool/release/release_check_test.dart` refuses to pass without them): a
/// contract needs to say who it is with. Until then the texts point to the
/// developer contact on the Google Play listing.
class LegalInfo {
  const LegalInfo._();

  /// e.g. "Jane Doe" or "Acme Apps Pvt Ltd". Empty = "the developer".
  static const String publisher = 'Daksh Of All Trades';

  /// A support address to show in the app. Empty = use the Play listing.
  static const String contactEmail = 'khinvasara.daksh@gmail.com';

  /// The city whose courts hear disputes, e.g. "Mumbai". Empty = the
  /// competent courts in India, wherever that is.
  static const String courtCity = '';

  static const String effectiveDate = '29 December 2026';

  static const String googleMapsTermsUrl =
      'https://maps.google.com/help/terms_maps/';
  static const String googlePrivacyUrl = 'https://policies.google.com/privacy';

  static String get who => publisher.isEmpty
      ? 'the developer of ${AppConstants.appName}'
      : publisher;

  static String get courts => courtCity.isEmpty
      ? 'the competent courts in India'
      : 'the courts in $courtCity, India';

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

/// Somebody to thank, and what for.
class LegalPerson {
  const LegalPerson(this.name, this.thanks);
  final String name;
  final String thanks;
}

class LegalSection {
  const LegalSection(
    this.heading,
    this.paragraphs, {
    this.links = const <LegalLink>[],
    this.people = const <LegalPerson>[],
  });
  final String heading;
  final List<String> paragraphs;
  final List<LegalLink> links;
  final List<LegalPerson> people;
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
      summary: 'No account, no ads, no analytics, no servers of ours. Your '
          'alarms, reminders, sleep, notifications and location stay on your '
          'phone.',
      sections: <LegalSection>[
        LegalSection('Who we are', <String>[
          'This policy explains how ${AppConstants.appName} ("the app"), '
              'published by ${LegalInfo.who} ("we"), handles your '
              'information. It applies from ${LegalInfo.effectiveDate}.',
          'We run no servers for the app. We do not receive, store or see '
              'your alarms, reminders, notifications, sleep, sound '
              'recordings, location or '
              'anything else you do in it.',
        ]),
        const LegalSection('Alarms and reminders', <String>[
          'The times, names and notes you enter are stored on the phone and '
              'used only to ring at the right moment. While an alarm or '
              'reminder rings, what you wrote is shown on the screen, also '
              'over the lock screen, where others may see it.',
        ]),
        const LegalSection('Notifications of other apps', <String>[
          'App alarms are optional and off until you agree to them on a '
              'screen that explains them, and then switch on Android\'s '
              '"Notification access" yourself. The app then reads '
              'notifications to ring an alarm when an app you chose shows '
              'one, even when the app is closed or not in use.',
          'Android\'s switch gives access to the notifications of all apps. '
              'The app uses less than that: it looks at which app a '
              'notification comes from, and only if you chose that app does '
              'it read the title, sender and text, to compare them with the '
              'words you set. Notifications of other apps are dropped unread.',
          'This happens in the phone\'s memory at that moment. What a '
              'notification says is never saved, logged, shown, uploaded, '
              'shared or sold, and is not used for advertising or to profile '
              'you. The app does not answer, change or dismiss notifications. '
              'It keeps only when each app alarm last rang.',
          'So that you can pick an app, the names and icons of the apps on '
              'your phone are read and shown to you after you agreed. That '
              'list is not kept or sent; only the apps you pick are saved '
              'with your alarm.',
          'Notifications are read only while at least one app alarm is '
              'switched on, and for a moment when you tap "Try it" to test an '
              'app alarm against what that app is showing; you then see only '
              'how many would ring. You can withdraw your consent at any time, as '
              'easily as you gave it: Settings > App alarms > "Stop reading '
              'notifications", or Android\'s "Notification access". The rest '
              'of the app keeps working.',
        ]),
        const LegalSection('Your location', <String>[
          'The app collects location data to ring an alarm when you reach a '
              'place you chose, even when the app is closed or not in use. '
              'It reads your precise location only while at least one place '
              'alarm is switched on, and a notification is always shown '
              'while it does. Alarms, reminders and sleep tracking do not '
              'use your location.',
          'Location is compared with your places on the phone itself and is '
              'never uploaded to us, shared or sold. The app keeps no '
              'location history: only the latest reading is held in memory, '
              'while monitoring runs.',
          'Location readings come from Android\'s location services (on most '
              'phones, Google Play services), which work according to your '
              'device settings and Google\'s privacy policy.',
        ]),
        const LegalSection('Your sleep and the microphone', <String>[
          'When you start sleep tracking, the app reads the phone\'s motion '
              'sensor until you stop it or your wake alarm ends it, and works '
              'out from it when you slept. A notification is shown the whole '
              'time.',
          'The microphone is off unless you switch on "Listen for snoring and '
              'talking" and allow it. It is then used only while you track '
              'your sleep. Sound is analysed on the phone as it is heard and '
              'discarded, except for short clips of detected sounds. You can '
              'switch clips off, delete each one, and choose after how many '
              'days they are deleted.',
          'Other people in the room may be recorded. Tell them, and get '
              'their consent, before you switch listening on.',
        ]),
        const LegalSection('What is stored on your phone', <String>[
          'Your alarms, reminders and naps; your app alarms with the apps '
              'and words you chose; your places (name, address, '
              'coordinates, radius, schedule); your nights with their '
              'ratings, tags, notes and sound clips; your settings; and any '
              'ringtone file you pick. They are kept in the app\'s private '
              'storage, which other apps cannot read.',
          'This data is excluded from Android cloud backup and device '
              'transfer. It leaves the phone only if you create a backup or '
              'export file yourself. That file is not encrypted: anyone who '
              'gets it can read it, so keep it somewhere safe.',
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
                'turn online search off in Settings > Place alarms; then '
                'nothing you type leaves your phone, and you can still pick '
                'places on the map or by coordinates.',
            'Google handles this information under its own terms and privacy '
                'policy, possibly outside your country:',
          ],
          links: _googleLinks,
        ),
        const LegalSection('Permissions and why', <String>[
          'Notifications and full-screen alarms: to show an alarm or '
              'reminder, also over the lock screen, and to tell you while the '
              'app is tracking or watching.',
          'Exact alarms: to ring at the minute you set.',
          'Notification access (optional): to ring when an app you chose '
              'shows a notification. Only app alarms need it.',
          'Location (precise, and "Allow all the time"; optional): to ring '
              'when you arrive, including with the app closed or the screen '
              'off. Only place alarms need it.',
          'Microphone (optional): to notice snoring and talking while you '
              'track your sleep.',
          'Motion sensors: to estimate sleep, and for the "Shake" puzzle.',
          'Foreground service, wake lock, start at boot and battery '
              'exemption: so alarms, tracking and place alarms keep working '
              'in the background and after a restart.',
          'Vibration: for alarms. Internet: for the map and place search.',
          'The app does not ask for your contacts, camera, calendar, phone '
              'calls, photos or any account.',
        ]),
        const LegalSection('Sharing and selling', <String>[
          'We do not sell, rent or share your information with anyone. The '
              'app contains no advertising, analytics or crash-reporting '
              'services.',
        ]),
        const LegalSection('Keeping and deleting your data', <String>[
          'Your data stays on the phone until you delete it. You can edit or '
              'delete every alarm, reminder, place, night and sound clip in '
              'the app, use Settings > Erase all data to remove everything at '
              'once, or uninstall the app. Backup files you made are yours to '
              'delete.',
        ]),
        LegalSection('Your rights', <String>[
          'Laws such as India\'s Digital Personal Data Protection Act, 2023 '
              'and the GDPR in Europe give you rights over your personal '
              'data, such as to see it, correct it, erase it, take it with '
              'you, withdraw consent and complain. Because your data is only '
              'on your phone, you can do all of this yourself: the app shows '
              'it, lets you change, export and delete it, and Android\'s '
              'settings let you take back any permission at any time.',
          'If something about your data worries you, tell us first and we '
              'will answer as soon as we can. ${LegalInfo.contactLine} You may '
              'also turn to your data protection authority; in India, the '
              'Data Protection Board of India.',
        ]),
        const LegalSection('Security', <String>[
          'Data is kept in the app\'s private, sandboxed storage and is '
              'protected by your phone\'s own encryption and screen lock. '
              'Requests to Google use encrypted HTTPS connections. No storage '
              'is perfectly safe: use a screen lock.',
        ]),
        const LegalSection('Children', <String>[
          'The app is meant for adults and is not directed at children. '
              'Anyone under 18 may use it only with the agreement of a parent '
              'or guardian. We do not knowingly receive information about '
              'children, or about anyone else.',
        ]),
        LegalSection('Changes and contact', <String>[
          'If this policy changes, the new version will be in the app and on '
              'its Play listing, with a new effective date. If the app ever '
              'starts to handle your data differently, it will tell you, and '
              'ask where the law requires it, before it does.',
          'Questions, requests or complaints: ${LegalInfo.contactLine}',
        ]),
      ],
    );

LegalDocument termsOfUse() => LegalDocument(
      title: 'Terms of use',
      summary: 'A helpful alarm, not a guarantee. Never make it your only '
          'protection against something serious.',
      sections: <LegalSection>[
        LegalSection('This is an agreement', <String>[
          'These terms are an agreement between you and ${LegalInfo.who} '
              '("we") about your use of ${AppConstants.appName} ("the app"). '
              'You accept them when you finish the introduction, or by using '
              'the app. If you do not agree, do not use the app and uninstall '
              'it.',
          'You must be 18 or older and able to enter into a contract. If you '
              'are younger, a parent or guardian must agree to these terms for '
              'you.',
        ]),
        const LegalSection('What you may do', <String>[
          'We give you a personal, non-exclusive, non-transferable licence to '
              'install and use the app free of charge, for as long as you '
              'follow these terms. The app, its name, design and sounds '
              'belong to us or to those who licensed them to us. Open-source '
              'parts stay under their own licences, which these terms do not '
              'limit.',
        ]),
        const LegalSection('Alarms can be late or fail', <String>[
          'An alarm depends on things we do not control: battery, volume, Do '
              'Not Disturb, earphones and their battery, permissions, the '
              'phone being switched off or restarted, software updates, and '
              'phones that close apps to save power. Place alarms also depend '
              'on GPS and network signal. Any of these can delay an alarm or '
              'reminder, make it quiet, or stop it from ringing.',
          'An app alarm also depends on the other app: it rings only if that '
              'app shows a notification on this phone, and only for what the '
              'notification says. Android may hide the text of sensitive '
              'notifications, such as one-time passwords, or disconnect the '
              'app. It can ring late, for the wrong notification, or not at '
              'all.',
          'An alarm set to ring only in earphones makes no sound when none '
              'are connected. A wake alarm set to ring only in light sleep '
              'may not ring at all: that is what you choose with it, and '
              'light sleep is only estimated from movement.',
          'Do not rely on the app as your only way to wake up, take '
              'medicine, catch a train or flight, or remember anything where '
              'missing it could cause harm or loss. Set a second alarm on '
              'another device. The app is not an emergency, safety or '
              'navigation service.',
        ]),
        const LegalSection('Not medical advice', <String>[
          'Sleep stages, scores, tips and snoring figures are estimates from '
              'a phone\'s sensors, for general information only. The app is '
              'not a medical device. It cannot detect, diagnose, treat or '
              'rule out sleep apnoea or any other condition. If you are '
              'worried about your sleep, or feel sleepy while driving or '
              'working, see a doctor. Never delay medical care because of '
              'something the app shows.',
        ]),
        const LegalSection('Use it safely', <String>[
          'Do not set or answer alarms while driving. Keep the volume in '
              'earphones at a level that is safe for your hearing. While the '
              'phone charges at night, keep it uncovered, off flammable '
              'surfaces and not under a pillow.',
        ]),
        const LegalSection('Use it fairly and lawfully', <String>[
          'Use the app only for yourself. Do not use it to track, monitor or '
              'record another person without their knowledge and consent. '
              'Recording people without consent is illegal in many places; if '
              'you switch on listening at night, getting consent from anyone '
              'who may be heard is your responsibility.',
          'Use app alarms only on your own phone and for your own '
              'notifications. Do not set them up on somebody else\'s phone, or '
              'to watch what somebody else receives.',
          'Do not break the law with the app, try to harm it or others with '
              'it, or present it as your own.',
        ]),
        const LegalSection('Your content', <String>[
          'What you enter or record is yours. We never receive it, so we '
              'cannot restore it: if you lose the phone, uninstall the app or '
              'erase its data, it is gone unless you made a backup.',
        ]),
        const LegalSection(
          'Google Maps',
          <String>[
            'The map and place search are provided by Google. Your use of '
                'them is subject to the Google Maps / Google Earth Additional '
                'Terms of Service and the Google Privacy Policy. Places and '
                'maps can be wrong or out of date.',
          ],
          links: _googleLinks,
        ),
        const LegalSection('Other apps', <String>[
          'The names and icons of other apps are shown only so that you can '
              'recognise them. They belong to their owners, who have nothing '
              'to do with this app and have not approved it.',
        ]),
        const LegalSection('No warranty', <String>[
          'The app is provided free of charge, "as is" and "as available". To '
              'the fullest extent permitted by law, we give no warranties, '
              'express or implied, including that it will be accurate, '
              'uninterrupted, free of errors or fit for a particular purpose.',
        ]),
        const LegalSection('Limits of our liability', <String>[
          'To the fullest extent permitted by law, we are not liable for '
              'indirect or consequential loss, or for lost income, travel '
              'costs, missed appointments, lost data or similar loss, arising '
              'from using the app or not being able to use it, including '
              'missed, late or silent alarms.',
          'If we are liable all the same, our total liability is limited to '
              'the amount you paid for the app in the twelve months before the '
              'claim or 1,000 Indian rupees, whichever is higher.',
          'Nothing in these terms excludes or limits liability for fraud, for '
              'death or injury caused by negligence, or any other liability '
              'or consumer right that the law does not allow to be excluded or '
              'limited, including under India\'s Consumer Protection Act, '
              '2019.',
        ]),
        const LegalSection('Changes and ending', <String>[
          'We may update, change or stop offering the app. We may update '
              'these terms; the current version is always in the app, with its '
              'date. If a change matters, the app will point it out. By '
              'using the app after that you accept it.',
          'You can end this agreement at any time by uninstalling the app. '
              'Your licence ends if you seriously break these terms. The '
              'sections on medical advice, warranty, liability and law remain '
              'in force afterwards.',
        ]),
        LegalSection('Law and disputes', <String>[
          'These terms are governed by the laws of India. Please contact us '
              'first; most problems can be settled that way. Otherwise '
              '${LegalInfo.courts} have jurisdiction. If you are a consumer, '
              'you keep the protection of the mandatory laws of the place '
              'where you live, and may use the courts and consumer '
              'commissions open to you there.',
          'If one part of these terms turns out to be invalid, the rest '
              'stays in force. Google is not a party to this agreement and is '
              'not responsible for the app.',
        ]),
        const LegalSection(
          'With thanks to',
          <String>[],
          people: <LegalPerson>[
            LegalPerson('Gaurav R', 'Ideation: sleep alarm and earphones'),
            LegalPerson('Chintan Ritvik', 'Ideation: notification alarms'),
          ],
        ),
        LegalSection('Contact', <String>[
          'Effective ${LegalInfo.effectiveDate}. Questions or complaints: '
              '${LegalInfo.contactLine}',
        ]),
      ],
    );
