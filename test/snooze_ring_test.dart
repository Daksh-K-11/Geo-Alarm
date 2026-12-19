import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/theme/survey.dart';
import 'package:geo_alarm/features/alarms/presentation/widgets/alarm_card.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fakes.dart';
import 'package:geo_alarm/core/constants/app_constants.dart';
import 'package:geo_alarm/core/utils/app_foreground.dart';
import 'package:geo_alarm/database/app_database.dart';
import 'package:geo_alarm/features/alarms/data/drift_alarm_repository.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_enums.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_repository.dart';
import 'package:geo_alarm/features/alarms/domain/geofence_evaluator.dart';
import 'package:geo_alarm/features/location/data/place_search_service.dart';
import 'package:geo_alarm/features/settings/data/drift_settings_repository.dart';
import 'package:geo_alarm/features/settings/domain/app_settings.dart';
import 'package:geo_alarm/features/settings/domain/settings_repository.dart';
import 'package:geo_alarm/services/alarm_service.dart';
import 'package:geo_alarm/services/audio_service.dart';
import 'package:geo_alarm/services/notification_service.dart';
import 'package:geo_alarm/services/vibration_service.dart';
import 'package:geo_alarm/services/wake_lock_service.dart';

Alarm _alarm({
  String id = 'a',
  double radius = 1000,
  double fraction = 0.5,
  double? target,
  double? rangAt,
  AlarmState state = AlarmState.monitoring,
  DateTime? lastTriggeredAt,
  ScheduleType schedule = ScheduleType.always,
  RepeatMode repeat = RepeatMode.once,
}) =>
    Alarm(
      id: id,
      title: 'Central',
      latitude: 13.08,
      longitude: 80.27,
      triggerDistance: radius,
      snoozeFraction: fraction,
      snoozeTargetMetres: target,
      ringDistanceMetres: rangAt,
      state: state,
      lastTriggeredAt: lastTriggeredAt,
      scheduleType: schedule,
      repeatMode: repeat,
      createdAt: DateTime(2026, 12, 1),
    );

