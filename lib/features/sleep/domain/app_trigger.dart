import 'package:flutter/foundation.dart';

import '../../../core/utils/time_format.dart';

/// Which notifications of an app set off its alarm.
enum AppMatch {
  any('Any notification', 'Whatever it says.'),
  title(
    'From someone',
    'A person, a group or a mail address: looks only at who it is from.',
  ),
  words(
    'With certain words',
    'Anywhere in it, in any order. Put words in "quotes" to find exactly '
        'those.',
  );

  const AppMatch(this.label, this.about);
  final String label;
  final String about;

  static AppMatch parse(Object? name) =>
      values.asNameMap()[name] ??
      (throw FormatException('unknown match: $name'));
}

/// What sets off an [AlarmKind.app] alarm.
///
/// The native listener compares notifications with it (NotifyRule.kt reads
/// the same keys); nothing of a notification ever reaches Dart.
@immutable
class AppTrigger {
  const AppTrigger({
    this.package = '',
    this.name = '',
    this.match = AppMatch.any,
    this.words = const <String>[],
    this.except = const <String>[],
    this.exceptFrom = const <String>[],
    this.from,
    this.to,
    this.gapMinutes = 5,
    this.calls = false,
    this.once = false,
  });

  factory AppTrigger.fromJson(Map<String, dynamic> j) {
    List<String> words(String key) => <String>[
          for (final Object? w in j[key] as List<dynamic>? ?? const [])
            if (w is String && w.trim().isNotEmpty) w.trim(),
        ];
    int? minute(String key) {
      final int m = (j[key] as num?)?.toInt() ?? -1;
      return m >= 0 && m < 1440 ? m : null;
    }

    final int? from = minute('from');
    final int? to = minute('to');
    final AppTrigger t = AppTrigger(
      package: j['package'] as String? ?? '',
      name: j['name'] as String? ?? '',
      match: AppMatch.parse(j['match']),
      words: words('words'),
      except: words('except'),
      exceptFrom: words('exceptFrom'),
      from: to == null ? null : from,
      to: from == null ? null : to,
      gapMinutes: ((j['gap'] as num?)?.toInt() ?? 5).clamp(0, 1440),
      calls: j['calls'] as bool? ?? false,
      once: j['once'] as bool? ?? false,
    );
    if (t.problem != null) throw FormatException(t.problem!);
    return t;
  }

  /// Android's id of the app, and its name when it was picked.
  final String package;
  final String name;
  final AppMatch match;

  /// One of these is enough. Not used by [AppMatch.any].
  final List<String> words;

  /// Any of these keeps it silent.
  final List<String> except;

  /// Silent when it is from one of these, whatever it says.
  final List<String> exceptFrom;

  /// Minutes of the day, both or neither; may run past midnight.
  final int? from;
  final int? to;

  /// Quiet for this long after an answer.
  final int gapMinutes;

  /// Calls and online meetings too, once each. Otherwise only messages.
  final bool calls;

  /// Switches itself off after it rang.
  final bool once;

  static const int maxWords = 20;

  bool get allDay => from == null || to == null || from == to;

  /// Why it could never ring, or null when it is complete.
  String? get problem {
    if (package.isEmpty) return 'Choose an app first.';
    if (match != AppMatch.any && words.isEmpty) {
      return match == AppMatch.title
          ? 'Add who it should be from.'
          : 'Add at least one word.';
    }
    final Set<String> never = <String>{
      for (final String n in exceptFrom) n.toLowerCase(),
    };
    if (match == AppMatch.title &&
        words.every((String w) => never.contains(w.toLowerCase()))) {
      return '${_list(words)} cannot both ring and never ring.';
    }
    return null;
  }

  static String _list(List<String> words) => words.length < 2
      ? words.join()
      : '${words.sublist(0, words.length - 1).join(', ')} or ${words.last}';

  /// `from Mum or Dad`, `with "server down"`, `any notification`.
  String get what => switch (match) {
        AppMatch.any => 'any notification',
        AppMatch.title => 'from ${_list(words)}',
        AppMatch.words => 'with ${_list(<String>[
                for (final String w in words)
                  w.startsWith('"') || w.startsWith('\u201c') ? w : '"$w"',
              ])}',
      };

  /// `never from Dad`, or nothing.
  String get never =>
      exceptFrom.isEmpty ? '' : 'never from ${_list(exceptFrom)}';

  static String clock(int minutes) => clockLabel(minutes ~/ 60, minutes % 60);

  String get hours => allDay ? '' : '${clock(from!)} to ${clock(to!)}';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'package': package,
        'name': name,
        'match': match.name,
        'words': words,
        'except': except,
        'exceptFrom': exceptFrom,
        if (!allDay) 'from': from,
        if (!allDay) 'to': to,
        'gap': gapMinutes,
        'calls': calls,
        'once': once,
      };

  AppTrigger copyWith({
    String? package,
    String? name,
    AppMatch? match,
    List<String>? words,
    List<String>? except,
    List<String>? exceptFrom,
    (int, int)? Function()? hours,
    int? gapMinutes,
    bool? calls,
    bool? once,
  }) {
    final (int, int)? h = hours?.call();
    return AppTrigger(
      package: package ?? this.package,
      name: name ?? this.name,
      match: match ?? this.match,
      words: words ?? this.words,
      except: except ?? this.except,
      exceptFrom: exceptFrom ?? this.exceptFrom,
      from: hours == null ? from : h?.$1,
      to: hours == null ? to : h?.$2,
      gapMinutes: gapMinutes ?? this.gapMinutes,
      calls: calls ?? this.calls,
      once: once ?? this.once,
    );
  }
}

/// An app on this phone that an alarm can be set for.
@immutable
class InstalledApp {
  const InstalledApp(this.package, this.name);
  final String package;
  final String name;
}

/// Android's "Notification access" and the user's agreement to use it.
@immutable
class AppAccess {
  const AppAccess({
    this.supported = true,
    this.granted = false,
    this.consent = false,
  });
  final bool supported;
  final bool granted;

  /// Agreed on the disclosure screen. Without it nothing is read, even if
  /// Android would allow it.
  final bool consent;

  bool get ready => supported && granted && consent;
}
