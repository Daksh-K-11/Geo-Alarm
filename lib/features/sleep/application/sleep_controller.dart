import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/time_format.dart';
import '../../../providers/app_providers.dart';
import '../data/drift_sleep_repository.dart';
import '../data/native_sleep_engine.dart';
import '../data/sleep_transfer.dart';
import '../domain/sleep_analyzer.dart';
import '../domain/sleep_engine.dart';
import '../domain/sleep_night.dart';
import '../domain/sleep_repository.dart';
import '../domain/sleep_state.dart';
import '../domain/wake_alarm.dart';

final Provider<SleepEngine> sleepEngineProvider =
    Provider<SleepEngine>((Ref ref) => const NativeSleepEngine());

final Provider<SleepRepository> sleepRepositoryProvider =
    Provider<SleepRepository>(
  (Ref ref) => DriftSleepRepository(ref.watch(databaseProvider)),
);

/// Live state of the native engine: alarms, ring, recording, sounds.
final StreamProvider<SleepSnapshot> sleepSnapshotProvider =
    StreamProvider<SleepSnapshot>(
  (Ref ref) => ref.watch(sleepEngineProvider).watch(),
);

/// All nights, newest first, without per-minute detail.
final StreamProvider<List<SleepNight>> nightsProvider =
    StreamProvider<List<SleepNight>>(
  (Ref ref) => ref.watch(sleepRepositoryProvider).watchAll(),
);

/// One night in full; reloaded whenever any night changes.
final nightProvider = FutureProvider.autoDispose
    .family<SleepNight?, String>((Ref ref, String id) {
  ref.watch(nightsProvider);
  return ref.watch(sleepRepositoryProvider).byId(id);
});

final Provider<SleepController> sleepControllerProvider =
    Provider<SleepController>(
  (Ref ref) => SleepController(
    engine: ref.watch(sleepEngineProvider),
    nights: ref.watch(sleepRepositoryProvider),
  ),
);

