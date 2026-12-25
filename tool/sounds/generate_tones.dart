// Synthesises the bundled Classic, Radar, Siren and Chime alarm tones.
//
//   dart run tool/sounds/generate_tones.dart
//
// Written from scratch (additive synthesis), so the app owns them outright:
// no samples, no third-party recordings, no licence to track.
//
// Every tone is rendered into a circular buffer exactly one loop long, so
// note tails wrap around to the start and the file loops seamlessly (the
// alarm plays it with LoopMode.one).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const int sampleRate = 32000;

void main(List<String> args) {
  final String out = args.isEmpty ? 'assets/sounds' : args.first;
  _write('$out/classic.wav', classic());
  _write('$out/radar.wav', radar());
  _write('$out/siren.wav', siren());
  _write('$out/chime.wav', chime());
}

// ------------------------------------------------------------------- classic --

/// The bedside alarm clock: four quick beeps and a rest. Two pitches a fifth
/// apart, because a single high one is what older ears hear worst.
Float64List classic() {
  const double loop = 2.0;
  final Float64List buf = Float64List((loop * sampleRate).round());
  for (final double group in <double>[0, 1.0]) {
    for (int i = 0; i < 4; i++) {
      _beep(buf, group + i * 0.14, 0.09);
    }
  }
  return _normalise(buf, peak: 0.85);
}

void _beep(Float64List buf, double start, double length) {
  final int n = (length * sampleRate).round();
  final int s0 = (start * sampleRate).round();
  for (int i = 0; i < n; i++) {
    final double t = i / sampleRate;
    // Soft edges of 4 ms, so that it beeps and does not click.
    final double env =
        math.min(1, math.min(t, length - t) / 0.004).clamp(0, 1).toDouble();
    double v = 0;
    for (final (double f, double a) in <(double, double)>[
      (1046.5, 1.0), // C6
      (1568.0, 0.55), // G6
      (3139.5, 0.22),
      (5232.5, 0.08),
    ]) {
      v += a * math.sin(2 * math.pi * f * t);
    }
    buf[(s0 + i) % buf.length] += env * v;
  }
}

// --------------------------------------------------------------------- radar --

/// Sonar pings: three on one pitch and an answering higher one, each with a
/// soft, darker echo, then the phrase again.
Float64List radar() {
  const double loop = 3.2;
  final Float64List buf = Float64List((loop * sampleRate).round());
  const double low = 1318.5; // E6
  const double high = 1760.0; // A6
  for (final double phrase in <double>[0, 1.6]) {
    for (final (double at, double f) in <(double, double)>[
      (0.00, low),
      (0.30, low),
      (0.60, low),
      (0.90, high),
    ]) {
      _ping(buf, phrase + at, f, gain: 1.0, bright: true);
      _ping(buf, phrase + at + 0.19, f, gain: 0.22, bright: false); // echo
    }
  }
  return _normalise(buf);
}

void _ping(
  Float64List buf,
  double start,
  double f, {
  required double gain,
  required bool bright,
}) {
  const double length = 0.9;
  final int n = (length * sampleRate).round();
  final int s0 = (start * sampleRate).round();
  double phase = 0;
  for (int i = 0; i < n; i++) {
    final double t = i / sampleRate;
    // A sonar ping settles slightly in pitch right after the strike.
    final double fi = f * (1 + 0.012 * math.exp(-t / 0.04));
    phase += 2 * math.pi * fi / sampleRate;
    final double attack = math.min(1, t / 0.004);
    final double env = attack * math.exp(-t / 0.16);
    double v = math.sin(phase);
    if (bright) {
      v += 0.32 * math.sin(2 * phase) * math.exp(-t / 0.08);
      v += 0.10 * math.sin(3.01 * phase) * math.exp(-t / 0.05);
    }
    buf[(s0 + i) % buf.length] += gain * env * v;
  }
}

// --------------------------------------------------------------------- siren --

