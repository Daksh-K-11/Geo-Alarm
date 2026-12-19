import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:just_audio/just_audio.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/app_logger.dart';
import '../features/alarms/domain/alarm.dart';
import '../features/alarms/domain/alarm_enums.dart';

/// Owns the alarm sound.
class AudioService {
  AudioService();

  static const AppLogger _log = AppLogger('AudioService');

  AudioPlayer? _player;
  Timer? _previewTimer;
  bool _sessionConfigured = false;

  /// How long a tap-to-preview plays before stopping itself.
  static const Duration previewDuration = Duration(seconds: 10);

  /// Starts looping the alarm's tone. Never throws.
  Future<void> play(Alarm alarm, {required bool overrideSilentMode}) async {
    await stop();

    if (alarm.ringtoneSource == RingtoneSource.none) {
      _log.i('Alarm ringtone is set to none; skipping audio playback');
      return;
    }

    try {
      await _configureSession();
      try {
        await GeoAlarmNative.setVolumeControlStreamToAlarm();
      } catch (_) {}
      if (overrideSilentMode) {
        try {
          await GeoAlarmNative.maximiseAlarmVolume();
        } catch (e) {
          _log.w('maximiseAlarmVolume failed: $e');
        }
      }

      final AudioPlayer player = AudioPlayer();
      _player = player;

      await player.setLoopMode(LoopMode.one);
      await player.setVolume(1.0);
      await _loadSource(player, alarm);
      unawaited(player.play());
    } catch (error, stack) {
      _log.e('play failed to initialize', error, stack);
    }
  }

  /// Plays the first [previewDuration] of a tone, then stops on its own.
  Future<void> preview(Alarm alarm) async {
    await stop();

    if (alarm.ringtoneSource == RingtoneSource.none) {
      _log.i('Alarm ringtone is set to none; skipping audio preview');
      return;
    }

    try {
      await _configureSession();
      try {
        await GeoAlarmNative.setVolumeControlStreamToAlarm();
      } catch (_) {}
      final AudioPlayer player = AudioPlayer();
      _player = player;

      // The tones are short seamless loops; the timer ends the preview.
      await player.setLoopMode(LoopMode.one);
      await player.setVolume(1.0);
      await _loadSource(player, alarm);
      unawaited(player.play());

      _previewTimer = Timer(previewDuration, stop);
    } catch (error, stack) {
      _log.e('preview failed', error, stack);
      rethrow;
    }
  }

  /// Whether a preview (or alarm) is currently sounding.
  bool get isPlaying => _player?.playing ?? false;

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
                    'assets/sounds/classic.mp3',
              ),
            RingtoneSource.customFile => player.setFilePath(
                alarm.ringtonePath!,
              ),
            RingtoneSource.none => null,
          },
      // Fallback 1: Bundled classic tone
      () async => player.setAsset('assets/sounds/classic.mp3'),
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

    try {
      await _player?.stop();
      await _player?.dispose();
      try {
        await GeoAlarmNative.restoreAlarmVolume();
        await GeoAlarmNative.resetVolumeControlStream();
      } catch (_) {}
    } catch (error, stack) {
      _log.e('stop failed', error, stack);
    } finally {
      _player = null;
    }
  }

  Future<void> _configureSession() async {
    if (_sessionConfigured) return;
    try {
      final AudioSession session = await AudioSession.instance;
      await session.configure(
        const AudioSessionConfiguration(
          androidAudioAttributes: AndroidAudioAttributes(
            contentType: AndroidAudioContentType.sonification,
            usage: AndroidAudioUsage.alarm,
            flags: AndroidAudioFlags.audibilityEnforced,
          ),
          androidAudioFocusGainType: AndroidAudioFocusGainType.gainTransient,
          androidWillPauseWhenDucked: false,
        ),
      );
      _sessionConfigured = true;
    } catch (e) {
      _log.w('configureSession skipped or failed: $e');
    }
  }
}
