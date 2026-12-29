/// Global, compile-time constants.
///
/// Keeping every magic string/number here means the background isolate and the
/// UI isolate always agree on channel names, notification ids and DB names.
library;

/// Notification channels.
class NotificationChannels {
  const NotificationChannels._();

  /// Low importance channel used by the persistent foreground-service card.
  static const String monitoring = 'geo_alarm_monitoring';
  static const String monitoringName = 'Watching';
  static const String monitoringDescription = 'Shown while an alarm is on.';

  /// Max importance channel: ringing alarm (heads-up + full screen intent).
  static const String alarm = 'geo_alarm_alarm';
  static const String alarmName = 'Alarms';
  static const String alarmDescription = 'Rings when you arrive.';
}

/// Stable notification ids.
class NotificationIds {
  const NotificationIds._();

  static const int monitoring = 1001;
  static const int alarm = 2001;
  static const int locationWarning = 4001;
  static const int missedAlarm = 5001;
}

/// Events exchanged between the UI isolate and the background isolate through
/// `flutter_background_service`.
class ServiceEvents {
  const ServiceEvents._();

  // Background -> UI
  static const String alarmTriggered = 'alarm_triggered';
  static const String alarmStopped = 'alarm_stopped';
  static const String heartbeat = 'heartbeat';

  // UI -> Background
  static const String dismiss = 'cmd_dismiss';
  static const String snooze = 'cmd_snooze';
  static const String refreshAlarms = 'cmd_refresh';

  /// Asks the monitor to re-send its latest status (UI just opened).
  static const String requestStatus = 'cmd_status';
  static const String stopService = 'stopService';
}

/// Bundled alarm tones. Files must exist under `assets/sounds/`.
class BundledTones {
  const BundledTones._();

  static const Map<String, String> all = <String, String>{
    'Classic': 'assets/sounds/classic.wav',
    'Radar': 'assets/sounds/radar.wav',
    'Siren': 'assets/sounds/siren.wav',
    'Chime': 'assets/sounds/chime.wav',
    'Marimba': 'assets/sounds/marimba.wav',
    'Daybreak': 'assets/sounds/daybreak.wav',
  };

  /// What each one sounds like, to choose without playing them all.
  static const Map<String, String> about = <String, String>{
    'Classic': 'Four quick beeps',
    'Radar': 'Clear pings with an echo',
    'Siren': 'A loud wail, the hardest to miss',
    'Chime': 'Bells, going up',
    'Marimba': 'A light tune on wooden bars',
    'Daybreak': 'Soft notes, the gentlest',
  };

  /// Asset path for a bundled tone, by name. Alarms saved before the tones
  /// were re-recorded still store the old '.mp3' paths, so playback resolves
  /// bundled tones by name first.
  static String? pathFor(String name) => all[name];
}

/// Monitor timing that is not location-driven (see TrackingPlanner for the
/// adaptive location rate). Values are seconds.
class PollingIntervals {
  const PollingIntervals._();

  /// Period of the monitor's no-GPS housekeeping timer (markers, schedule
  /// windows, stream watchdog). Location itself is driven by the stream.
  static const int housekeeping = 30;
}

class AppConstants {
  const AppConstants._();

  /// The one place the name lives in Dart. To rename the app, change this and
  /// `app_name` in android/app/src/main/res/values/strings.xml; see
  /// "Name" in docs/PLAY_STORE.md.
  static const String appName = 'Vigil';

  /// SQLite file name (without extension).
  static const String databaseName = 'geo_alarm';

  /// Distance selector bounds, metres.
  static const double minTriggerDistance = 50;
  static const double maxTriggerDistance = 20000;
  static const double defaultTriggerDistance = 500;

  /// Distance snooze: a snoozed alarm rings again this fraction of the way
  /// in (0.5 = at half the radius). 0 turns snooze off for that alarm.
  static const double defaultSnoozeFraction = 0.5;
  static const List<double> snoozeFractions = <double>[0.25, 0.5, 0.75];

  /// Below this a snooze ring is closer than GPS can reliably tell apart.
  static const double minSnoozeMetres = 30;

  /// A distance snooze that never re-rang (the trip was abandoned) is
  /// dropped after this long.
  static const Duration snoozeLifetime = Duration(hours: 6);

  /// How long an unanswered alarm rings, in minutes.
  static const int defaultRingLimitMinutes = 10;
  static const List<int> ringLimitOptions = <int>[1, 5, 10, 20, 30];

  /// Search-as-you-type: wait this long after the last keystroke, and only
  /// once this many characters are typed.
  static const Duration suggestDebounce = Duration(milliseconds: 400);
  static const int suggestMinChars = 3;

  /// Google Places API (New) Text Search. Optional: the app is fully usable
  /// by tapping the map or typing coordinates.
  static const String placesHost = 'places.googleapis.com';
  static const String placesTextSearchPath = '/v1/places:searchText';
  static const String placesAutocompletePath = '/v1/places:autocomplete';

  /// Place Details (New): '/v1/places/{id}'.
  static String placeDetailsPath(String placeId) => '/v1/places/$placeId';
}
