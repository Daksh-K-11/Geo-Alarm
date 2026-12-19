import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// Small logging facade.
///
/// A facade (instead of `print`) means the background isolate and the UI
/// isolate log identically, and logging can later be routed to a file without
/// touching any call site.
class AppLogger {
  const AppLogger(this.tag);

  final String tag;

  void d(String message) => _log('DEBUG', message);
  void i(String message) => _log('INFO', message);
  void w(String message) => _log('WARN', message);

  void e(String message, [Object? error, StackTrace? stackTrace]) {
    developer.log(
      message,
      name: tag,
      level: 1000,
      error: error,
      stackTrace: stackTrace,
    );
  }

  void _log(String level, String message) {
    if (kDebugMode) {
      developer.log('[$level] $message', name: tag);
    }
  }
}
