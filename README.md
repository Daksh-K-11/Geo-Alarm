<p align="center">
  <img src="store/feature_graphic.png" alt="Geo Alarm: wake up when you arrive" width="100%">
</p>

<h1 align="center">Geo Alarm</h1>

<p align="center">
  <b>An alarm for places, not times.</b><br>
  Fall asleep on the train. Geo Alarm wakes you at your stop.
</p>

<p align="center">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-3.14-0175C2?logo=dart&logoColor=white">
  <img alt="Android" src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white">
  <img alt="Tests" src="https://img.shields.io/badge/tests-182%20passing-4C7A24">
  <img alt="Privacy" src="https://img.shields.io/badge/location-never%20leaves%20the%20phone-E0451A">
</p>

<p align="center">
  <img src="store/screenshots/1_onboarding.png" width="19%" alt="Introduction">
  <img src="store/screenshots/2_home.png" width="19%" alt="Waypoints on watch">
  <img src="store/screenshots/3_editor.png" width="19%" alt="Radius dial and distance snooze">
  <img src="store/screenshots/4_ringing.png" width="19%" alt="Ringing on arrival">
  <img src="store/screenshots/5_home_night.png" width="19%" alt="Night theme">
</p>

---

## Why it's different

<table>
<tr>
<td width="33%" valign="top">

### 🔒 Private by design
Your location is compared with your waypoints **on the phone** and never
leaves it. No account, no ads, no analytics, no cloud backup.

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
- **Original sounds**: Radar, Siren and Chime are synthesised from code
  (seamless loops, no licences), plus Classic, your own file, or vibration only.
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
| Native | `geo_alarm_native` plugin (Kotlin): wake lock, alarm stream, lock-screen policy, in-app "turn on location" dialog |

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
    location/    map picker, place search, location disclosure
    onboarding/  first-run introduction and its illustrations
    settings/    preferences, permission checklist
    about/       privacy policy and terms (in-app and exported)
  services/      background monitor, alarm, audio, notifications, permissions
packages/
  geo_alarm_native/   Kotlin plugin, registered in every Flutter engine
tool/            icon, tone, screenshot and legal-text generators
test/            unit, widget, gesture, migration and screen-size tests
store/           icon, feature graphic, screenshots
docs/            architecture, Play Store guide, privacy policy, terms
```

## Quality

- **182 tests**: geofence and snooze rules, the tracking planner, the
  database upgrades (real v2 databases), place-search parsing, gesture tests for
  the radius dial, and every main screen rendered on a 320 dp phone with 130 %
  text, a phone in landscape, and tablets in both orientations, in both themes.
- Icons, tones, store screenshots and legal pages are **generated from code**,
  so they never drift from the app:

```bash
flutter test tool/app_icon/generate_icon_test.dart   # launcher, notification, store icons
dart run tool/sounds/generate_tones.dart             # Radar, Siren, Chime
flutter test tool/store/screenshots_test.dart        # store/screenshots, feature graphic
flutter test tool/legal/export_legal_test.dart       # docs/privacy-policy.md, terms
```

## Credits

Fonts: [Big Shoulders Display](https://github.com/xotypeco/big_shoulders),
[Instrument Sans](https://github.com/Instrument/instrument-sans) and
[JetBrains Mono](https://github.com/JetBrains/JetBrainsMono), all SIL Open Font
License 1.1. Maps and place data © Google.
