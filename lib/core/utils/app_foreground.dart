import 'package:flutter/widgets.dart';

/// Remembers since when the app has been continuously on screen.
///
/// The ringing screen uses it to decide where Stop / Snooze lead:
///  * the user was already in the app when the alarm rang -> stay in the app;
///  * the alarm brought the app up (lock screen, screen off, another app, a
///    tap on the notification) -> step aside, back to what was there before.
class AppForeground with WidgetsBindingObserver {
  AppForeground._();

  static final AppForeground instance = AppForeground._();

  DateTime? _resumedSince;
  bool _initialised = false;

  /// When the app last came on screen, or null while it is not on screen.
  DateTime? get resumedSince => _resumedSince;

  void init() {
    if (_initialised) return;
    _initialised = true;
    WidgetsBinding.instance.addObserver(this);
    final AppLifecycleState? state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) {
      _resumedSince = DateTime.now();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _resumedSince ??= DateTime.now();
      case AppLifecycleState.inactive:
        // Notification shade, permission dialog: still in the app.
        break;
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _resumedSince = null;
    }
  }

  /// True when the app was on screen already before [moment].
  bool wasOpenBefore(DateTime moment) {
    final DateTime? since = _resumedSince;
    return since != null && since.isBefore(moment);
  }

  @visibleForTesting
  void debugSet(DateTime? resumedSince) => _resumedSince = resumedSince;
}
