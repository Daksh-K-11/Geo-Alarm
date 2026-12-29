# Shipping Vigil to Google Play

A start-to-finish checklist of what only the account owner can do. Allow a few
days: Google reviews location apps by hand.

---

## 0. Decided, and still open

Decided on 25 December 2026:

- **Name:** Vigil on the phone, "Vigil: Right Time, Right Place" on Google Play
  (exactly the 30 characters Play allows). The short name lives in `AppConstants.appName` and in `app_name` in
  `android/app/src/main/res/values/strings.xml`.
- **Package id:** `com.vigilalarm.app`. **It can never change after the first
  upload.** The Kotlin `namespace` stays `com.geoalarm.app`; users never see it.
- **Publisher and contact:** in `LegalInfo` (`lib/features/about/legal.dart`).
  Use the same developer name in Play Console.

Still open, and only you can do them:

1. **The name.** Other apps called Vigil exist. Search the trademark registers
   of the countries you publish in (India: IP India, classes 9 and 42).
2. **A lawyer.** The terms and privacy policy were written with care for India
   (Contract Act, Consumer Protection Act 2019, DPDP Act 2023), but not by a
   lawyer. Have one read them before the public launch.
3. **Real nights and trips.** Test on at least two real phones, one of them a
   Xiaomi, Oppo, Vivo or Samsung: overnight, locked, on battery, with Bluetooth
   earphones, and on a real journey. An emulator cannot show what a phone maker
   does to background apps. The closed test is a good time for this.

Then run the check. It fails if a release detail is missing:

```bash
flutter test tool/release/release_check_test.dart
```

---

## 1. Secure the Google Maps / Places API key (do this first)

The key has to be inside the app (the Maps SDK reads it from the manifest), so
anyone can extract it from the APK. That is normal for every Maps app. What
protects you is **restricting** it so it is useless elsewhere, and **capping**
what it can spend.

