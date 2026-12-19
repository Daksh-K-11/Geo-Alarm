/// Small text formatters shared by the UI, the model and the service, so a
/// "07" or "09:30" is built the same way everywhere.
library;

/// `7` -> `07`.
String twoDigits(int n) => n.toString().padLeft(2, '0');

/// `9, 5` -> `09:05`.
String clockLabel(int hour, int minute) =>
    '${twoDigits(hour)}:${twoDigits(minute)}';

/// `2026-12-18`.
String isoDateLabel(DateTime d) =>
    '${d.year}-${twoDigits(d.month)}-${twoDigits(d.day)}';
