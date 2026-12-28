import 'dart:convert';

import '../../../core/utils/time_format.dart';
import '../../../core/constants/app_constants.dart';
import '../../alarms/domain/alarm.dart';
import '../../alarms/domain/alarm_enums.dart';
import '../domain/sleep_night.dart';
import '../domain/sleep_state.dart';
import '../domain/wake_alarm.dart';

/// What a file contained.
class SleepImport {
  const SleepImport({
    this.nights = const <SleepNight>[],
    this.alarms = const <WakeAlarm>[],
    this.places = const <Alarm>[],
    this.settings,
    this.skipped = 0,
  });

  final List<SleepNight> nights;
  final List<WakeAlarm> alarms;

  /// Switched off: nothing watches the location without being asked to.
  final List<Alarm> places;
  final SleepSettings? settings;

  /// Records that could not be read.
  final int skipped;
}

/// Files in and out: our own backup (JSON), a spreadsheet export (CSV), and
/// the night-per-row CSV other sleep trackers export, so switching keeps the
/// history.
class SleepTransfer {
  const SleepTransfer._();

  /// Without the app's name, so a backup survives renaming the app. The
  /// second is what older versions wrote.
  static const String _format = 'alarm-sleep-backup';
  static const Set<String> _formats = <String>{_format, 'geo-alarm-sleep'};

  /// Newest layout this version can read. 3 has app alarms, which older
  /// versions would mistake for wake alarms.
  static const int _version = 3;

  static String backup({
    required List<SleepNight> nights,
    required List<WakeAlarm> alarms,
    required SleepSettings settings,
    List<Alarm> places = const <Alarm>[],
  }) =>
      jsonEncode(<String, dynamic>{
        'format': _format,
        'version': alarms.any((WakeAlarm a) => a.isApp) ? _version : 2,
        'settings': settings.toJson(),
        'alarms': <Object>[
          for (final WakeAlarm a in alarms)
            if (!a.nap) a.toJson(),
        ],
        'places': <Object>[for (final Alarm p in places) p.toJson()],
        'nights': <Object>[
          for (final SleepNight n in nights)
            <String, dynamic>{
              'id': n.id,
              'start': n.start.toIso8601String(),
              'end': n.end.toIso8601String(),
              'summary': n.summaryJson(),
              'detail': n.detailJson(),
            },
        ],
      });

  static String csv(List<SleepNight> nights) {
    String two(DateTime d) =>
        '${isoDateLabel(d)} ${clockLabel(d.hour, d.minute)}';
    final StringBuffer out = StringBuffer(
      'start,end,in_bed_min,asleep_min,deep_min,light_min,awake_min,'
      'fell_asleep_after_min,awakenings,snoring_min,rating,tags,note,source\n',
    );
    for (final SleepNight n in nights) {
      final NightTotals t = n.totals;
      out.writeln(
        <Object?>[
          two(n.start), two(n.end), t.inBed, t.asleep, t.deep, t.light, //
          t.awake, t.latency, t.awakenings, t.snoring,
          n.rating == 0 ? null : n.rating,
          n.tags.join(' '), n.note, n.source.name,
        ].map(_cell).join(','),
      );
    }
    return out.toString();
  }

