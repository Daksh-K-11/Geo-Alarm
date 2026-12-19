import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:vibration/vibration.dart';

import '../core/utils/app_logger.dart';
import '../features/alarms/domain/alarm_enums.dart';

/// Plays and stops the looping vibration patterns.
class VibrationService {
  const VibrationService();

  static const AppLogger _log = AppLogger('VibrationService');

  /// Starts an infinitely repeating [preset].
  ///
  /// The native channel is tried first because it maintains a static reference
  /// across Flutter engine isolates. The third-party plugin is only called if
  /// native invocation fails; running both concurrently caused hardware vibrator
  /// cancellation.
  Future<void> start(VibrationPreset preset) async {
    if (preset == VibrationPreset.none) return;
    final bool nativeSuccess =
        await GeoAlarmNative.startVibration(preset.pattern);
    if (!nativeSuccess) {
      _log.w('Native vibration failed, attempting fallback plugin');
      await _startPlugin(preset);
    }
  }

  Future<void> _startPlugin(VibrationPreset preset) async {
    try {
      await Vibration.vibrate(
        pattern: preset.pattern,
        repeat: 0,
      );
    } catch (error, stack) {
      _log.e('vibration plugin failed', error, stack);
    }
  }

  /// One-shot confirmation buzz (used when previewing a preset in the editor).
  Future<void> preview(VibrationPreset preset) async {
    if (preset == VibrationPreset.none) return;
    try {
      await Vibration.vibrate(pattern: preset.pattern);
    } catch (error, stack) {
      _log.e('preview failed', error, stack);
    }
  }

  Future<void> stop() async {
    try {
      await GeoAlarmNative.stopVibration();
      await Vibration.cancel();
    } catch (error, stack) {
      _log.e('stop failed', error, stack);
    }
  }
}
