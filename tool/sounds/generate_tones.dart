// Synthesises the bundled alarm tones.
//
//   dart run tool/sounds/generate_tones.dart
//
// Written from scratch (additive synthesis), so the app owns them outright:
// no samples, no third-party recordings, no licence to track.
//
// Made for a phone's speaker, which plays little below 400 Hz and is at its
// loudest between 1 and 4 kHz: every tone has its body there. [_finish] takes
// out what the speaker cannot play and evens out the peaks, so a tone is
// louder and cleaner at the same volume.
//
// Every tone is rendered into a circular buffer exactly one loop long, so
// note tails wrap around to the start and the file loops seamlessly (the
// alarm plays it on repeat).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const int sampleRate = 48000;

void main(List<String> args) {
  final String out = args.isEmpty ? 'assets/sounds' : args.first;
  _write('$out/classic.wav', classic());
  _write('$out/radar.wav', radar());
  _write('$out/siren.wav', siren());
  _write('$out/chime.wav', chime());
  _write('$out/marimba.wav', marimba());
  _write('$out/daybreak.wav', daybreak());
}

// ------------------------------------------------------------------- classic --

/// The bedside alarm clock: four quick beeps and a rest. Two pitches a fifth
/// apart, because a single high one is what older ears hear worst.
Float64List classic() {
  final Float64List buf = Float64List(2 * sampleRate);
  for (final double group in <double>[0, 1.0]) {
    for (int i = 0; i < 4; i++) {
      _beep(buf, group + i * 0.14, 0.095);
    }
  }
  // Nothing low in it and no tail: the low cut would only cost loudness.
  return _normalise(buf, peak: 0.94);
}

void _beep(Float64List buf, double start, double length) {
  final int n = (length * sampleRate).round();
  final int s0 = (start * sampleRate).round();
  for (int i = 0; i < n; i++) {
    final double t = i / sampleRate;
    // Rounded edges of 5 ms, so that it beeps and does not click.
    final double e = (math.min(t, length - t) / 0.005).clamp(0, 1).toDouble();
    final double env = 0.5 - 0.5 * math.cos(math.pi * e);
    double v = 0;
    for (final (double f, double a) in <(double, double)>[
      (1046.5, 1.0), // C6
      (1568.0, 0.55), // G6
      (3139.5, 0.24),
      (5232.5, 0.08),
    ]) {
      v += a * math.sin(2 * math.pi * f * t);
    }
    buf[(s0 + i) % buf.length] += env * v;
  }
}

// --------------------------------------------------------------------- radar --

/// Sonar pings: three on one pitch and an answering higher one, each with a
/// soft echo, then the phrase again.
Float64List radar() {
  final Float64List buf = Float64List((3.2 * sampleRate).round());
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
      _ping(buf, phrase + at + 0.15, f, gain: 0.16, bright: false);
    }
  }
  return _finish(buf, drive: 2.6);
}

