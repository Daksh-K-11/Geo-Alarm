import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:just_audio/just_audio.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/app_logger.dart';
import '../features/alarms/domain/alarm.dart';
import '../features/alarms/domain/alarm_enums.dart';

/// Where a ring is heard.
enum AudioRoute {
  /// The alarm stream: Android plays it through the speaker (and any
  /// connected earphones), even in silent mode.
  loud,

  /// The media stream, which Android sends to connected earphones only.
  /// Used when the alarm asks for it and earphones are connected.
  earphones,
}

/// Owns the alarm sound.
///
/// **Earphones only.** Android deliberately plays alarm-type audio through
/// the loudspeaker even when earphones are in. An alarm set to ring in
/// earphones therefore plays as *media* while they are connected (media goes
/// to the earphones alone), with three safeguards:
///  * pulled out or disconnected mid-ring: it switches to [AudioRoute.loud]
///    at once, so the alarm can never go silent;
///  * media volume near zero: lifted to a safe floor, restored afterwards;
///  * it fades in over a few seconds instead of starting at full volume.
///
/// **Never paused.** The player does not react to audio interruptions on its
/// own (that would pause an alarm when earphones are unplugged or another app
/// plays a sound); this class decides instead.
class AudioService {
  AudioService();

  static const AppLogger _log = AppLogger('AudioService');

  AudioPlayer? _player;
  Timer? _previewTimer;
  Timer? _fade;
  StreamSubscription<void>? _unplugged;

  /// How long a tap-to-preview plays before stopping itself.
  static const Duration previewDuration = Duration(seconds: 10);

  /// Lowest media volume an earphone alarm rings at (fraction of maximum).
  static const double earphoneVolumeFloor = 0.4;

  static const AndroidAudioAttributes _alarmAttributes = AndroidAudioAttributes(
    contentType: AndroidAudioContentType.sonification,
    usage: AndroidAudioUsage.alarm,
    flags: AndroidAudioFlags.audibilityEnforced,
  );

  static const AndroidAudioAttributes _mediaAttributes = AndroidAudioAttributes(
    contentType: AndroidAudioContentType.music,
    usage: AndroidAudioUsage.media,
  );

  /// Where [alarm] would ring right now.
  static Future<AudioRoute> routeFor(Alarm alarm) async =>
      alarm.ringInEarphones && await GeoAlarmNative.isHeadsetConnected()
          ? AudioRoute.earphones
          : AudioRoute.loud;

  /// Starts looping the alarm's tone. Never throws.
  Future<void> play(Alarm alarm, {required bool overrideSilentMode}) async {
    try {
      await _start(alarm, boostVolume: overrideSilentMode, preview: false);
    } catch (error, stack) {
      _log.e('play failed to initialize', error, stack);
    }
  }

  /// Plays the first [previewDuration] of a tone, then stops on its own.
  /// Uses the alarm's own route, so earphones-only can be tried out.
  Future<void> preview(Alarm alarm) async {
    try {
      await _start(alarm, boostVolume: false, preview: true);
      if (_player != null) _previewTimer = Timer(previewDuration, stop);
    } catch (error, stack) {
      _log.e('preview failed', error, stack);
      rethrow;
    }
  }

  /// Whether a preview (or alarm) is currently sounding.
  bool get isPlaying => _player?.playing ?? false;

