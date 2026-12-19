import 'package:flutter/material.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import '../../../core/constants/app_constants.dart';

part 'app_settings.freezed.dart';
part 'app_settings.g.dart';

/// User preferences. Persisted in Isar as a single row (id = 0).
@freezed
abstract class AppSettings with _$AppSettings {
  const factory AppSettings({
    @Default(ThemeMode.system) ThemeMode themeMode,

    /// Play the alarm through the ALARM stream at max volume, so it is audible
    /// even when the ringer is silenced (Android permits this for the alarm
    /// stream; Do Not Disturb may still override it).
    @Default(true) bool overrideSilentMode,

    /// Turn the screen on when an alarm fires.
    @Default(true) bool wakeScreenOnAlarm,

    /// Allow the optional Google Places search. When off, no search query
    /// leaves the device: pick on the map or type coordinates.
    @Default(true) bool enableOnlineSearch,

    /// How long an unanswered alarm rings before it stops by itself, minutes.
    @Default(AppConstants.defaultRingLimitMinutes) int ringLimitMinutes,

    /// The user has seen and accepted the in-app explanation of background
    /// location use (Google Play "prominent disclosure").
    @Default(false) bool locationDisclosureAccepted,

    /// The first-run introduction has been completed.
    @Default(false) bool onboardingDone,
  }) = _AppSettings;

  factory AppSettings.fromJson(Map<String, dynamic> json) =>
      _$AppSettingsFromJson(json);
}