In [Google Cloud Console](https://console.cloud.google.com/) > *APIs & Services*
> *Credentials* > your key:

> Checked on 25 December 2026: the key accepts `com.vigilalarm.app` with the
> upload key and refuses other apps. The **Play app signing** SHA-1 below still
> has to be added after the first upload.

1. **Application restrictions → Android apps.** Add package `com.vigilalarm.app`
   with **each** SHA-1 below:
   - your **upload key** (`android/upload-keystore.jks`):
     `keytool -list -v -keystore android/upload-keystore.jks -alias upload`
   - your **debug key** (only while testing; remove for production if you like)
   - the **Play app signing key**: after your first upload, Play Console >
     *Test and release* > *App integrity* > *App signing* > "SHA-1 certificate
     fingerprint". **Without this one the map is blank for everyone who
     installs from Play.**
2. **API restrictions → Restrict key** to exactly: *Maps SDK for Android* and
   *Places API (New)*.
3. **Quotas** (*APIs & Services* > *Places API (New)* > *Quotas*): cap
   Autocomplete and Place Details requests per day (e.g. 2,000) so a leaked or
   abused key can never run up a bill.
4. **Billing** > *Budgets & alerts*: add a budget (e.g. $5) with email alerts.

The app already sends `X-Android-Package` / `X-Android-Cert` with every Places
request, so a key restricted to the app works for search too.

Secrets never go into git: `android/local.properties` (the key),
`android/key.properties` and `android/upload-keystore.jks` are git-ignored.
**Back up the keystore and its passwords** (password manager + an offline
copy). Losing them means you can never update the app.

---

## 2. Host the privacy policy and terms (free, 2 minutes)

Play requires the privacy policy at a public URL. This repo already contains
it, generated from the exact text the app shows:

1. GitHub repo > *Settings* > *Pages* > *Build and deployment*: Source
   **Deploy from a branch**, branch **main**, folder **/docs**, Save.
2. After a minute the pages are live at:
   - `https://daksh-k-11.github.io/Geo-Alarm/privacy-policy.html`
   - `https://daksh-k-11.github.io/Geo-Alarm/terms-of-use.html`

If the policy ever changes, edit `lib/features/about/legal.dart`, then run
`flutter test tool/legal/export_legal_test.dart` to regenerate `docs/`.

---

## 3. Build the release

```bash
# bump version in pubspec.yaml first (e.g. 1.0.0+1 -> 1.0.1+2) for updates
flutter build appbundle --release --obfuscate --split-debug-info=build-symbols
```

Upload `build/app/outputs/bundle/release/app-release.aab`. Keep
`build-symbols/` (git-ignored) to read crash stack traces later.

Play builds a small, device-specific download from the bundle (one CPU type,
one screen density); see the README for the measured size.

---

## 4. Create the app in Play Console

[Play Console](https://play.google.com/console) > *Create app*: name
**Vigil: Right Time, Right Place**, type **App**, **Free**, accept the declarations.

> **New personal developer accounts:** before production, Google requires a
> **closed test with at least 12 testers for 14 days**. Start that early
> (*Test and release* > *Closed testing*), invite friends by email or a Google
> Group, and ask them to keep the app installed.

---

## 5. Store listing

*Grow users* > *Store presence* > *Main store listing*. Everything below is
ready to paste.

**App name** (30 max): `Vigil: Right Time, Right Place`

**Short description** (80 max):
`Alarms, reminders, sleep tracking and alarms for places. Private, offline.`

**Full description:**

```
Right time. Right place. Every alarm you need, in one private app.

ALARMS AND REMINDERS
• Alarms for any time of day: once, on a date or on chosen days.
• Reminders with a note, that come back until you say Done if you like.
• Earphones: ring only where you hear it, with the speaker as a fallback or never.
• Two at the same time take turns. Nothing is lost.

ALARMS FOR APPS
• Pick an app, and its notification rings like a real alarm.
• Any notification, only from one person, or only with your words.
• Only on the days and hours you choose, and quiet in between.
• Optional. Read on your phone, only for apps you chose, never stored.

SLEEP AND WAKE
• Smart wake: rings in light sleep, up to 45 minutes before your time. You choose:
  always ring by then, or only in light sleep.
• Puzzles, limited snoozes and a "Still up?" check for heavy sleepers.
• Sleep tracking with charts, score, sleep debt and trends.
• Optional snoring and sleep-talk detection, analysed on your phone.
• Rain, ocean, wind and noise, mixed your way, with a sleep timer.
• A journal you can edit: times, tags, notes, sounds, or delete any of it.
• Bring nights from another tracker as CSV. Export yours any time.

ALARMS FOR PLACES
Fall asleep on the train. Vigil wakes you at your stop.

Set an alarm for a place, not a time. When you get within the distance you
choose, Vigil rings, even with the screen off and the app closed.

PRIVATE BY DESIGN
• Alarms, sleep, sounds, notifications and location stay on your phone. Location
  and notifications are checked there and never leave it.
• No account, no ads, no analytics, no tracking.
• No cloud. Back up to a file of your own when you want.

WORKS OFFLINE
• Alarms run on GPS: no internet needed to ring.
• Only searching for a place goes online. You can turn that off too.

BUILT FOR REAL TRIPS
• Distance snooze: tap Snooze and it rings again closer in.
• Smart tracking that saves battery far away and gets precise near your stop.
• Schedules: once, on a date, or on chosen days, with optional time windows.
• Six alarm sounds, vibration patterns, rings through silent mode.
• Stop or snooze right from the notification.
• Paper and Night themes. Works on phones and tablets, in any orientation.

Sleep stages are estimates from movement. Vigil is not a medical device.

Please note: alarms depend on battery and your phone's power settings, and
location alarms also on GPS signal. Do not rely on
Vigil as your only way to wake up, or for medicine.
```

**Graphics** (all in `store/`):

| Asset | File | Size |
|---|---|---|
| App icon | `store/play_icon_512.png` | 512 × 512 |
| Feature graphic | `store/feature_graphic.png` | 1024 × 500 |
| Phone screenshots | `store/screenshots/*.png` | 1080 × 2160 |

Regenerate screenshots any time: `flutter test tool/store/screenshots_test.dart`
(demo data, never real places).

**Category:** Tools (or Health & Fitness). **Tags:** alarm clock, reminder, sleep.

---

## 6. App content (*Policy* > *App content*)

Answer each section exactly like this:

| Section | Answer |
|---|---|
| Privacy policy | the GitHub Pages URL from step 2 |
| Ads | **No**, the app contains no ads |
| App access | **All functionality is available without special access** |
| Content rating | Questionnaire: category *Utility/Productivity*; answer **No** to everything. Result: Everyone / PEGI 3 |
| Target audience | **18 and over** (keeps the app out of the Families program; the app is not designed for children) |
| News app | No |
| Government app | No |
| Financial features | None |
| Health | Complete the *Health apps* declaration: **Sleep management**. Not a medical device, no Health Connect, no health research |

### Data safety

Play counts data as "collected" only when it leaves the phone. Location used on
the phone is **not** collected. What does leave the phone is the place-search
text and the map area, sent to Google Places when online search is on.

- *Does your app collect or share any of the required user data types?* **Yes**
- *Is all of the user data encrypted in transit?* **Yes**
- *Do you provide a way for users to request that their data is deleted?*
  **Yes**: Settings > Erase all data (nothing is stored off the phone)
- Data types:
  - **Location > Approximate location**: Collected, not shared. Processed
    ephemerally. **Optional** (online search can be off). Purpose: *App
    functionality*.
  - **App activity > In-app search history**: Collected, not shared. Processed
    ephemerally. Optional. Purpose: *App functionality*.
- Also review Google's own disclosure for the Maps SDK (it sends technical data
  such as IP address and map views to Google):
  <https://developers.google.com/maps/documentation/android-sdk/play-data-disclosure>

### Sensitive permissions (these need a short video)

Record **one** screen recording (30 to 60 seconds, phone in portrait) and upload
it to YouTube as **Unlisted**. Show, in order:

1. Fresh install: the introduction's last page (the location explanation),
   tap **Accept**, allow location.
2. Settings > *Place alarms* > *Background location* > **Fix** > the explanation > choose
   **Allow all the time**.
3. Add a waypoint and switch it on.
4. Lock the phone. Arrive (or simulate: *Developer options* > *Select mock
   location app* with any fake-GPS app) and show the alarm ringing on the lock
   screen, then the persistent "Watching" notification.

Then fill in:

- **Location permissions** (*App content* > *Sensitive permissions*):
  - Core feature: *"Rings an alarm when the user reaches a place they chose,
    including when the app is closed and the screen is off."*
  - Why background access is needed: *"Users set an alarm and put the phone
    away (often asleep on a bus or train). The app must check the location
    with the app closed to ring on arrival. Location is processed on the device
    only and never leaves it."*
  - Video link.
- **Foreground service** (`FOREGROUND_SERVICE_LOCATION`): type **Location**;
  task: *"Continuous location monitoring for user-set arrival alarms; a
  persistent notification shows while it runs, and it stops when no alarm is
  on."* Same video link.
- **Foreground service: other types.** Show each in the video.
  - *Health* (`FOREGROUND_SERVICE_HEALTH`): sleep tracking by movement, started
    by the user with "Start sleep", until they stop it or the alarm does.
  - *Microphone* (`FOREGROUND_SERVICE_MICROPHONE`): optional snore and talk
    detection during that same session; off by default.
  - *Media playback*: sleep sounds the user starts, and the ringing alarm.
  - *System exempted* (`FOREGROUND_SERVICE_SYSTEM_EXEMPTED`): allowed for apps
    holding `USE_EXACT_ALARM` that ring alarms.
- **Exact alarms** (`USE_EXACT_ALARM`): the app's core function is an **alarm
  clock**; this permission is reserved for exactly that.
- **Microphone** (`RECORD_AUDIO`): asked only when the user switches on
  "Listen for snoring", after an in-app explanation. Audio stays on the phone,
  so it is *not* "collected" in the Data safety form.
- **Notification access** (`BIND_NOTIFICATION_LISTENER_SERVICE`, new in 1.1.0):
  on 28 December 2026 Google's permissions policy named no declaration form for
  it. What the User Data policy does require is built in: a disclosure inside
  the app, right before Android's switch, agreed to with a tap. Check:
  - *Data safety*: nothing to add. Data only processed on the phone is not
    "collected", and neither notifications nor the list of apps leave it.
  - The store description has to mention the feature (see step 5).
  - If a reviewer asks: *"Users can choose an app whose notifications should
    ring an alarm, for all or for certain words. The listener reads only the
    chosen apps' notifications, in memory, on the device. Nothing is stored or
    transmitted. It is optional, off by default, needs consent on an in-app
    disclosure, and disconnects while no such alarm is on."* Offer a video:
    Alarms > *Add an app alarm* > the disclosure > *Agree* > Android's switch >
    pick an app > Save > a notification arrives > it rings.
- **Installed apps**: the app uses a `<queries>` entry for launcher apps, not
  `QUERY_ALL_PACKAGES`, so that declaration does not apply.
- **Full-screen intent** (`USE_FULL_SCREEN_INTENT`): use case **Alarm**.
- **Battery optimisation exemption** (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`):
  if asked, explain the alarm must survive Doze to ring on time. Google
  occasionally questions this permission; if it is ever refused, remove it from
  `AndroidManifest.xml`. The Settings checklist will then simply send users to
  the system battery screen.

---

## 7. Release

1. *Test and release* > *Closed testing* > create a release, upload the `.aab`,
   release notes: "First release."
2. After the 14-day closed test (new personal accounts), *Production* >
   *Create release* > promote the same build.
3. Review usually takes 1 to 7 days for apps with background location.

## Updating to 1.1.0 (from 1.0.0)

1. **Push `docs/` first**: the privacy policy at the public URL must already
   describe notification access and "Try it" when Google reviews the update.
2. Update the full description (step 5) and the screenshots (`store/screenshots`).
3. Upload the new `.aab` to a testing track, try app alarms on a real phone,
   then promote it. Release notes, ready to paste:

   ```
   New: app alarms. Pick an app, and its notification rings like a real alarm:
   any notification, only from one person, or only with your words, and never from
   people you leave out. Set days, hours and a quiet time. Optional and off until you agree; notifications are
   read on your phone and never stored.
   Smart wake: always ring, or only in light sleep.
   Clearer tones, two new ones, richer sleep sounds, all permissions in one place.
   The privacy policy and terms are updated.
   ```

## After launch

- Add the Play app signing SHA-1 to the API key (step 1) if you haven't.
- Watch *Android vitals* for crashes and ANRs.
- For each update: bump the version in `pubspec.yaml`, rebuild, upload.