  Future<void> _start(
    Alarm alarm, {
    required bool boostVolume,
    required bool preview,
    AudioRoute? forceRoute,
  }) async {
    await stop();

    if (alarm.ringtoneSource == RingtoneSource.none) {
      _log.i('Alarm ringtone is set to none; no sound');
      return;
    }

    final AudioRoute route = forceRoute ?? await routeFor(alarm);
    final bool earphones = route == AudioRoute.earphones;
    _log.i('Ringing on ${route.name}');

    final AudioSession session = await AudioSession.instance;
    try {
      await session.configure(
        AudioSessionConfiguration(
          androidAudioAttributes:
              earphones ? _mediaAttributes : _alarmAttributes,
          androidAudioFocusGainType: AndroidAudioFocusGainType.gainTransient,
          androidWillPauseWhenDucked: false,
        ),
      );
      // Takes audio focus: music playing in the earphones pauses while the
      // alarm rings and resumes after.
      await session.setActive(true);
    } catch (e) {
      _log.w('audio session setup failed: $e');
    }

    try {
      if (earphones) {
        await GeoAlarmNative.setVolumeControlStreamToMedia();
        if (!preview) {
          await GeoAlarmNative.ensureMediaVolume(
            minFraction: earphoneVolumeFloor,
          );
        }
      } else {
        await GeoAlarmNative.setVolumeControlStreamToAlarm();
        if (boostVolume) await GeoAlarmNative.maximiseAlarmVolume();
      }
    } catch (e) {
      _log.w('volume setup failed: $e');
    }

    final AudioPlayer player = AudioPlayer(handleInterruptions: false);
    _player = player;
    await player.setAndroidAudioAttributes(
      earphones ? _mediaAttributes : _alarmAttributes,
    );
    await player.setLoopMode(LoopMode.one);
    await player.setVolume(earphones ? 0.2 : 1.0);
    await _loadSource(player, alarm);
    unawaited(player.play());

    if (earphones) {
      _fadeIn(player);
      // Earphones pulled out: Android announces "becoming noisy". Never let
      // that silence the alarm: ring out loud instead.
      _unplugged = session.becomingNoisyEventStream.listen((_) {
        if (!identical(_player, player)) return;
        _log.i('Earphones disconnected while ringing; switching to loud');
        unawaited(
          _start(
            alarm,
            boostVolume: boostVolume,
            preview: preview,
            forceRoute: AudioRoute.loud,
          ).catchError((Object e) => _log.e('switch to loud failed', e)),
        );
      });
    }
  }

  /// 20 % to full volume over about 6 seconds: gentle in the ears.
  void _fadeIn(AudioPlayer player) {
    _fade?.cancel();
    double volume = 0.2;
    _fade = Timer.periodic(const Duration(milliseconds: 300), (Timer t) {
      if (!identical(_player, player) || volume >= 1) {
        t.cancel();
        return;
      }
      volume = (volume + 0.04).clamp(0.0, 1.0);
      unawaited(player.setVolume(volume));
    });
  }

  /// Resolves the tone, trying progressively safer sources.
  Future<void> _loadSource(AudioPlayer player, Alarm alarm) async {
    final List<Future<Duration?> Function()> candidates =
        <Future<Duration?> Function()>[
      () async => switch (alarm.ringtoneSource) {
            RingtoneSource.deviceDefault => player.setUrl(
                await _requireDefaultAlarmUri(),
              ),
            // By name first: alarms saved before the tones were re-recorded
            // still store the old '.mp3' paths.
            RingtoneSource.bundled => player.setAsset(
                BundledTones.pathFor(alarm.ringtoneName) ??
                    alarm.ringtonePath ??
                    'assets/sounds/classic.wav',
              ),
            RingtoneSource.customFile => player.setFilePath(
                alarm.ringtonePath!,
              ),
            RingtoneSource.none => null,
          },
      // Fallback 1: Bundled classic tone
      () async => player.setAsset('assets/sounds/classic.wav'),
      // Fallback 2: system default alarm tone
      () async => player.setUrl(await _requireDefaultAlarmUri()),
    ];

    for (final Future<Duration?> Function() candidate in candidates) {
      try {
        await candidate();
        return;
      } catch (error) {
        _log.w('audio source failed, trying fallback: $error');
      }
    }
    throw StateError('No playable alarm tone found');
  }

  Future<String> _requireDefaultAlarmUri() async {
    final String? uri = await GeoAlarmNative.defaultAlarmUri();
    if (uri == null || uri.isEmpty) {
      throw StateError('Device reports no default alarm tone');
    }
    return uri;
  }

  Future<void> stop() async {
    _previewTimer?.cancel();
    _previewTimer = null;
    _fade?.cancel();
    _fade = null;
    await _unplugged?.cancel();
    _unplugged = null;

    final AudioPlayer? player = _player;
    _player = null;
    try {
      await player?.stop();
      await player?.dispose();
    } catch (error, stack) {
      _log.e('stop failed', error, stack);
    }
    try {
      // Restores both the alarm and the media volume if a ring changed them.
      await GeoAlarmNative.restoreAlarmVolume();
      await GeoAlarmNative.resetVolumeControlStream();
    } catch (_) {}
    if (player != null) {
      try {
        // Gives audio focus back, so the user's music resumes.
        await (await AudioSession.instance).setActive(false);
      } catch (_) {}
    }
  }
}