void _ping(
  Float64List buf,
  double start,
  double f, {
  required double gain,
  required bool bright,
}) {
  final int n = (0.9 * sampleRate).round();
  final int s0 = (start * sampleRate).round();
  double phase = 0;
  for (int i = 0; i < n; i++) {
    final double t = i / sampleRate;
    // A sonar ping settles slightly in pitch right after the strike.
    final double fi = f * (1 + 0.010 * math.exp(-t / 0.03));
    phase += 2 * math.pi * fi / sampleRate;
    double v = math.sin(phase);
    if (bright) {
      v += 0.40 * math.sin(2 * phase) * math.exp(-t / 0.09);
      v += 0.16 * math.sin(3 * phase) * math.exp(-t / 0.05);
    }
    buf[(s0 + i) % buf.length] +=
        gain * _attack(t, 0.003) * math.exp(-t / 0.17) * v;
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
  return _normalise(buf, peak: 0.94);
}

// --------------------------------------------------------------------- chime --

/// A bell arpeggio rising through a G major chord, twice per loop.
Float64List chime() {
  final Float64List buf = Float64List(4 * sampleRate);
  const List<double> notes = <double>[783.99, 987.77, 1174.66, 1567.98];
  for (final double phrase in <double>[0, 2.0]) {
    for (int i = 0; i < notes.length; i++) {
      _strike(
        buf,
        phrase + i * 0.22,
        notes[i],
        gain: i == 3 ? 1.0 : 0.85,
        // A tuned bell: whole-number partials ring pure, the two odd ones
        // are gone in a moment and only make the strike.
        partials: const <(double, double, double)>[
          (1.0, 1.0, 0.95),
          (2.0, 0.42, 0.60),
          (3.0, 0.20, 0.34),
          (4.0, 0.10, 0.20),
          (5.43, 0.10, 0.06),
          (8.93, 0.05, 0.03),
        ],
      );
    }
  }
  return _finish(buf, drive: 2.4);
}

// ------------------------------------------------------------------- marimba --

/// Wooden bars, a light tune that keeps walking: friendly, hard to ignore.
Float64List marimba() {
  const double beat = 0.2;
  final Float64List buf = Float64List((16 * beat * sampleRate).round());
  // C major pentatonic, eighth notes; 0 is a rest.
  const List<double> tune = <double>[
    783.99, 0, 1046.50, 1318.51, 0, 1046.50, 1567.98, 0, //
    1318.51, 0, 1174.66, 1046.50, 0, 880.00, 1046.50, 0,
  ];
  for (int i = 0; i < tune.length; i++) {
    if (tune[i] == 0) continue;
    _strike(
      buf,
      i * beat,
      tune[i],
      gain: i % 8 == 0 ? 1.0 : 0.85,
      // A marimba bar is cut so that its second partial is two octaves up.
      partials: const <(double, double, double)>[
        (1.0, 1.0, 0.26),
        (4.0, 0.30, 0.08),
        (9.2, 0.08, 0.025),
      ],
    );
  }
  return _finish(buf, drive: 2.4);
}

// ------------------------------------------------------------------ daybreak --

/// The gentlest: soft notes that swell and overlap, without a hard edge.
Float64List daybreak() {
  final Float64List buf = Float64List(8 * sampleRate);
  for (final (double at, double f, double gain) in <(double, double, double)>[
    (0.0, 587.33, 1.0), // D5
    (1.0, 739.99, 0.9), // F#5
    (2.0, 880.00, 0.9), // A5
    (3.0, 1174.66, 0.8), // D6
    (4.0, 659.26, 1.0), // E5
    (5.0, 880.00, 0.9), // A5
    (6.0, 987.77, 0.9), // B5
    (7.0, 1318.51, 0.8), // E6
  ]) {
    _strike(
      buf,
      at,
      f,
      gain: gain,
      attack: 0.09,
      partials: const <(double, double, double)>[
        (1.0, 1.0, 0.80),
        (2.0, 0.45, 0.60),
        (3.0, 0.16, 0.40),
        (4.0, 0.06, 0.25),
      ],
    );
  }
  return _finish(buf, drive: 2);
}

// ------------------------------------------------------------------ plumbing --

/// A struck note: (ratio, loudness, seconds to fade) for each partial.
void _strike(
  Float64List buf,
  double start,
  double f, {
  required double gain,
  required List<(double, double, double)> partials,
  double attack = 0.002,
}) {
  final int n = math.min(3 * sampleRate, buf.length);
  final int s0 = (start * sampleRate).round();
  for (int i = 0; i < n; i++) {
    final double t = i / sampleRate;
    double v = 0;
    for (final (double r, double a, double tau) in partials) {
      if (f * r > sampleRate * 0.42) continue;
      v += a * math.exp(-t / tau) * math.sin(2 * math.pi * f * r * t);
    }
    // Quiet by now, but not silent: end on zero.
    final double end = ((n - i) / (0.2 * sampleRate)).clamp(0, 1).toDouble();
    buf[(s0 + i) % buf.length] += gain * _attack(t, attack) * end * v;
  }
}

/// 0 to 1 over [seconds], without a corner.
double _attack(double t, double seconds) =>
    t >= seconds ? 1 : 0.5 - 0.5 * math.cos(math.pi * t / seconds);

/// Low cut, even loudness, full scale. Works on the loop as a circle, so the
/// seam stays inaudible.
Float64List _finish(Float64List buf, {required double drive}) {
  final int n = buf.length;
  // Second-order high-pass at 280 Hz; the first round only settles it.
  final double w = 2 * math.pi * 280 / sampleRate;
  final double alpha = math.sin(w) / math.sqrt2;
  final double c = math.cos(w), a0 = 1 + alpha;
  final double b0 = (1 + c) / 2 / a0, b1 = -(1 + c) / a0;
  final double a1 = -2 * c / a0, a2 = (1 - alpha) / a0;
  double x1 = 0, x2 = 0, y1 = 0, y2 = 0;
  final Float64List y = Float64List(n);
  for (int i = 0; i < 2 * n; i++) {
    final double x = buf[i % n];
    final double v = b0 * x + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2;
    x2 = x1;
    x1 = x;
    y2 = y1;
    y1 = v;
    y[i % n] = v;
  }
  _normalise(y, peak: 1);
  // Quiet moments are lifted, peaks stay: louder, and the wave itself keeps
  // its shape. The gain looks 5 ms ahead, so no beep starts with a jump.
  final int reach = (0.005 * sampleRate).round();
  final Float64List peak = Float64List(n);
  for (int i = 0; i < n; i++) {
    for (int k = -reach; k <= reach; k++) {
      peak[i] = math.max(peak[i], y[(i + k + n) % n].abs());
    }
  }
  double sum = 0;
  for (int k = -reach; k <= reach; k++) {
    sum += peak[(k + n) % n];
  }
  final Float64List out = Float64List(n);
  for (int i = 0; i < n; i++) {
    final double level = sum / (2 * reach + 1);
    out[i] = y[i] * drive / (1 + (drive - 1) * level);
    sum += peak[(i + reach + 1) % n] - peak[(i - reach + n) % n];
  }
  return _normalise(out, peak: 0.94);
}

Float64List _normalise(Float64List buf, {required double peak}) {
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