/// Everything the sleep screens do that is more than one engine call.
class SleepController {
  SleepController({
    required this.engine,
    required this.nights,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final SleepEngine engine;
  final SleepRepository nights;
  final DateTime Function() _clock;

  static const AppLogger _log = AppLogger('SleepController');

  /// Shorter recordings are a change of mind, not a night.
  static const Duration minimumNight = Duration(minutes: 10);

  Future<List<String>>? _collecting;

  /// Rings once in [minutes] from now.
  Future<void> startNap(int minutes) {
    final DateTime at = _clock().add(Duration(minutes: minutes));
    return engine.saveAlarm(
      WakeAlarm(
        id: 'nap-${const Uuid().v4()}',
        hour: at.hour,
        minute: at.minute,
        dateMillis: at.millisecondsSinceEpoch,
        nap: true,
        label: 'Nap',
        smartMinutes: 0,
        rampSeconds: 30,
        snoozeMinutes: 5,
        maxSnoozes: 1,
      ),
    );
  }

  /// Analyses and stores finished recordings; returns their ids, newest last.
  /// A recording is removed from the engine only after it is safely stored.
  Future<List<String>> collectNights() =>
      _collecting ??= _collect().whenComplete(() => _collecting = null);

  Future<List<String>> _collect() async {
    final List<String> stored = <String>[];
    for (final Map<String, dynamic> raw in await engine.finishedNights()) {
      final String id = raw['id'] as String;
      try {
        final SleepNight night = parseRecording(raw);
        if (night.end.difference(night.start) < minimumNight) {
          await engine.forgetNight(id);
          await engine.deleteClips(id);
          continue;
        }
        await nights.save(night);
        await engine.forgetNight(id);
        stored.add(id);
      } catch (error, stack) {
        _log.e('Could not store $id; it stays on disk', error, stack);
      }
    }
    return stored;
  }

  static SleepNight parseRecording(Map<String, dynamic> raw) {
    DateTime at(Object? ms) =>
        DateTime.fromMillisecondsSinceEpoch((ms! as num).toInt());
    // A crash can cut the last line short; skip what does not parse.
    Iterable<List<String>> lines(String key) => (raw[key] as String? ?? '')
        .split('\n')
        .where((String l) => l.isNotEmpty)
        .map((String l) => l.split(','));

    final List<SleepEpoch> epochs = <SleepEpoch>[];
    for (final List<String> f in lines('epochs')) {
      final int? ms = int.tryParse(f[0]);
      final double? activity = f.length > 1 ? double.tryParse(f[1]) : null;
      if (ms == null || activity == null) continue;
      epochs.add(
        SleepEpoch(
          at(ms),
          activity,
          db: f.length > 3 ? double.tryParse(f[3]) : null,
        ),
      );
    }
    final List<SoundEvent> sounds = <SoundEvent>[];
    for (final List<String> f in lines('events')) {
      final int? ms = int.tryParse(f[0]);
      final int? length = f.length > 1 ? int.tryParse(f[1]) : null;
      if (ms == null || length == null || f.length < 4) continue;
      sounds.add(
        SoundEvent(
          at: at(ms),
          duration: Duration(milliseconds: length),
          kind: SoundKind.parse(f[2]),
          peakDb: double.tryParse(f[3]) ?? -40,
          clipPath:
              f.length > 4 && f[4].isNotEmpty ? '${raw['dir']}/${f[4]}' : null,
        ),
      );
    }
    return SleepAnalyzer.analyse(
      id: raw['id'] as String,
      start: at(raw['startedAt']),
      end: at(raw['endedAt']),
      epochs: epochs,
      sounds: sounds,
    );
  }

  /// Why [start] to [end] cannot be a night, or null if it can. [except] is
  /// the night being edited.
  static String? problemWith(
    DateTime start,
    DateTime end, {
    required DateTime now,
    Iterable<SleepNight> nights = const <SleepNight>[],
    String? except,
  }) {
    if (!end.isAfter(start)) return 'Waking up has to come after bedtime.';
    if (end.isAfter(now)) return 'That night is not over yet.';
    if (end.difference(start) > const Duration(hours: 24)) {
      return 'A night cannot be longer than 24 hours.';
    }
    for (final SleepNight n in nights) {
      if (n.id == except) continue;
      if (n.start.isBefore(end) && n.end.isAfter(start)) {
        return 'This overlaps the night that ended '
            '${isoDateLabel(n.end)} at '
            '${clockLabel(n.end.hour, n.end.minute)}. '
            'Edit or delete that one first.';
      }
    }
    return null;
  }

  /// Adds a night by hand; returns its id.
  Future<String> addManual(DateTime start, DateTime end, {int? asleep}) async {
    final int minutes = end.difference(start).inMinutes;
    final int slept = (asleep ?? minutes).clamp(0, minutes);
    final String id = 'manual-${const Uuid().v4()}';
    await nights.save(
      SleepNight(
        id: id,
        start: start,
        end: end,
        source: NightSource.manual,
        quality: NightQuality.timesOnly,
        totals: NightTotals(
          inBed: minutes,
          asleep: slept,
          awake: minutes - slept,
        ),
      ),
    );
    return id;
  }

  /// New times, and for nights without a recording how long was slept.
  Future<void> retime(
    SleepNight night,
    DateTime start,
    DateTime end, {
    int? asleep,
  }) async {
    // Read again: rating, tags or note may have changed since it was opened.
    final SleepNight latest = await nights.byId(night.id) ?? night;
    SleepNight next = SleepAnalyzer.retime(latest, start, end);
    if (asleep != null && next.stages.isEmpty) {
      final int inBed = next.totals.inBed;
      final int slept = asleep.clamp(0, inBed);
      next = next.copyWith(
        totals: NightTotals(
          inBed: inBed,
          asleep: slept,
          awake: inBed - slept,
          snoring: latest.totals.snoring,
        ),
      );
    }
    await nights.save(next);
  }

  /// How long a deletion can be undone; the sound clips go after that.
  static const Duration undoTime = Duration(seconds: 8);
  final Set<Timer> _pending = <Timer>{};

  void _afterUndoTime(Future<void> Function() action, List<Timer> mine) {
    late final Timer t;
    t = Timer(undoTime, () {
      _pending.remove(t);
      action().catchError(
        (Object e, StackTrace s) => _log.e('clean-up failed', e, s),
      );
    });
    _pending.add(t);
    mine.add(t);
  }

  void _cancel(List<Timer> timers) {
    for (final Timer t in timers) {
      t.cancel();
      _pending.remove(t);
    }
  }

  /// Deletes nights; the returned function brings them back.
  Future<Future<void> Function()> deleteNights(Iterable<String> ids) async {
    final List<SleepNight> gone = <SleepNight>[];
    for (final String id in ids.toList()) {
      final SleepNight? n = await nights.byId(id);
      if (n == null) continue;
      await nights.delete(id);
      gone.add(n);
    }
    final List<Timer> timers = <Timer>[];
    _afterUndoTime(
      () async {
        for (final SleepNight n in gone) {
          await engine.deleteClips(n.id);
        }
      },
      timers,
    );
    return () async {
      _cancel(timers);
      for (final SleepNight n in gone) {
        await nights.save(n);
      }
    };
  }

  /// Removes one sound from a night; the returned function brings it back.
  Future<Future<void> Function()> deleteSound(String id, SoundEvent e) async {
    Future<void> put(List<SoundEvent> Function(List<SoundEvent>) change) async {
      final SleepNight? n = await nights.byId(id);
      if (n == null) return;
      final List<SoundEvent> sounds = change(n.sounds)
        ..sort((SoundEvent a, SoundEvent b) => a.at.compareTo(b.at));
      final NightTotals t = n.totals;
      await nights.save(
        n.copyWith(
          sounds: sounds,
          totals: NightTotals(
            inBed: t.inBed,
            asleep: t.asleep,
            deep: t.deep,
            light: t.light,
            awake: t.awake,
            latency: t.latency,
            awakenings: t.awakenings,
            snoring:
                t.snoring == null ? null : SleepAnalyzer.snoreMinutes(sounds),
          ),
        ),
      );
    }

    bool same(SoundEvent o) =>
        o.at == e.at && o.kind == e.kind && o.clipPath == e.clipPath;
    await put((List<SoundEvent> all) => <SoundEvent>[
          for (final SoundEvent o in all)
            if (!same(o)) o,
        ]);
    final List<Timer> timers = <Timer>[];
    if (e.clipPath != null) {
      _afterUndoTime(() => engine.deleteClip(e.clipPath!), timers);
    }
    return () async {
      _cancel(timers);
      await put((List<SoundEvent> all) => <SoundEvent>[...all, e]);
    };
  }

  /// Renames [tag] on every night, or removes it when [to] is empty.
  Future<void> renameTag(String tag, String to) async {
    final String clean = cleanTag(to);
    for (final SleepNight n in await nights.getAll()) {
      if (!n.tags.contains(tag)) continue;
      await nights.saveSummary(
        n.copyWith(
          tags: <String>{
            for (final String t in n.tags)
              if (t != tag) t else if (clean.isNotEmpty) clean,
          }.toList(),
        ),
      );
    }
  }

  static String cleanTag(String raw) =>
      raw.replaceAll(RegExp('[#,]'), '').trim().toLowerCase();

  /// Clips of nights deleted just before the app was closed.
  Future<void> dropOrphanClips() async => engine.dropOrphanClips(
        <String>[for (final SleepNight n in await nights.getAll()) n.id],
      );

  /// Deletes sound clips older than the user's limit (0 = keep).
  Future<void> pruneClips(int days) async {
    if (days <= 0) return;
    final DateTime limit = _clock().subtract(Duration(days: days));
    for (final SleepNight n in await nights.getAll()) {
      if (n.source == NightSource.tracked && n.end.isBefore(limit)) {
        await engine.deleteClips(n.id);
      }
    }
  }

  /// Adds what is in [text]; nights and alarms already here are replaced by
  /// the file's version, everything else is kept.
  Future<SleepImport> import(String text) async {
    final SleepImport data = SleepTransfer.parse(text);
    for (final SleepNight n in data.nights) {
      await nights.save(n);
    }
    final DateTime now = _clock();
    for (final WakeAlarm a in data.alarms) {
      // A one-time alarm from the past must not look as if it will ring, and
      // no notification is read without being asked to on this phone.
      await engine.saveAlarm(
        a.enabled && (a.isApp || a.nextRing(now) == null)
            ? a.copyWith(enabled: false)
            : a,
      );
    }
    if (data.settings != null) await engine.saveSettings(data.settings!);
    return data;
  }

  Future<void> eraseAll() async {
    _cancel(_pending.toList());
    await engine.eraseAll();
    await nights.deleteAll();
  }
}