/// One slow wail (2.4 s up and down), then eight fast yelps.
///
/// The pitch always averages 925 Hz over each section and each section is a
/// whole number of sweeps, so the loop holds a whole number of cycles and
/// joins without a click.
Float64List siren() {
  const double wail = 2.4;
  const double yelp = 0.3;
  const double loop = wail * 2; // wail + 8 yelps
  const double lo = 650, hi = 1200;
  final int n = (loop * sampleRate).round();
  final Float64List buf = Float64List(n);
  double phase = 0;
  for (int i = 0; i < n; i++) {
    final double t = i / sampleRate;
    final double period = t < wail ? wail : yelp;
    final double local = t < wail ? t : t - wail;
    final double sweep = 0.5 - 0.5 * math.cos(2 * math.pi * local / period);
    final double f = lo + (hi - lo) * sweep;
    phase += 2 * math.pi * f / sampleRate;
    // A rounded, horn-like spectrum: strong but not a raw square wave.
    buf[i] = math.sin(phase) +
        0.45 * math.sin(2 * phase) +
        0.25 * math.sin(3 * phase) +
        0.12 * math.sin(4 * phase) +
        0.06 * math.sin(5 * phase);
  }
  return _normalise(buf, peak: 0.80);
}

// --------------------------------------------------------------------- chime --

/// A bell arpeggio rising through a G major chord, twice per loop.
Float64List chime() {
  const double loop = 4.0;
  final Float64List buf = Float64List((loop * sampleRate).round());
  const List<double> notes = <double>[783.99, 987.77, 1174.66, 1567.98];
  for (final double phrase in <double>[0, 2.0]) {
    for (int i = 0; i < notes.length; i++) {
      _bell(buf, phrase + i * 0.22, notes[i], gain: i == 3 ? 1.0 : 0.85);
    }
  }
  return _normalise(buf);
}

void _bell(Float64List buf, double start, double f, {required double gain}) {
  // Partial ratios of a struck metal bar/bell; higher partials die faster,
  // which is what makes it read as a bell rather than an organ.
  const List<(double ratio, double amp, double tau)> partials =
      <(double, double, double)>[
    (1.0, 1.0, 1.5),
    (2.0, 0.38, 0.75),
    (2.76, 0.28, 0.42),
    (5.40, 0.12, 0.18),
    (8.93, 0.05, 0.09),
  ];
  const double length = 3.0;
  final int n = (length * sampleRate).round();
  final int s0 = (start * sampleRate).round();
  for (int i = 0; i < n; i++) {
    final double t = i / sampleRate;
    final double attack = math.min(1, t / 0.002);
    double v = 0;
    for (final (double r, double a, double tau) in partials) {
      v += a * math.exp(-t / tau) * math.sin(2 * math.pi * f * r * t);
    }
    buf[(s0 + i) % buf.length] += gain * attack * v;
  }
}

// ------------------------------------------------------------------ plumbing --

Float64List _normalise(Float64List buf, {double peak = 0.89}) {
  double max = 0;
  for (final double v in buf) {
    max = math.max(max, v.abs());
  }
  if (max == 0) return buf;
  final double k = peak / max;
  for (int i = 0; i < buf.length; i++) {
    buf[i] *= k;
  }
  return buf;
}

void _write(String path, Float64List samples) {
  final int dataBytes = samples.length * 2;
  final ByteData b = ByteData(44 + dataBytes);
  void ascii(int at, String s) {
    for (int i = 0; i < s.length; i++) {
      b.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  b.setUint32(4, 36 + dataBytes, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  b.setUint32(16, 16, Endian.little); // PCM chunk size
  b.setUint16(20, 1, Endian.little); // PCM
  b.setUint16(22, 1, Endian.little); // mono
  b.setUint32(24, sampleRate, Endian.little);
  b.setUint32(28, sampleRate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  b.setUint32(40, dataBytes, Endian.little);
  for (int i = 0; i < samples.length; i++) {
    final int v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    b.setInt16(44 + i * 2, v, Endian.little);
  }
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(b.buffer.asUint8List());
  stdout.writeln(
    '$path: ${(samples.length / sampleRate).toStringAsFixed(2)} s, '
    '${(44 + dataBytes) ~/ 1024} KB',
  );
}