void main() {
  group('Distance snooze: model', () {
    test('snooze ring is a rounded fraction of the radius, always inside it',
        () {
      expect(_alarm(radius: 1000, fraction: 0.5).snoozeDistance, 500);
      expect(_alarm(radius: 1000, fraction: 0.25).snoozeDistance, 250);
      expect(_alarm(radius: 2400, fraction: 0.75).snoozeDistance, 1800);
      expect(_alarm(radius: 333, fraction: 0.5).snoozeDistance, 170);
      for (final double r in <double>[50, 120, 800, 5000, 20000]) {
        for (final double f in AppConstants.snoozeFractions) {
          final double? d = Alarm.snoozeMetresFor(r, f);
          if (d != null) {
            expect(d, lessThan(r));
            expect(d, greaterThanOrEqualTo(AppConstants.minSnoozeMetres));
          }
        }
      }
    });

    test('off, or a radius too small to tell apart, means no snooze', () {
      expect(_alarm(fraction: 0).canSnooze, isFalse);
      expect(_alarm(radius: 50, fraction: 0.25).snoozeDistance, isNull);
      // 25 m rounds to the 30 m floor: still inside the 50 m radius.
      expect(_alarm(radius: 50, fraction: 0.5).snoozeDistance, 30);
    });

    test('a late ring snoozes to half of where it rang, not past the user', () {
      // Rang at 980 m (normal entry): 500 m ring.
      expect(_alarm(rangAt: 980).pendingSnoozeTarget, 500);
      // Rang just outside the ring, by less than GPS jitter: half way in.
      expect(_alarm(rangAt: 520).pendingSnoozeTarget, 260);
      // Switched on while already 300 m away: 150 m, never 500 m.
      expect(_alarm(rangAt: 300).pendingSnoozeTarget, 150);
      // 40 m from the waypoint: nothing meaningful closer.
      expect(_alarm(rangAt: 40).pendingSnoozeTarget, isNull);
    });

    test('one snooze per arrival', () {
      final Alarm snoozed = _alarm(rangAt: 980).afterSnooze();
      expect(snoozed.snoozeTargetMetres, 500);
      expect(snoozed.state, AlarmState.monitoring);
      expect(snoozed.canSnooze, isFalse);
    });

    test('a snooze outranks "rang today" and the schedule, until it expires',
        () {
      final DateTime now = DateTime.now();
      final Alarm snoozed = _alarm(
        target: 500,
        lastTriggeredAt: now.subtract(const Duration(minutes: 5)),
      );
      expect(snoozed.isDoneToday, isTrue);
      expect(snoozed.isArmed, isTrue);
      expect(snoozed.isUpcoming(), isTrue);
      expect(AlarmStatus.of(snoozed, Survey.paper).label, 'Snoozed · 500 m');

      final Alarm stale = _alarm(
        target: 500,
        lastTriggeredAt: now.subtract(
          AppConstants.snoozeLifetime + const Duration(minutes: 1),
        ),
      );
      expect(stale.isSnoozeExpired(now), isTrue);
      expect(stale.isArmed, isFalse);
    });

    test('Stop ends a snooze', () {
      final Alarm stopped =
          _alarm(target: 500).afterDismiss(DateTime(2026, 12, 12));
      expect(stopped.snoozeTargetMetres, isNull);
      expect(stopped.state, AlarmState.completed);
    });

    test('kept moving while it rang: the ring moves in ahead of the user', () {
      final Alarm snoozed = _alarm(target: 500);
      expect(snoozed.tightenedSnooze(700), same(snoozed));
      expect(snoozed.tightenedSnooze(400)!.snoozeTargetMetres, 200);
      expect(
        snoozed.tightenedSnooze(520)!.snoozeTargetMetres,
        260,
      ); // jitter margin
      expect(snoozed.tightenedSnooze(40), isNull); // too close: stop instead
    });

    test('leaving well outside the radius abandons the snooze', () {
      final Alarm snoozed = _alarm(target: 500);
      expect(snoozed.leftAfterSnooze(1100, 20), isFalse); // still near
      expect(snoozed.leftAfterSnooze(1300, 20), isTrue);
      expect(snoozed.leftAfterSnooze(1300, 300), isFalse); // fix too rough
      expect(_alarm().leftAfterSnooze(5000, 10), isFalse); // not snoozed
    });
  });

  group('Distance snooze: geofence', () {
    test('rings at the inner ring, not at the outer radius', () {
      final GeofenceEvaluator ev = GeofenceEvaluator();
      final Alarm snoozed = _alarm(
        target: 500,
        lastTriggeredAt: DateTime.now(),
      );
      // Inside the 1 km radius but outside the 500 m snooze ring: quiet.
      expect(ev.evaluate(<Alarm>[snoozed], (_) => 800).toRing, isNull);
      // Crossing the snooze ring rings, with no exit needed.
      expect(ev.evaluate(<Alarm>[snoozed], (_) => 480).toRing?.id, 'a');
    });

    test('planner gap is measured to the snooze ring', () {
      final GeofenceEvaluator ev = GeofenceEvaluator();
      final GeofenceDecision d = ev.evaluate(
        <Alarm>[_alarm(target: 500, lastTriggeredAt: DateTime.now())],
        (_) => 800,
      );
      expect(d.gapMetres, 300);
    });

    test('"left" is judged against the full radius, not the snooze ring', () {
      final GeofenceEvaluator ev = GeofenceEvaluator();
      final Alarm snoozed = _alarm(
        target: 500,
        lastTriggeredAt: DateTime.now(),
      );
      ev.evaluate(<Alarm>[snoozed], (_) => 800);
      expect(ev.hasSeenOutside('a'), isFalse);
      ev.evaluate(<Alarm>[snoozed], (_) => 1500);
      expect(ev.hasSeenOutside('a'), isTrue);
    });
  });

  group('AlarmService', () {
    late MemoryAlarms alarms;
    late DateTime now;
    late AlarmService service;
    late _FakeNotifications notifications;
    late _FakeWakeLock wakeLock;

    setUp(() {
      alarms = MemoryAlarms();
      now = DateTime(2026, 12, 12, 8);
      notifications = _FakeNotifications();
      wakeLock = _FakeWakeLock();
      service = AlarmService(
        alarmRepository: alarms,
        settingsRepository:
            MemorySettings(const AppSettings(ringLimitMinutes: 5)),
        notificationService: notifications,
        audioService: _FakeAudio(),
        vibrationService: _FakeVibration(),
        wakeLockService: wakeLock,
        clock: () => now,
      );
    });

    test(
        'rings with the distance it rang at, and the wake lock outlasts the '
        'ring limit', () async {
      await service.trigger(_alarm(), 950);
      final Alarm saved = (await alarms.getById('a'))!;
      expect(saved.state, AlarmState.ringing);
      expect(saved.ringDistanceMetres, 950);
      expect(wakeLock.timeout, const Duration(minutes: 6));
      expect(notifications.shown, 1);
    });

    test('a second alarm never starts on top of a ringing one', () async {
      await service.trigger(_alarm(id: 'a'), 900);
      await service.trigger(_alarm(id: 'b'), 900);
      expect(service.ringingAlarmId, 'a');
      expect(await alarms.getById('b'), isNull); // untouched
      expect(notifications.shown, 1);
    });

    test('times out after the ring limit', () async {
      await service.trigger(_alarm(), 900);
      now = now.add(const Duration(minutes: 4, seconds: 59));
      expect(service.ringTimedOut(), isFalse);
      now = now.add(const Duration(seconds: 1));
      expect(service.ringTimedOut(), isTrue);
    });

    test('snooze silences and arms the inner ring', () async {
      await service.trigger(_alarm(), 980);
      final Alarm? snoozed = await service.snooze('a');
      expect(service.ringingAlarmId, isNull);
      expect(snoozed!.snoozeTargetMetres, 500);
      expect(snoozed.state, AlarmState.monitoring);
    });

    test('a ring that cannot snooze is stopped by Snooze', () async {
      await service.trigger(_alarm(fraction: 0), 980);
      final Alarm? after = await service.snooze('a');
      expect(after!.state, AlarmState.completed);
    });

    test('a snooze recorded elsewhere is left exactly as written', () async {
      await service.trigger(_alarm(), 980);
      final Alarm byUi = (await alarms.getById('a'))!.afterSnooze();
      await alarms.save(byUi);
      final Alarm? after = await service.snooze('a');
      expect(after, byUi);
    });

    test('release silences without touching the record', () async {
      await service.trigger(_alarm(), 980);
      final Alarm ringing = (await alarms.getById('a'))!;
      await service.release();
      expect(service.ringingAlarmId, isNull);
      expect(await alarms.getById('a'), ringing);
    });
  });

  group('Database upgrade v2 -> latest (existing installs)', () {
    test('keeps alarms, adds snooze defaults, points old tones at new files',
        () async {
      final AppDatabase db = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(
            setup: (rawDb) {
              rawDb.execute(_v2Schema);
              rawDb.execute(
                "INSERT INTO alarms (id, title, latitude, longitude, "
                "ringtone_path, ringtone_name, created_at) VALUES "
                "('old', 'Office', 13.0, 80.2, 'assets/sounds/radar.mp3', "
                "'Radar', 1764547200)",
              );
              rawDb.execute(
                "INSERT INTO alarms (id, title, latitude, longitude, "
                "ringtone_path, ringtone_name, created_at) VALUES "
                "('classic', 'Home', 13.0, 80.2, 'assets/sounds/classic.mp3', "
                "'Classic', 1764547200)",
              );
              rawDb.execute('INSERT INTO settings_table (id) VALUES (0)');
              rawDb.execute('PRAGMA user_version = 2');
            },
          ),
        ),
      );
      addTearDown(db.close);

      final DriftAlarmRepository repo = DriftAlarmRepository(db);
      final Alarm old = (await repo.getById('old'))!;
      expect(old.title, 'Office');
      expect(old.ringtonePath, 'assets/sounds/radar.wav');
      expect(old.snoozeFraction, AppConstants.defaultSnoozeFraction);
      expect(old.snoozeTargetMetres, isNull);
      expect(old.ringInEarphones, isFalse); // v5 column, default off
      expect(
        (await repo.getById('classic'))!.ringtonePath,
        'assets/sounds/classic.mp3',
      );

      final AppSettings settings = await DriftSettingsRepository(db).load();
      expect(settings.ringLimitMinutes, AppConstants.defaultRingLimitMinutes);
      expect(settings.locationDisclosureAccepted, isFalse);

      // And the new fields round-trip.
      await repo.save(
        old.copyWith(
          snoozeTargetMetres: 250,
          snoozeFraction: 0.25,
          ringInEarphones: true,
        ),
      );
      final Alarm back = (await repo.getById('old'))!;
      expect(back.snoozeTargetMetres, 250);
      expect(back.snoozeFraction, 0.25);
      expect(back.ringInEarphones, isTrue);
    });
  });

  group('Search suggestions', () {
    test('autocomplete request carries the session token and bias', () {
      final Map<String, Object> body = PlaceSearchService.buildAutocompleteBody(
        'central st',
        'tok-1',
      );
      expect(body['input'], 'central st');
      expect(body['sessionToken'], 'tok-1');
      expect(body.containsKey('locationBias'), isFalse);
    });

    test('parses place predictions and skips query predictions', () {
      const String json = '''
{"suggestions":[
 {"placePrediction":{"placeId":"P1","text":{"text":"Chennai Central, Chennai"},
   "structuredFormat":{"mainText":{"text":"Chennai Central"},
   "secondaryText":{"text":"Periyamet, Chennai"}}}},
 {"queryPrediction":{"text":{"text":"central station near me"}}},
 {"placePrediction":{"placeId":"P2","text":{"text":"Central Park"}}}
]}''';
      final List<PlaceSuggestion> s =
          PlaceSearchService.parseAutocomplete(json);
      expect(s.map((PlaceSuggestion p) => p.placeId), <String>['P1', 'P2']);
      expect(s.first.primary, 'Chennai Central');
      expect(s.first.secondary, 'Periyamet, Chennai');
      expect(s.last.primary, 'Central Park');
    });

    test('details give coordinates and a readable label', () {
      const PlaceSuggestion pick =
          PlaceSuggestion(placeId: 'P1', primary: 'Chennai Central');
      final point = PlaceSearchService.parseDetails(
        '{"location":{"latitude":13.0827,"longitude":80.2757},'
        '"formattedAddress":"Kannappar Thidal, Periyamet, Chennai"}',
        pick,
      )!;
      expect(point.latitude, 13.0827);
      expect(
        point.address,
        'Chennai Central, Kannappar Thidal, Periyamet, Chennai',
      );
      expect(PlaceSearchService.parseDetails('{}', pick), isNull);
    });

    test('details call hits /v1/places/<id> with the session token', () async {
      expect(AppConstants.placeDetailsPath('ChIJabc'), '/v1/places/ChIJabc');
      late http.Request sent;
      final PlaceSearchService service = PlaceSearchService(
        identity: () async => const AppIdentity(
          packageName: 'com.geoalarm.app',
          sha1: 'AB',
          mapsApiKey: 'k',
        ),
        client: MockClient((http.Request request) async {
          sent = request;
          return http.Response(
            '{"location":{"latitude":13.08,"longitude":80.27},'
            '"formattedAddress":"Periamet, Chennai"}',
            200,
          );
        }),
      );
      final result = await service.details(
        const PlaceSuggestion(placeId: 'ChIJabc', primary: 'Chennai Central'),
        sessionToken: 'tok',
      );
      expect(sent.method, 'GET');
      expect(sent.url.path, '/v1/places/ChIJabc');
      expect(sent.url.queryParameters['sessionToken'], 'tok');
      expect(sent.headers['X-Goog-FieldMask'], 'location,formattedAddress');
      expect(sent.headers['X-Android-Package'], 'com.geoalarm.app');
      expect(
        result.fold(onOk: (p) => p.address, onFailure: (f) => f.message),
        'Chennai Central, Periamet, Chennai',
      );
    });

    test('typed coordinates are suggested offline', () async {
      final PlaceSearchService service = PlaceSearchService(enabled: false);
      final List<PlaceSuggestion> s =
          await service.suggest('13.0827, 80.2757', sessionToken: 't');
      expect(s.single.point?.latitude, 13.0827);
      expect(await service.suggest('chennai', sessionToken: 't'), isEmpty);
    });
  });

  group('After Stop, where to', () {
    test('only an app already open before the ring stays open', () {
      final DateTime rang = DateTime(2026, 12, 12, 8);
      AppForeground.instance
          .debugSet(rang.subtract(const Duration(minutes: 3)));
      expect(AppForeground.instance.wasOpenBefore(rang), isTrue);
      AppForeground.instance.debugSet(rang.add(const Duration(seconds: 2)));
      expect(AppForeground.instance.wasOpenBefore(rang), isFalse);
      AppForeground.instance.debugSet(null);
      expect(AppForeground.instance.wasOpenBefore(rang), isFalse);
    });
  });
}

