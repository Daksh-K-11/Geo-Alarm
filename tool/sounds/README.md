Bundled alarm tones (referenced by BundledTones in
lib/core/constants/app_constants.dart):

  classic.wav  synthesised by tool/sounds/generate_tones.dart
  radar.wav    synthesised by tool/sounds/generate_tones.dart
  siren.wav    synthesised by tool/sounds/generate_tones.dart
  chime.wav    synthesised by tool/sounds/generate_tones.dart
  marimba.wav  synthesised by tool/sounds/generate_tones.dart
  daybreak.wav synthesised by tool/sounds/generate_tones.dart

The .wav tones are generated from code (no samples, no third-party audio), so
there is no licence to track. Regenerate with:

  dart run tool/sounds/generate_tones.dart

Each file is exactly one seamless loop; the alarm plays it with LoopMode.one.
If a file is missing, AudioService falls back to the device default alarm tone,
and if that also fails it degrades to vibration-only (never a crash).
