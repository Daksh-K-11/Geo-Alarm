import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/survey.dart';
import '../../core/ui/controls.dart';
import '../../core/ui/elements.dart';
import '../../core/utils/time_format.dart';

class _Topic {
  const _Topic(this.icon, this.title, this.lead, this.points);
  final IconData icon;
  final String title;
  final String lead;

  /// Question or feature, and the answer.
  final List<(String, String)> points;
}

const List<_Topic> _topics = <_Topic>[
  _Topic(
    Icons.bedtime_outlined,
    'Wake up',
    'In Tonight: alarms that know about sleep.',
    <(String, String)>[
      (
        'Smart wake',
        'If you track the night, the alarm may ring a little early, at a '
            'moment when you are stirring anyway. Never later than the time '
            'you set. Without tracking it rings exactly on time.',
      ),
      (
        'Always ring, or only in light sleep',
        'You choose for each alarm. "Only in light sleep" lets you sleep on '
            'if you are in deep sleep all the way, and leaves a notice. If the '
            'night was not tracked, it rings on time. Not for anything you '
            'cannot miss.',
      ),
      (
        'Puzzles',
        'Sums, sheep, a pattern, a sentence or shaking: solve it to stop the '
            'alarm. Every puzzle can be swapped for sums.',
      ),
      (
        'Check I stayed up',
        'Five minutes after you stop it, the alarm asks. No answer in three '
            'minutes, and it rings again.',
      ),
      (
        'Naps',
        'Tap a length. It rings once and then deletes itself.',
      ),
      (
        'Skip one',
        'Tap "Skip" under a repeating alarm. The next one still rings.',
      ),
    ],
  ),
  _Topic(
    Icons.alarm_rounded,
    'Alarms and reminders',
    'In Alarms: for any time of day. They never change your bedtime or end '
        'sleep tracking.',
    <(String, String)>[
      (
        'Alarm or reminder?',
        'An alarm rings until you stop it. A reminder rings for one minute '
            'with your words on the screen, then stays as a notification.',
      ),
      (
        'Keep reminding me',
        'The reminder comes back after each snooze until you press Done or no '
            'snoozes are left.',
      ),
      (
        'Once, on a date, or on weekdays',
        'Pick no day to ring at the next such time, a date to ring on that '
            'day, or weekdays to repeat.',
      ),
      (
        'Two at the same time',
        'They take turns: the second rings when you have answered the first. '
            'An alarm never waits behind a reminder.',
      ),
    ],
  ),
  _Topic(
    Icons.notifications_active_outlined,
    'App alarms',
    'In Alarms: rings when another app shows a notification.',
    <(String, String)>[
      (
        'Set one',
        'Pick the app, then what counts: any notification, one from a '
            'person or group, or one with certain words. Capitals, accents '
            'and word order do not matter; "quotes" find exactly those words. '
            '"Try it" checks it against what the app is showing now.',
      ),
      (
        'Calls',
        'Calls and online meetings do not ring it, only messages do. Switch '
            'on "Calls and meetings too" to ring once for each call.',
      ),
      (
        'Mails',
        'A notification holds only the beginning of a mail, about 1,000 '
            'characters. Choose words from the sender, the subject or the '
            'first lines.',
      ),
      (
        'Not all day',
        'Limit it to days and hours, for example only at night. "Stay quiet '
            'for" keeps a busy chat from ringing again and again.',
      ),
      (
        'It did not ring',
        'The app has to show a notification on this phone: check that its own '
            'notifications are on, and that the chat is not muted. Android 15 '
            'and later hide the text of some sensitive ones, such as one-time '
            'passwords, so words in them are not found.',
      ),
      (
        'What is read',
        'Only notifications of apps you chose, only on this phone, and '
            'nothing of them is kept. To stop: Settings, "App alarms".',
      ),
    ],
  ),
  _Topic(
    Icons.headphones_rounded,
    'Only in your earphones',
    'Every alarm, reminder and place can ring where only you hear it.',
    <(String, String)>[
      (
        'Earphones',
        'Rings in wired or Bluetooth earphones when they are connected, out '
            'loud when they are not. Pull them out while it rings, and it '
            'moves to the speaker.',
      ),
      (
        'Earphones only',
        'Never uses the speaker. Without earphones it vibrates and shows on '
            'the screen. For alarms and reminders in Alarms and Tonight.',
      ),
      (
        'Bluetooth speakers',
        'Android does not tell apps whether a Bluetooth device is an earphone, '
            'a speaker or a car, so all of them count as earphones.',
      ),
    ],
  ),
  _Topic(
    Icons.place_outlined,
    'Places',
    'In Places: rings when you arrive, not at a time.',
    <(String, String)>[
      (
        'Set one',
        'Pick a place on the map and how far before it to ring. Leave plenty '
            'of distance on a fast train.',
      ),
      (
        'Snooze by distance',
        'Snooze, and it rings again closer to the place.',
      ),
      (
        'What it needs',
        'Location set to "Allow all the time" and GPS on. It works without '
            'internet, but GPS is weak in tunnels and undergrounds.',
      ),
    ],
  ),
  _Topic(
    Icons.insights_rounded,
    'Sleep and journal',
    'Optional. Estimates from movement and, if you allow it, sound.',
    <(String, String)>[
      (
        'Track a night',
        'Plug the phone in, lay it face down on the mattress near your '
            'pillow, uncovered, and tap Start sleep. Your wake alarm ends the '
            'night.',
      ),
      (
        'Correct anything',
        'Tap ⋮ on a night to edit its times or delete it, or hold it to '
            'select several. Open a night to change its rating, tags and '
            'note, or to delete single sounds.',
      ),
      (
        'Add a night by hand',
        'At the end of the Journal. Naps count too.',
      ),
      (
        'What the score means',
        'How long, how regular and how calm. It is a guide, not a diagnosis: '
            'this is not a medical device.',
      ),
    ],
  ),
  _Topic(
    Icons.volume_up_outlined,
    'If an alarm did not ring',
    'Settings, "Permissions", shows what is missing and fixes it.',
    <(String, String)>[
      (
        'Silent mode and Do Not Disturb',
        'Timed alarms ring in silent mode. In Do Not Disturb they ring as '
            'long as alarms are allowed; "Total silence" mutes every app.',
      ),
      (
        'Phone switched off',
        'An app cannot switch the phone on. After a restart, an alarm missed '
            'by less than half an hour rings at once; an older one leaves a '
            'notice.',
      ),
      (
        'Force stop and battery savers',
        'After "Force stop", Android blocks every alarm until you open the '
            'app. Some brands close apps by themselves: allow autostart and '
            'set battery use to "No restrictions".',
      ),
      (
        'When it matters',
        'Set a second alarm on another device. No app can promise to ring.',
      ),
    ],
  ),
  _Topic(
    Icons.lock_outline_rounded,
    'Your data',
    'Everything stays on this phone.',
    <(String, String)>[
      (
        'New phone',
        'Settings, "Back up" writes one file. Open it on the new phone with '
            '"Restore". Places and app alarms come back switched off.',
      ),
      (
        'Delete everything',
        'Settings, "Erase all data".',
      ),
    ],
  ),
];