  static String _cell(Object? value) {
    String s = value?.toString() ?? '';
    // A note starting with = + - @ would run as a formula in a spreadsheet.
    if (value is String && RegExp(r'^[=+\-@\t]').hasMatch(s)) s = "'$s";
    return s.contains(RegExp('[",\n\r]')) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  /// Reads either format; throws [FormatException] for anything else.
  static SleepImport parse(String text) {
    final String body = text.startsWith('\uFEFF') ? text.substring(1) : text;
    if (body.trimLeft().startsWith('{')) return _backup(body);
    final List<List<String>> rows = parseCsv(body);
    if (rows.any((List<String> r) => _isNightHeader(r))) return _nights(rows);
    throw const FormatException(
      'This file is neither a ${AppConstants.appName} backup nor a sleep CSV '
      'the app can read.',
    );
  }

  static SleepImport _backup(String body) {
    Object? j;
    try {
      j = jsonDecode(body);
    } on FormatException {
      throw const FormatException('This backup file is damaged.');
    }
    if (j is! Map<String, dynamic> || !_formats.contains(j['format'])) {
      throw const FormatException(
        'This is not a ${AppConstants.appName} backup.',
      );
    }
    if (j['version'] case final num v when v > _version) {
      throw const FormatException(
        'This backup was made by a newer version. Update the app first.',
      );
    }
    int skipped = 0;
    final List<SleepNight> nights = <SleepNight>[];
    final Object? rows = j['nights'];
    for (final Object? n in rows is List ? rows : const <Object?>[]) {
      try {
        final Map<String, dynamic> m = n! as Map<String, dynamic>;
        final SleepNight night = SleepNight.fromParts(
          id: m['id'] as String,
          start: DateTime.parse(m['start'] as String),
          end: DateTime.parse(m['end'] as String),
          summary: m['summary'] as Map<String, dynamic>,
          detail: m['detail'] as Map<String, dynamic>? ?? const {},
        );
        if (!night.end.isAfter(night.start)) {
          throw const FormatException('empty night');
        }
        nights.add(night);
      } catch (_) {
        skipped++;
      }
    }
    List<T> each<T>(Object? list, T Function(Map<String, dynamic>) read) {
      final List<T> out = <T>[];
      for (final Object? o in list is List ? list : const <Object?>[]) {
        try {
          out.add(read(o! as Map<String, dynamic>));
        } catch (_) {
          skipped++;
        }
      }
      return out;
    }

    final List<WakeAlarm> alarms = each(j['alarms'], WakeAlarm.fromJson);
    final List<Alarm> places = each(
      j['places'],
      (Map<String, dynamic> m) => Alarm.fromJson(m).copyWith(
        isEnabled: false,
        state: AlarmState.idle,
        snoozeUntil: null,
        snoozeTargetMetres: null,
        lastTriggeredAt: null,
      ),
    );
    return SleepImport(
      nights: nights,
      alarms: alarms,
      places: places,
      settings: j['settings'] is Map<String, dynamic>
          ? SleepSettings.fromJson(j['settings'] as Map<String, dynamic>)
          : null,
      skipped: skipped,
    );
  }

  // ------------------------------------------- a CSV with one row a night ----

  static bool _isNightHeader(List<String> r) =>
      r.length > 5 && r[0] == 'Id' && r[1] == 'Tz' && r[2] == 'From';

  /// Each night has its own header row, because the movement columns are
  /// named after their clock times.
  static SleepImport _nights(List<List<String>> rows) {
    final List<SleepNight> nights = <SleepNight>[];
    int skipped = 0;
    List<String>? header;
    for (final List<String> row in rows) {
      if (_isNightHeader(row)) {
        header = row;
        continue;
      }
      // Continuation rows (noise levels) have an empty id.
      if (header == null || row.isEmpty || row[0].isEmpty) continue;
      try {
        nights.add(_csvNight(header, row));
      } catch (_) {
        skipped++;
      }
    }
    return SleepImport(nights: nights, skipped: skipped);
  }

  static SleepNight _csvNight(List<String> header, List<String> row) {
    String cell(String name) {
      final int i = header.indexOf(name);
      return i >= 0 && i < row.length ? row[i].trim() : '';
    }

    final DateTime start = _csvDate(cell('From'));
    final DateTime end = _csvDate(cell('To'));
    if (!end.isAfter(start)) throw const FormatException('empty night');
    final int inBed = end.difference(start).inMinutes;
    // "Hours" already leaves out the time awake.
    final double? hours = double.tryParse(cell('Hours'));
    final int asleep = hours == null || hours <= 0
        ? inBed
        : (hours * 60).round().clamp(0, inBed);
    // Share of sleep that was deep; negative or missing = unknown.
    final double deepShare = double.tryParse(cell('DeepSleep')) ?? -1;
    final int? deep =
        deepShare > 0 && deepShare <= 1 ? (asleep * deepShare).round() : null;
    final int snoreSeconds = int.tryParse(cell('Snore')) ?? -1;

    final String comment = cell('Comment');
    final RegExp tag = RegExp(r'#([\p{L}\p{N}_-]+)', unicode: true);
    return SleepNight(
      id: 'csv-${row[0].trim()}',
      start: start,
      end: end,
      source: NightSource.imported,
      quality: deep == null ? NightQuality.timesOnly : NightQuality.good,
      rating: (double.tryParse(cell('Rating')) ?? 0).round().clamp(0, 5),
      tags: <String>{
        for (final RegExpMatch m in tag.allMatches(comment))
          m.group(1)!.toLowerCase(),
      }.toList(),
      note: comment.replaceAll(tag, '').replaceAll(RegExp(r'\s+'), ' ').trim(),
      totals: NightTotals(
        inBed: inBed,
        asleep: asleep,
        deep: deep,
        light: deep == null ? null : asleep - deep,
        awake: inBed - asleep,
        snoring: snoreSeconds < 0 ? null : (snoreSeconds / 60).round(),
      ),
    );
  }

  /// `27. 05. 2014 16:52`, in the local time of the sleeper.
  static DateTime _csvDate(String s) {
    final RegExpMatch? m =
        RegExp(r'^(\d{1,2})\.\s*(\d{1,2})\.\s*(\d{4})\s+(\d{1,2}):(\d{2})')
            .firstMatch(s);
    if (m == null) throw FormatException('date: $s');
    int g(int i) => int.parse(m.group(i)!);
    return DateTime(g(3), g(2), g(1), g(4), g(5));
  }

  /// RFC 4180: quoted cells may hold commas, quotes and line breaks.
  static List<List<String>> parseCsv(String text) {
    final List<List<String>> rows = <List<String>>[];
    List<String> row = <String>[];
    final StringBuffer cell = StringBuffer();
    bool quoted = false;
    void endCell() {
      row.add(cell.toString());
      cell.clear();
    }

    void endRow() {
      endCell();
      if (row.length > 1 || row.first.isNotEmpty) rows.add(row);
      row = <String>[];
    }

    for (int i = 0; i < text.length; i++) {
      final String c = text[i];
      if (quoted) {
        if (c != '"') {
          cell.write(c);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == ',') {
        endCell();
      } else if (c == '\n') {
        endRow();
      } else if (c != '\r') {
        cell.write(c);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) endRow();
    return rows;
  }
}
