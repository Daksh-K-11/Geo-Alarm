# Shipping Geo Alarm to Google Play

A start-to-finish checklist. Everything in the app and in this repository is
ready; these are the steps only the account owner can do. Allow a few days:
Google reviews location apps by hand.

---

## 1. Secure the Google Maps / Places API key (do this first)

The key has to be inside the app (the Maps SDK reads it from the manifest), so
anyone can extract it from the APK. That is normal for every Maps app. What
protects you is **restricting** it so it is useless elsewhere, and **capping**
what it can spend.

In [Google Cloud Console](https://console.cloud.google.com/) > *APIs & Services*
> *Credentials* > your key:

1. **Application restrictions → Android apps.** Add package `com.geoalarm.app`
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

Optional: set `LegalInfo.publisher` and `LegalInfo.contactEmail` in that file.
Without them the texts point to the contact email on your Play listing.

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
**Geo Alarm**, type **App**, **Free**, accept the declarations.

> **New personal developer accounts:** before production, Google requires a
> **closed test with at least 12 testers for 14 days**. Start that early
> (*Test and release* > *Closed testing*), invite friends by email or a Google
> Group, and ask them to keep the app installed.

---

## 5. Store listing

*Grow users* > *Store presence* > *Main store listing*. Everything below is
ready to paste.

**App name** (30 max): `Geo Alarm: Location Alarm`

**Short description** (80 max):
`Wake up when you arrive. A private location alarm that works offline.`

**Full description:**

```
Fall asleep on the train. Geo Alarm wakes you at your stop.

Set an alarm for a place, not a time. When you get within the distance you
choose, Geo Alarm rings, even with the screen off and the app closed.

PRIVATE BY DESIGN
• Your location is checked on your phone and never leaves it.
• No account, no ads, no analytics, no tracking.
• Waypoints are not backed up to any cloud.

WORKS OFFLINE
• Alarms run on GPS: no internet needed to ring.
• Only searching for a place goes online. You can turn that off too.

BUILT FOR REAL TRIPS
• Distance snooze: tap Snooze and it rings again closer in.
• Smart tracking that saves battery far away and gets precise near your stop.
• Schedules: once, on a date, or on chosen days, with optional time windows.
• Five alarm sounds, vibration patterns, rings through silent mode.
• Earphones only: ring just in your earphones when they are connected.
• Stop or snooze right from the notification.
• Paper and Night themes. Works on phones and tablets, in any orientation.

Please note: location alarms depend on GPS signal, battery and your phone's
power settings. Do not rely on Geo Alarm as your only way to wake up.
```

**Graphics** (all in `store/`):

| Asset | File | Size |
|---|---|---|
| App icon | `store/play_icon_512.png` | 512 × 512 |
| Feature graphic | `store/feature_graphic.png` | 1024 × 500 |
| Phone screenshots | `store/screenshots/*.png` | 1080 × 2160 |

Regenerate screenshots any time: `flutter test tool/store/screenshots_test.dart`
(demo data, never real places).

**Category:** Travel & Local (or Maps & Navigation). **Tags:** alarm, travel,
commute.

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
| Health | None |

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
   tap **Get started**, allow location.
2. Settings > *Background location* > **Fix** > the explanation > choose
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

## After launch

- Add the Play app signing SHA-1 to the API key (step 1) if you haven't.
- Watch *Android vitals* for crashes and ANRs.
- For each update: bump the version in `pubspec.yaml`, rebuild, upload.
