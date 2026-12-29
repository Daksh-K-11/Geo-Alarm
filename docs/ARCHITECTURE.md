# Vigil

A sleep and location alarm clock for Android. No backend, no Firebase, no cloud
database, no account. Alarms live in a local SQLite (Drift) database on the
device. Maps and place search use Google Maps Platform.

Create an alarm on a map, pick a radius, and the phone rings like a real alarm
clock the moment you come within that distance — even if the app is closed,
swiped away from Recents, or the phone has been rebooted.

---

## 1. Getting it running

This is a complete Flutter project (Android only). Toolchain: Flutter 3.50,
Gradle 9.5, AGP 9.3.1, Kotlin 2.4.20, JDK 17 (Android Studio's JBR), minSdk 24,
compile/target SDK 36.

Code generation runs on analyzer 10 (build_runner 2.15, freezed 3, drift_dev
2.31). Older generators could not read the Flutter 3.50 SDK (Dart 3.14
syntax) and failed on every file. Drift stays below 2.32 on purpose: 2.32+
moves to `sqlite3` 3.x with native build hooks, a runtime change to make
deliberately, not as a side effect.

```bash
flutter pub get
# Only after changing freezed / json / Drift models:
dart run build_runner build
flutter run                       # debug
flutter build appbundle --release # Play Store upload
flutter build apk --release       # sideload / testing
```

### 1.1 Google Maps API key (required for the map and place search)

The key is **never committed**. It is read at build time from the git-ignored
`android/local.properties` (or the `MAPS_API_KEY` environment variable on CI)
and injected into the manifest:

```properties
# android/local.properties
MAPS_API_KEY=AIza...
```

Without it the build still succeeds, but the map is blank (the picker shows a
"not configured" notice) and only coordinate search works.

In Google Cloud Console:

1. **Enable APIs:** *Maps SDK for Android* and *Places API (New)*.
2. **Application restriction:** *Android apps*, package `com.vigilalarm.app`,
   with **each** of these SHA-1 fingerprints:
   * upload key: `2E:2E:75:F3:3F:67:70:FB:62:AC:94:39:F8:9D:E1:16:A9:12:23:E0`
   * debug key (this PC): `F2:91:67:67:22:78:7A:22:1F:25:90:77:B3:97:8C:0E:F7:74:08:04`
   * **Play App Signing key**: Play Console → *Test and release → App
     integrity* → *App signing key certificate*. Installs from Play are signed
     with that key, so without it Maps fails for every Play user.
3. **API restriction:** restrict the key to exactly the two APIs above.
4. Set a **quota / budget alert** in the console. Place search is billed per
   request (Text Search with a minimal field mask).

Place search calls the REST endpoint with `X-Android-Package` /
`X-Android-Cert` headers, so the same Android-restricted key works for it. A
key extracted from the APK is useless outside this signed app.

### 1.2 Release signing

Release builds are signed with the upload key in `android/upload-keystore.jks`,
configured by `android/key.properties`. **Both are git-ignored and both are
irreplaceable: back them up (password manager + offline copy).** If they are
missing, the build falls back to the debug key and prints a warning; such
builds cannot be uploaded to Play. Enrol in Play App Signing on first upload.

Notes:

* **Alarm tones are optional.** The "Default" ringtone resolves to the device's
  own alarm tone at playback time. Custom tones picked by the user are copied
  into app storage, so Android clearing the cache cannot silence them.
* **The local plugin** in `packages/geo_alarm_native` is a path dependency;
  `flutter pub get` wires it in.
* **Low-RAM machines.** `android/gradle.properties` caps Gradle at 4 GB and the
  Kotlin daemon at 2 GB. Run `cd android && gradlew --stop` if builds start
  failing with out-of-memory crashes or "Could not close incremental caches".
* **Release lint** is disabled (`lint.checkReleaseBuilds = false`) because AGP
  9.3.1's lint crashes on a Java file inside `google_maps_flutter_android`.
  Re-enable it after an AGP update.

---

## 2. Architecture

Feature-first, with a strict dependency direction:
**presentation → application → domain ← data**.

```
lib/
  core/            constants, theme, router, logging, Result, Haversine
  database/        Drift (SQLite) schema + connection (never imported by the UI)
  features/
    alarms/
      domain/      Alarm (freezed), enums, AlarmRepository (interface)
      data/        DriftAlarmRepository
      application/ AlarmController, alarm providers, ringing provider
      presentation/HomeScreen, AlarmEditorScreen, AlarmRingScreen, widgets
    location/      GeoPoint, PlaceSearchService, MapPickerScreen
    settings/      AppSettings, SettingsRepository, SettingsScreen
  services/        LocationService, AlarmService, BackgroundLocationService,
                   NotificationService, AudioService, VibrationService,
                   PermissionService, WakeLockService
  providers/       Riverpod DI root for the UI isolate
```

* **State management is Riverpod only.** No Bloc anywhere.
* **The UI never touches the database.** It depends on `AlarmRepository` /
  `SettingsRepository` interfaces, so screens are testable against an in-memory
  fake and the storage engine can be swapped without touching a single widget —
  which is exactly what the Isar-to-Drift migration proved.
* **Every write goes through `AlarmController`.** That is what makes the service
  lifecycle rule impossible to bypass (see below).

### The two isolates

This is the single most important thing to understand about the codebase.

| | UI isolate | Background isolate |
|---|---|---|
| Built by | `ProviderScope` in `main.dart` | `onServiceStart` in `background_location_service.dart` |
| Owns | screens, navigation, editing | GPS polling, geofence evaluation, **ringing** |
| Talks via | `FlutterBackgroundService().invoke(...)` | `service.invoke(...)` events |

**The background isolate always owns the ringing alarm** — the audio, the
vibration, the wake lock and the notification — even when the app is in the
foreground. `AlarmRingScreen` plays nothing; it just renders the alarm and sends
`dismiss` / `snooze` commands back. That guarantees exactly one sound source and
one wake lock no matter how the alarm surfaced (full-screen intent from the lock
screen, heads-up notification, or the app already being open).

---

## 3. How the requirements are met

### Service lifecycle (runs only when needed)

One predicate decides everything: `Alarm.needsMonitoring` (enabled and not
completed). `AlarmController._syncServiceLifecycle()` runs after *every*
mutation (create, edit, enable, disable, delete, duplicate) and at app start:

* some alarm needs monitoring → start the foreground service (only if location
  permission is granted; Android 14+ crashes a location service started
  without it) or tell the running one to re-read the alarms; re-verify 3 s
  later in case it raced a shutdown.
* none → stop the service, which cancels the persistent notification and all
  location requests.

The background isolate enforces the same rule from its side: its housekeeping
tick re-checks the database and calls `stopSelf()` when nothing needs
monitoring, so dismissing the last one-time alarm shuts the service down even
when the UI is not running.

### Location updates and adaptive interval (battery)

The monitor subscribes to the Fused Location Provider stream. Location
deliveries wake the process even when the CPU is suspended; a Dart `Timer`
does not, which is why the previous timer-driven polling could miss alarms with
the screen off.

`TrackingPlanner` (pure Dart, unit-tested in `test/tracking_planner_test.dart`)
re-plans the stream's **interval and power** on every fix from a safety budget:

* `gap` = distance to the nearest fence **edge** that can still ring
  (min over alarms of `distance - radius`, so a 5 km fence 6 km away beats a
  50 m fence 2 km away), minus the fix's accuracy;
* `v` = the highest speed plausible before the next fix: current speed × 1.3
  (+2 m/s) when moving; when still, the recent peak (a train at a platform
  will be doing 25 m/s again in a minute) or a floor that relaxes the longer
  the phone has been still (4 → 3 → 2 m/s); 8 m/s before anything is known;
* interval = `gap / v / 2`, rounded down: at least two fixes before any fence
  can be reached. 5 s minimum (2 s for a fast approach to a small fence),
  10 min maximum;
* power: **GPS** within 2.5 km of a fence edge (400 m once still for 10 min)
  or when Wi-Fi/cell accuracy here is too coarse for the distance; otherwise
  **Wi-Fi/cell** (`PRIORITY_BALANCED_POWER_ACCURACY`), a fraction of the cost.

| Situation | Typical plan |
|---|---|
| 300 km away on a highway | 10 min, Wi-Fi/cell |
| 20 km away at 30 m/s | ~4 min, Wi-Fi/cell |
| 1.5 km away at 30 m/s | ~19 s, GPS |
| walking, 60 m from a 50 m fence | ~7 s, GPS |
| at a desk 900 m from a fence for an hour | minutes, Wi-Fi/cell |
| inside a fence that already rang, still | 5 min, Wi-Fi/cell (watching for you to leave) |

Speed comes from the fix's Doppler speed (precise fixes only) or displacement
between fixes **minus their uncertainty**, so Wi-Fi jitter at a desk does not
read as walking. The stream is re-subscribed at once when the plan tightens
(< 0.75×) or changes power, lazily when it relaxes (> 1.5×), and stopped while
no alarm is armed or location is off. While an alarm rings, no GPS is used.

Besides the stream, the monitor takes a **one-shot fix** when the alarm set
changes (so enabling an alarm where you stand rings within seconds, re-using a
fix < 60 s old instantly), right after a dismiss (a second fence you are also
inside rings next), to confirm an inside reading from a coarse fix, and when
the stream has been quiet for 1.5× its interval + 30 s.

### Geofence semantics

`GeofenceEvaluator` (pure Dart, unit-tested) decides what rings:

* A never-triggered alarm, or one with a time window, rings while you are
  inside its radius.
* A repeating alarm that has already rung needs a real **arrival**: you must be
  seen outside the radius (by more than the GPS accuracy) before entering
  again. This stops a daily "home" alarm from re-ringing at midnight while you
  are asleep at home. Its card says **"Leave to re-arm"** while you are inside.
* An inside reading from a fix less precise than `max(radius, 100 m)` waits up
  to 45 s for a precise fix (requested at once), then rings anyway: missing a
  stop is worse than an early alarm.
* A small fence **crossed between two fixes** (fast approach) still rings: the
  straight path between consecutive precise fixes (≤ 180 s apart, ≤ 4× the
  radius long) is checked against each fence.

### App icon

All icon assets are generated from `tool/app_icon/icon_geometry.dart` (contour
lines closing in on a summit, in the app's vermilion / cream / ink):

```bash
flutter test tool/app_icon/generate_icon_test.dart   # from the app root
```

This writes the adaptive icon (vector foreground, Android 13 themed-icon
monochrome layer, background colour), the white status-bar icon used by every
notification (`ic_stat_geoalarm`, also overriding the background-service
plugin's stock icon via `drawable-anydpi/ic_bg_service_small`), PNG launcher
icons for Android 7.x and `store/play_icon_512.png` for the Play Console.

### Alarm behaviour

* Ringtone and vibration repeat until the alarm is answered, for at most the
  **ring limit** (Settings > Ring for: 1, 5, **10** (default), 20 or 30 min).
  Unanswered, it stops like Stop would, posts a "Missed" notification, and the
  next due alarm can ring. Without a limit a forgotten phone would ring until
  its battery died, and while one alarm rings no other can (see below). The
  wake lock is taken for the ring limit + 1 minute, so it never cuts a ring
  short.
* **Kinds.** `WakeAlarm.kind` is `wake`, `alarm` or `reminder`; one engine
  rings them all. Only `wake` ends tracking, moves bedtime and may ring early.
  Two due together queue in `WakeController`; an alarm goes before a reminder.
* **Output.** `speaker`, `earphones` (speaker as fallback) or `earphonesOnly`
  (vibration as fallback). `WakeRingService` re-routes when a headset appears or
  goes. Android cannot tell a Bluetooth headset from a speaker or a car.
* Tones: Classic, Radar, Siren and Chime, synthesised from code by
  `tool/sounds/generate_tones.dart` (no samples, no licences), each one
  seamless loop. Saved alarms with the old `.mp3` paths are migrated (DB v3)
  and bundled tones also resolve by name.
* Audio is routed through `audio_session` with `usage: alarm` +
  `audibilityEnforced`, and `MainActivity` raises `STREAM_ALARM` to maximum,
  restoring the previous volume on dismiss. **This is how Android "permits"
  ignoring silent mode:** the alarm stream is not muted by the ringer's
  silent/vibrate switch. Do Not Disturb can still suppress it unless the user
  allows alarms in DND — no app can override that.
* The native plugin holds a process-wide wake lock (`FULL_WAKE_LOCK |
  ACQUIRE_CAUSES_WAKEUP`, held for the ring limit + 1 minute) while ringing.
* **Lock screen:** the app is shown over the keyguard (`setShowWhenLocked` /
  `setTurnScreenOn` / keep-screen-on) **only while the ringing screen is
  visible or the activity was launched by the alarm notification**. It never
  calls `requestDismissKeyguard`, and the rest of the app is not reachable on a
  locked phone.
* The alarm notification uses a max-importance channel with
  `fullScreenIntent: true`: **locked or screen off → full-screen ringing
  screen; in use → heads-up notification** with **Snooze** and **Stop**
  buttons. Both act from the notification without opening the app
  (`showsUserInterface: false`, handled by the background handler, a marker
  file and the DB, whichever the service sees first). Tapping the body opens
  the ringing screen.
* **After Stop / Snooze you are put back where you were.** If the app was
  already open before the alarm rang, you stay in it; if the alarm brought it
  up (lock screen, screen off, another app, the notification), the app moves
  itself to the back (`moveTaskToBack`). `AppForeground` tracks this.
* Stop is press-and-hold, Snooze one tap; `PopScope(canPop: false)` blocks
  the back button.
* **Two or more alarms due at once:** one rings at a time. The others are held
  and the next rings as soon as the current one is stopped, snoozed or times
  out (the monitor re-evaluates immediately; the planner keeps GPS tight while
  one is pending). They never ring on top of each other.

### Dismiss / recurrence

`Alarm.afterDismiss()` is the single rule, used by the ringing screen, the
notification action (even when the app is not running) and the service:

* **Repeating** alarm → back to `monitoring`, `lastTriggeredAt = now`: it will
  not ring again today, and next time only on a real arrival (see above).
* **One-time** alarm → `completed` + `isEnabled = false`.
* **Snooze for today** (repeating alarms only) keeps it quiet until tomorrow.

### Distance snooze

Snooze does not wait for minutes, it waits for **distance**: the alarm goes
quiet and rings again when you get closer, at the alarm's snooze distance
(editor > Radius: Off, or 25 / 50 / 75 % of the radius, shown in metres,
default 50 %), always inside the radius. Rules (`Alarm` + `GeofenceEvaluator`,
unit tested):

* Only when Snooze is pressed; one snooze per arrival (the re-ring offers
  Stop only).
* The snooze ring is always clearly ahead of you: if you were already within
  it (alarm switched on near the waypoint, or you kept moving while it rang)
  it moves in to half the remaining distance; closer than 30 m it stops
  instead.
* While snoozed the alarm is armed regardless of its schedule window, needs no
  exit-and-return, and the planner tracks the inner ring.
* Going well back out of the radius (>1.2x, precise fix) ends the snooze as a
  Stop; so does 6 h without reaching the inner ring.

### Reboot

`BootReceiver` (BOOT_COMPLETED / QUICKBOOT / MY_PACKAGE_REPLACED, not
exported) starts the foreground service only if location permission (including
background location on Android 10+) is granted; otherwise Android 14 would
crash the start. The service's Dart entry point opens the database and stops
itself immediately if no alarm needs monitoring. The user never has to reopen
the app.

`main()` also calls `AlarmController.restoreMonitoring()` on every cold start,
which covers the case where the receiver was blocked by the OEM.

### Removed from Recents

The service is declared with `android:stopWithTask="false"` (via
`tools:replace`, since the plugin's own manifest entry has to be overridden), so
swiping the app away from Recents does not kill it;
`flutter_background_service` re-issues a start intent in `onTaskRemoved()`.

---

## 4. OEM limitations (read this before filing a bug)

Stock Android honours a foreground service. Several manufacturers do not, and
**no amount of app-side code can fully work around this** — the OS kills the
process. The app exposes a one-tap shortcut to each vendor's autostart screen in
**Settings → Keep alarms reliable**.

| Vendor | What breaks | What the user must do |
|---|---|---|
| **Xiaomi / Redmi / POCO (MIUI, HyperOS)** | Foreground services are killed on Recents-swipe unless the app is locked; autostart is off by default | Security → Permissions → **Autostart** on; Battery saver → **No restrictions**; lock the app in Recents (pull down on the card) |
| **Oppo / Realme (ColorOS)** | Aggressive Doze; background location revoked silently | Settings → Battery → **Allow background activity** + **Startup manager** on |
| **Vivo / iQOO (Funtouch/OriginOS)** | Background high-power consumption killer | Battery → **High background power consumption** allow-list; Autostart on |
| **Huawei / Honor (EMUI)** | "Protected apps" required | Battery → App launch → set Vigil to **Manage manually** (all three toggles on) |
| **Samsung (One UI)** | "Put unused apps to sleep" | Battery → Background usage limits → add to **Never sleeping apps** |
| **OnePlus (OxygenOS)** | Advanced optimisation | Battery → **Don't optimise** for Vigil |

Also universal: if the user denies **"Allow all the time"** location, Android
gives the service only coarse, throttled updates while backgrounded, and alarms
will fire late or not at all. The home screen banner nags until this is granted.

---

## 5. Privacy

* Alarms, positions, sleep recordings, sound clips and settings stay on the
  device. There is no backend and
  no analytics. **Backups are disabled** (`allowBackup="false"` plus
  `dataExtractionRules`), so location history is not copied to the cloud or to
  a new phone.
* Network use is limited to Google Maps (map tiles, via the Maps SDK) and,
  when you search, Google Places: Autocomplete as you type (after a 400 ms
  pause and 3 characters, with a session token, so a search that ends in a
  pick is billed as one Place Details request rather than per keystroke) and
  Text Search on Enter. Sent: the typed text and, at city zoom or closer, the
  map centre as a location bias. **Online search can be turned
  off in Settings**; coordinates like `12.9716, 77.5946` are always parsed
  locally, and tapping the map works without search.
* The Play Store **Data safety** form must declare: approximate and precise
  location collected for app functionality (processed on device, not shared),
  and search queries sent to Google. Link a privacy policy that says the same.
* All components except the launcher activity are non-exported, including the
  third-party plugin receivers (overridden in the manifest).
* **Prominent disclosure** (Play policy for background location): shown once,
  in-app, before the first location permission prompt
  (`location_disclosure.dart`); declining is respected.
* **App alarms** (`NotifyListener.kt`, a `NotificationListenerService`): off
  until the user agrees in `app_access_screen.dart` and switches on Android's
  notification access. Notifications of apps nobody picked are dropped after a
  look at the package name; the rest is compared in memory (`NotifyRule.kt`, `NotifyWords.kt`)
  and never stored, logged or passed to Dart. The listener unbinds itself while
  no app alarm is on. The consent is not in backups, and imported app alarms
  come back switched off. The app list comes from a launcher `<queries>` entry,
  not `QUERY_ALL_PACKAGES`.
* **In-app legal:** Settings > Privacy & data (privacy policy, Erase all data)
  and About (terms of use, licences). Texts live in
  `lib/features/about/legal.dart`; `flutter test tool/legal/export_legal_test.dart`
  writes `docs/privacy-policy.md` / `docs/terms-of-use.md` (served by GitHub
  Pages, see docs/PLAY_STORE.md). Put the
  hosted URL in the Play Console. Optional: set `LegalInfo.publisher` /
  `contactEmail`; otherwise the texts point to the Play listing contact.
* **Location off:** "Fix" uses Google Play services' in-app "turn on location"
  dialog (`SettingsClient`), like Maps; the Settings screen only if that
  dialog cannot be shown. A "No thanks" is respected.
* **Play Console declarations** this app needs: background location (with the
  in-app disclosure and a short video), foreground service types *location*, *health*,
  *microphone*, *media playback* and *system exempted*, `USE_EXACT_ALARM` and
  `USE_FULL_SCREEN_INTENT` (alarm app), the Health apps form, and the Data safety form above.


---

## 5b. Sleep

* **Wake alarms are entirely native** (`packages/geo_alarm_native/.../sleep/`):
  `AlarmManager.setAlarmClock` → `WakeReceiver` → `WakeRingService`. Neither
  the Flutter engine nor SQLite is involved in ringing. Alarms and sleep
  settings live in device-protected storage, so they ring after a reboot
  *before* the first unlock. That store is the only source of truth: Dart reads
  JSON snapshots (`SleepSnapshot`) and sends commands (`SleepEngine`).
* **Tracking** (`SleepTrackService`) appends one line per 30 s to
  `files/sleep/<id>/epochs.csv` and sounds to `events.csv`. If Android kills it,
  it restarts, replays the file and goes on with the same night. A finished
  recording is deleted only after `SleepController.collectNights` has stored it.
* **Smart wake** runs in the tracker: within the alarm's window, at least 90
  minutes after the start, it rings when the sleeper stirs. The exact alarm
  stays armed as the backstop.
* **Analysis** is pure Dart (`SleepAnalyzer`, `SleepStats`): awake / light /
  deep from movement on the night's own scale. No REM is claimed. A night
  without movement keeps its times only (`NightQuality.noMovement`).
* **Only in light sleep** (`smartOnly`): the tracker counts the window's epochs it
  watched without light sleep. `SmartWake.staysSilent` keeps the alarm silent only
  if that covers 80 % of the window and the phone felt movement that night; in any
  doubt it rings. Staying silent always leaves a notification.
* **Sounds**: `SoundClassifier` labels snore / talk / noise by rhythm and
  spectrum (a heuristic, not a trained model); clips are deleted after
  `clipDays`. `Soundscape` synthesises everything, so there are no audio assets.
* **Storage**: table `sleep_nights` (schema v6), a small `summary` for lists and
  a large `detail` loaded for one night at a time.

---

## 5c. App alarms

A matching notification calls `WakeController.fireForApp`, which rings through
the same `WakeRingService` as every other alarm. Android may refuse a
foreground service started from a listener in the background. Then the
full-screen notification is shown at once and `WakeScheduler.resumeSoon` starts
the sound from an exact alarm, which is allowed to.

`NotifyReader` collects what a notification says from every field apps use
(messages, big text, inbox lines, watch pages, ticker). `SeenParts` keeps hashes,
in memory, so that only what is new in an updated notification is compared.
Several words match in any order when they stand close together, words in quotes
only exactly. A mail app hands over about 1,000 characters of a mail at most.

Not counted: summaries of a group whose messages come on their own, reposts,
other profiles, and ongoing, progress and media notifications (unless words were
asked for). An alarm that is ringing,
snoozed or in its quiet time ignores further matches.

---

## 6. Persistence: Drift (SQLite)

The app previously used Isar. It now uses **Drift over SQLite**, because Isar 3
is effectively unmaintained: its prebuilt `libisar.so` is not 16 KB-page aligned
(see the warning in section 7), and there is no upstream fix coming.

* `lib/database/app_database.dart` holds the schema: `Alarms` (keyed by the
  domain UUID, so every write is a true upsert) and a single-row `SettingsTable`.
* Custom weekdays are stored as `"1,3,5"` through a `TypeConverter`. A join
  table for at most seven small ints would be over-engineering.
* Enums are stored with `intEnum<T>()`, so **never reorder the enum values** in
  `alarm_enums.dart` — append new ones at the end.

### The one behavioural difference that matters

**Isar's `watch()` fires across isolates. Drift's does not.**

Drift stream queries only notify for writes made through the *same* database
instance. The UI isolate and the foreground service each open their own
connection to the same file (safe: the database runs in **WAL mode** with a
`busy_timeout`, so one writer and many readers can coexist). But when the
monitor marks an alarm as ringing, snoozed or dismissed, the UI's stream will
not see it on its own.

`alarmListProvider` closes that gap: it re-reads whenever the service emits
`alarm_triggered` / `alarm_stopped`, which it was already broadcasting.
`alarmByIdProvider` is derived from it, so the ringing screen inherits the same
guarantee. This is arguably the safer design — the cross-isolate dependency is
now explicit in the code instead of being an invisible property of the database
engine.

### Migrating an existing install

There is no data migration path from the old Isar file; the schema is created
fresh on first launch (`schemaVersion = 1`). During development, uninstall the
app once. For a shipped app you would add a one-off importer, but this has not
shipped.

Because the schema is plain SQL, the repository is now testable against a real
in-memory database with no mocks and no platform channels — see
`test/drift_alarm_repository_test.dart`.

---

## 7. Troubleshooting: "the alarm didn't ring"

Work down this list in order. The first two were genuine bugs, fixed in the
current code; the rest are device configuration.

### 1. Silent because the default tone pointed at a missing asset (fixed)

`RingtoneSource.deviceDefault` used to resolve to `assets/sounds/classic.mp3`.
In a project without those mp3 files, every audio source failed, the error was
caught, and the alarm "rang" silently. It now resolves to the **system default
alarm tone** through `GeoAlarmNative.defaultAlarmUri()`, so no bundled audio is
needed at all.

### 2. Wake lock and volume boost never ran (fixed)

`WakeLockService` and the alarm-volume call used a `MethodChannel` whose handler
was installed in `MainActivity.configureFlutterEngine`. **The foreground service
runs in a different `FlutterEngine`**, where that handler does not exist, so
every call from the monitor threw `MissingPluginException` into a catch block:
no CPU lock, no screen wake, no volume.

The native code is now a real plugin (`packages/geo_alarm_native`), so
`GeneratedPluginRegistrant` registers it in **both** engines. This is the general
rule: *anything the background isolate calls must be a plugin, never
Activity-scoped channel code.*

### 3. Verify the audio path on its own

**Settings → Test → Test alarm sound** plays the default tone for 10 seconds on
the alarm stream. If you hear nothing there, the problem is audio routing or Do
Not Disturb — not the geofence. (No app can override DND unless the user allows
alarms in DND.)

### 4. Verify the monitor is actually running

The home banner now reports the **service's own heartbeat**, not a guess:

> Nearest alarm 240 m away - checking every 60s

Previously it said "Monitoring your location in the background" purely because an
enabled alarm existed, even if the foreground service had never started. If the
banner is red ("Monitoring is not running"), tap it to restart, then check the
OEM settings in section 4.

### 5. Full-screen intent on Android 14+

Android 14 restricts `USE_FULL_SCREEN_INTENT` to calling/alarm apps. Without the
grant, a locked-screen alarm degrades to a heads-up notification instead of
launching the alarm UI. **Settings → Permissions → Full screen alarms** requests
it.

### 6. Background location

If "Allow all the time" is not granted, Android throttles location for a
backgrounded app and the alarm fires late or never. The home banner nags until
this is granted.

---

## 8. The 16 KB page size warning

The dialog on newer devices — *"This app isn't 16 KB-compatible. ELF alignment
check failed"* — is **a warning, not the cause of any alarm failure**. It appears
only for debuggable builds and reports native libraries whose ELF LOAD segments
are aligned to 4 KB instead of 16 KB. The app runs fine today; it will fail to
load on devices that ship with a 16 KB kernel page size.

Each library in that list has a different fix:

| Library | Cause | Fix |
|---|---|---|
| `libVkLayer_khronos_validation.so` | Debug-only Vulkan validation layer | Nothing to do — it is not in release builds |
| `libflutter.so`, `libdartjni.so` | The Flutter engine itself | Upgrade to **Flutter 3.29+**, which ships 16 KB-aligned engine binaries |
| `libisar.so` (`LOAD segment not aligned`) | Isar 3.1.0+1 shipped a prebuilt binary predating the requirement, and the package is unmaintained | **Already fixed:** Isar is gone. Drift's `sqlite3_flutter_libs` builds `libsqlite3.so` from source with the current NDK, so it is 16 KB-aligned |

Make sure the app itself packages uncompressed, aligned libs (AGP 8.5.1+
and NDK r28 or later):

```kotlin
android {
    packaging {
        jniLibs {
            useLegacyPackaging = false
        }
    }
}
```

### Earphones-only ringing

Per alarm (`Alarm.ringInEarphones`, DB v5). Android plays `USAGE_ALARM` audio
through the loudspeaker even with earphones connected, so `AudioService`
picks a route at ring time (`AudioService.routeFor`):

* earphones only + a personal output connected (wired, Bluetooth A2DP/SCO,
  USB headset, BLE headset, hearing aid) → `USAGE_MEDIA`, which Android routes
  to the earphones alone; media volume lifted to at least 40 % if lower
  (restored after), and a ~6 s fade-in;
* otherwise → the loud alarm stream, as before.

The player never pauses itself (`handleInterruptions: false`): earphones
pulled out mid-ring ("becoming noisy") restarts the ring on the loud route.
Bluetooth outputs cannot be told apart from car stereos / speakers without
the `BLUETOOTH_CONNECT` permission; those are loud anyway.
