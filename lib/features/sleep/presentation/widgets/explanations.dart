import 'package:flutter/material.dart';

import '../../../../core/ui/info.dart';

/// Behind the "i" at Smart wake.
const Info smartWakeInfo = Info('Smart wake', <InfoPoint>[
  InfoPoint(
    Icons.nights_stay_outlined,
    'How it works',
    'While you track the night, the phone feels how you move. When you stir '
        'in the minutes before your alarm, you are likely in light sleep, and '
        'waking up is easier.',
  ),
  InfoPoint(
    Icons.alarm_on_rounded,
    'Always ring',
    'Rings at the first light moment. If there is none, it rings at the time '
        'you set, never later. Right for work, school and anything that '
        'matters.',
  ),
  InfoPoint(
    Icons.bedtime_outlined,
    'Only in light sleep',
    'Rings at the first light moment. If you sleep deeply all the way, it '
        'does not ring at all and leaves a notice. Right for days when you '
        'may sleep in.',
  ),
  InfoPoint(
    Icons.shield_outlined,
    'When it cannot tell, it rings',
    'If the night was not tracked, tracking began less than 90 minutes '
        'before, or the phone felt no movement, both choices ring at the '
        'time you set.',
  ),
  InfoPoint(
    Icons.info_outline_rounded,
    'It is an estimate',
    'Movement is a hint, not a measurement of sleep. Do not use "Only in '
        'light sleep" for anything you cannot miss.',
  ),
]);

/// Behind every "i" about app alarms.
const Info appAlarmInfo = Info('Strictly by notification', <InfoPoint>[
  InfoPoint(
    Icons.notifications_active_outlined,
    'A notification sets it off',
    'It rings when the app you picked shows a notification on this phone. No '
        'notification, no alarm: the app\'s own notifications must be on and '
        'the chat not muted.',
  ),
  InfoPoint(
    Icons.call_outlined,
    'Messages, not calls',
    'Calls and online meetings stay silent unless you switch them on. Then '
        'each rings once, however many people join or leave. A few apps do '
        'not mark their calls, so one may be missed or taken for a message.',
  ),
  InfoPoint(
    Icons.short_text_rounded,
    'It knows what the notification says',
    'Not what is inside the app. Of a mail that is usually the sender, the '
        'subject and the beginning, about 1,000 characters. Words further '
        'down, or in attachments, are not found.',
  ),
  InfoPoint(
    Icons.visibility_off_outlined,
    'Some text is hidden',
    'Android 15 and later hide one-time passwords and other sensitive text. '
        'Apps can also be set to show no content.',
  ),
  InfoPoint(
    Icons.lock_outline_rounded,
    'It stays with you',
    'Only apps you picked are read, only on this phone, only to compare. '
        'Nothing is saved, sent, answered or dismissed.',
  ),
  InfoPoint(
    Icons.toggle_off_outlined,
    'Optional',
    'Off until you allow it. Stop it any time in Settings, App alarms.',
  ),
]);