/// Schema of a version-2 install, column for column.
const String _v2Schema = '''
CREATE TABLE alarms (
  id TEXT NOT NULL PRIMARY KEY,
  title TEXT NOT NULL DEFAULT '',
  latitude REAL NOT NULL,
  longitude REAL NOT NULL,
  address TEXT NOT NULL DEFAULT '',
  trigger_distance REAL NOT NULL DEFAULT 500.0,
  is_enabled INTEGER NOT NULL DEFAULT 1,
  ringtone_source INTEGER NOT NULL DEFAULT 1,
  ringtone_path TEXT NULL,
  ringtone_name TEXT NOT NULL DEFAULT 'Classic',
  vibration_preset INTEGER NOT NULL DEFAULT 2,
  snooze_minutes INTEGER NOT NULL DEFAULT 10,
  state INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL,
  last_triggered_at INTEGER NULL,
  snooze_until INTEGER NULL,
  schedule_type INTEGER NOT NULL DEFAULT 0,
  scheduled_date INTEGER NULL,
  repeat_mode INTEGER NOT NULL DEFAULT 1,
  repeat_days TEXT NOT NULL DEFAULT '1,2,3,4,5,6,7',
  has_time_window INTEGER NOT NULL DEFAULT 0,
  start_time_hour INTEGER NULL,
  start_time_minute INTEGER NULL,
  end_time_hour INTEGER NULL,
  end_time_minute INTEGER NULL
);
CREATE TABLE settings_table (
  id INTEGER NOT NULL DEFAULT 0 PRIMARY KEY,
  theme_mode INTEGER NOT NULL DEFAULT 0,
  override_silent_mode INTEGER NOT NULL DEFAULT 1,
  wake_screen_on_alarm INTEGER NOT NULL DEFAULT 1,
  enable_online_search INTEGER NOT NULL DEFAULT 1
);
''';

class _FakeNotifications extends Fake implements NotificationService {
  int shown = 0;
  @override
  Future<void> showAlarm(Alarm alarm, double currentDistanceMetres) async =>
      shown++;
  @override
  Future<void> cancelAlarm() async {}
}

class _FakeAudio extends Fake implements AudioService {
  @override
  Future<void> play(Alarm alarm, {required bool overrideSilentMode}) async {}
  @override
  Future<void> stop() async {}
}

class _FakeVibration extends Fake implements VibrationService {
  @override
  Future<void> start(VibrationPreset preset) async {}
  @override
  Future<void> stop() async {}
}

class _FakeWakeLock extends Fake implements WakeLockService {
  Duration? timeout;
  @override
  Future<void> acquire({bool wakeScreen = true, Duration? timeout}) async =>
      this.timeout = timeout;
  @override
  Future<void> release() async {}
}