/// "How it works": every part of the app in a few sentences.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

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
                    Text('How it works', style: s.display(48)),
                    const SizedBox(height: 10),
                    Text(
                      '${AppConstants.appName} wakes you, reminds you, and '
                      'rings when you arrive.',
                      style: s.sans(
                        16,
                        weight: FontWeight.w400,
                        color: s.inkMuted,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 20),
                    for (int i = 0; i < _topics.length; i++) ...<Widget>[
                      _TopicPanel(index: i + 1, topic: _topics[i]),
                      const SizedBox(height: 12),
                    ],
                    const SizedBox(height: 8),
                    SignalButton(
                      label: 'See the introduction again',
                      tone: SignalButtonTone.ghost,
                      onPressed: () =>
                          context.push('${AppRoutes.welcome}?replay=1'),
                    ),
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

/// One topic, closed until tapped.
class _TopicPanel extends StatefulWidget {
  const _TopicPanel({required this.index, required this.topic});
  final int index;
  final _Topic topic;

  @override
  State<_TopicPanel> createState() => _TopicPanelState();
}

class _TopicPanelState extends State<_TopicPanel> {
  late bool _open = widget.index == 1;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final _Topic t = widget.topic;
    return Panel(
      padding: const EdgeInsets.fromLTRB(20, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(
            expanded: _open,
            child: PressScale(
              onTap: () => setState(() => _open = !_open),
              semanticLabel: '${t.title}. ${t.lead}',
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: <Widget>[
                      Icon(t.icon, color: s.signal),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              twoDigits(widget.index),
                              style: s.mono(10, color: s.inkFaint),
                            ),
                            Text(t.title, style: s.display(26)),
                            const SizedBox(height: 3),
                            Text(
                              t.lead,
                              style: s.sans(
                                13.5,
                                weight: FontWeight.w400,
                                color: s.inkMuted,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedRotation(
                        turns: _open ? 0.5 : 0,
                        duration: Survey.medium,
                        child: Icon(
                          Icons.expand_more_rounded,
                          color: s.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: Survey.medium,
            curve: Survey.settle,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      for (final (String q, String a) in t.points)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            border: Border(top: BorderSide(color: s.hairline)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                q,
                                style: s.sans(15, weight: FontWeight.w600),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                a,
                                style: s.sans(
                                  14.5,
                                  weight: FontWeight.w400,
                                  color: s.inkMuted,
                                  height: 1.5,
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
    );
  }
}
