<p align="center">
  <img src="store/feature_graphic.png" alt="Vigil: Right Time, Right Place" width="100%">
</p>

<h1 align="center">Vigil: Right Time, Right Place</h1>

<p align="center">
  <b>Rings at the right time, and at the right place.</b><br>
  Alarms, reminders, sleep tracking and alarms for places, in one private app.
</p>

<p align="center">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-3.14-0175C2?logo=dart&logoColor=white">
  <img alt="Android" src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white">
  <img alt="Tests" src="https://img.shields.io/badge/tests-442%20passing-4C7A24">
  <img alt="Privacy" src="https://img.shields.io/badge/your%20nights-never%20leave%20the%20phone-E0451A">
</p>

<p align="center">
  <img src="store/screenshots/1_onboarding.png" width="19%" alt="Introduction">
  <img src="store/screenshots/2_alarms.png" width="19%" alt="Alarms and reminders">
  <img src="store/screenshots/3_reminder.png" width="19%" alt="A reminder ringing">
  <img src="store/screenshots/4_tonight_night.png" width="19%" alt="Tonight, night theme">
  <img src="store/screenshots/6_places.png" width="19%" alt="Alarms for places">
</p>

---

## Why it's different

<table>
<tr>
<td width="33%" valign="top">

### 🔒 Private by design
Your sleep, sounds and location are worked out **on the phone** and never
leave it. No account, no ads, no analytics, no cloud backup.

</td>
<td width="33%" valign="top">

### 📡 Works offline
Alarms run on GPS: **no internet needed to ring**. Only searching for a place
goes online, and you can switch that off.

</td>
<td width="33%" valign="top">

### 🔋 Smart on battery
Adaptive tracking checks rarely when you're far away and **tightens to GPS
every few seconds** as you close in.

</td>
</tr>
</table>

## Features

### Alarms and reminders

- **Any time of day:** once, on a date, or on weekdays. They never touch sleep
  tracking or the bedtime reminder.
- **Reminders** ring for a minute with your words on the screen, then stay as a
  notification, or keep coming back until you press Done.
- **Heard where you want:** out loud, in earphones (falling back to the
  speaker), or in earphones only. Pulling them out mid-ring is handled.
- **App alarms** (optional) ring when an app you pick shows a notification: any,
  from a person, or with certain words; with days, hours and a quiet time.
- **Two at once take turns**, and one missed while the phone was off is rung or
  reported afterwards.

### Night

- **Smart wake.** On nights you track, the alarm rings up to 45 minutes early,
  at a moment of light sleep; never later than you set.
- **Alarms that ring whatever happens:** exact, native Kotlin, independent of
  the Flutter engine; they survive a killed app and a reboot, and ring before
  the phone is unlocked. Own volume, gentle rise, sunrise screen.
- **Harder to cheat:** sums, memory, sheep counting, typing or shaking to stop;
  limited snoozes; a "Still up?" check that rings again without an answer.
- **Sleep tracking** by movement, with a night chart, score you can look into,
  sleep debt, rhythm, trends, and what your tags do to your sleep.
- **Snoring and talk detection** (optional), with clips to replay, and a buzz
  that nudges you to turn over.
- **Soundscapes:** rain, ocean, wind, fan, coloured noise and binaural hum,
  generated live, mixable, with a timer or a fade-out once you are asleep.
- **A journal you can correct:** edit times, add or delete nights (one or many,
  with undo), rename tags, delete single sounds.
- **Naps, bedtime reminder, skip next, home-screen widget, red night clock.**
- **Your data is yours:** one backup file with alarms, reminders, places and
  nights; CSV export; import of CSV exports from other sleep trackers.

Honest limits: stages are estimated from movement (awake / light / deep, no
REM claim), a phone that felt no movement shows times only, and none of this
is a medical device.

### Places

- **Arrival alarms** with a tactile rotary radius dial (50 m to 20 km, log
  scale, haptic detents, scroll-safe).
- **Distance snooze.** Tap Snooze and it goes quiet, then rings again *closer
  in* (25 / 50 / 75 % of the radius), never past you.
- **Rings for real.** Full-screen over the lock screen, through silent mode,
  press-and-hold to stop, Stop / Snooze straight from the notification. When
  you're done it steps aside: you're back where you were, not dumped into the
  app.
- **Schedules:** once, on a date, or chosen days, with optional time windows.
  "Not today" for repeating alarms.
- **Search as you type** (Google Places, debounced, one billed session per
  search), paste coordinates offline, or just tap the map.
- **Original sounds**: Classic, Radar, Siren, Chime, Marimba and Daybreak are synthesised from code
  (seamless loops, no licences), plus your own file, or vibration only.
- **Earphones only** (per alarm): with earphones or a headset connected the
  alarm plays only in them, fading in at a safe volume; unplug them mid-ring
  and it switches to the loud alarm instantly. Without earphones it rings
  normally.
- **Ring limit:** an unanswered alarm stops after 1 to 30 minutes and leaves a
  "Missed" notice, so a forgotten phone never rings until its battery dies.
- **Paper and Night themes**, built to work on small phones, tablets, and in
  landscape.

## How it knows when to ring

```mermaid
flowchart LR
    A[GPS / Wi-Fi fix] --> B{Distance to the<br/>nearest fence edge}
    B -->|far away| C[Wi-Fi/cell<br/>up to every 10 min]
    B -->|within ~2.5 km| D[GPS every<br/>5 to 60 s]
    B -->|inside| E{Arrival?}
    C --> A
    D --> A
    E -->|yes, precise fix| F((Ring))
    E -->|coarse fix| G[Confirm with GPS<br/>up to 45 s] --> F
    F -->|Snooze| H[Inner ring armed] --> A
```

The tracking planner always checks again **before you could cover half the
remaining distance** at your plausible speed, so it gets at least two fixes
before any fence. Fast trains passing a small fence still ring (the path
between two fixes is checked), and a daily "Home" alarm never rings at
midnight while you sleep at home (arrival needs a real exit and return).
Details in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Privacy, in one table

| Stays on your phone | Goes to Google (only when you use it) |
|---|---|
| Your location, always | Map tiles while the map is open |
| Your waypoints and settings | What you type in place search, and the map area |
| Alarm history | |
| Sleep recordings, sound clips, notes | |
| Notifications (read only for app alarms, never stored) | |

The in-app [privacy policy](docs/privacy-policy.md) and
[terms](docs/terms-of-use.md) are generated from the same source the app shows.

## Built with

| | |
|---|---|
| UI | Flutter 3.50, custom "Survey" design system (Big Shoulders Display, Instrument Sans, JetBrains Mono) |
| State & navigation | Riverpod 2, go_router |
| Storage | Drift (SQLite, WAL mode, shared by two isolates), versioned migrations |
| Location | geolocator + Fused Location Provider, adaptive `TrackingPlanner` |
| Background | Foreground service in its own Flutter engine (flutter_background_service) |
| Maps & search | Google Maps SDK, Places API (New) Autocomplete + Details |
| Native | `geo_alarm_native` plugin (Kotlin): wake alarms, sleep tracker, snore classifier, soundscape synthesiser, widget, wake lock, alarm stream, lock-screen policy, in-app "turn on location" dialog |

```mermaid
flowchart TB
    subgraph UI isolate
      S[Screens] --> C[Controllers]
    end
    subgraph Service isolate
      M[Monitor] --> P[TrackingPlanner]
      M --> G[GeofenceEvaluator]
      M --> R[AlarmService: sound, vibration, notification]
    end
    C <-->|commands / heartbeat| M
    C --> DB[(SQLite)]
    M --> DB
    N[Notification actions] --> DB
```

## Getting started

**Requirements:** Flutter 3.50+, Android SDK 36, JDK 17, a Google Maps API key
with *Maps SDK for Android* and *Places API (New)* enabled.

```bash
git clone https://github.com/Daksh-K-11/Geo-Alarm.git
cd Geo-Alarm
echo "MAPS_API_KEY=your-key" >> android/local.properties   # git-ignored
flutter pub get
dart run build_runner build      # generated models and database code
flutter run
```

Without a key the app still works: tap the map or paste coordinates.

**Release:** `flutter build appbundle --release --obfuscate --split-debug-info=build-symbols`
(needs `android/key.properties` + an upload keystore, both git-ignored).
Shipping to Play, step by step: [docs/PLAY_STORE.md](docs/PLAY_STORE.md).

## Project layout

```
lib/
  core/          design system (theme, ui, router, utils)
  features/
    alarms/      model, geofence + tracking logic, editor, ringing screen
    sleep/       alarms and reminders, tracking, analysis, journal, sounds, import/export
    location/    map picker, place search, location disclosure
    onboarding/  first-run introduction and its illustrations
    settings/    what all alarms share, place settings, backup and restore
    about/       help, terms, privacy policy, open-source licences
  services/      background monitor, alarm, audio, notifications, permissions
packages/
  geo_alarm_native/   Kotlin plugin, registered in every Flutter engine
tool/            icon, tone, screenshot and legal-text generators
test/            unit, widget, gesture, migration and screen-size tests
store/           icon, feature graphic, screenshots
docs/            architecture, Play Store guide, privacy policy, terms
```

## Quality

- **496 Dart tests and 35 Kotlin tests**: wake times, sleep analysis, sound
  synthesis and classification, CSV import, geofence and snooze rules, the tracking planner, the
  database upgrades (real v2 databases), place-search parsing, gesture tests for
  the radius dial, and every main screen rendered on a 320 dp phone with 130 %
  text, a phone in landscape, and tablets in both orientations, in both themes.
- Icons, tones, store screenshots and legal pages are **generated from code**,
  so they never drift from the app:

```bash
flutter test tool/app_icon/generate_icon_test.dart   # launcher, notification, store icons
dart run tool/sounds/generate_tones.dart             # the six alarm tones
flutter test tool/store/screenshots_test.dart        # store/screenshots, feature graphic
flutter test tool/legal/export_legal_test.dart       # docs/privacy-policy.md, terms
flutter test tool/release/release_check_test.dart    # what is still to fill in before a release
```

## Credits

Fonts: [Big Shoulders Display](https://github.com/xotypeco/big_shoulders),
[Instrument Sans](https://github.com/Instrument/instrument-sans) and
[JetBrains Mono](https://github.com/JetBrains/JetBrainsMono), all SIL Open Font
License 1.1. Maps and place data © Google.
