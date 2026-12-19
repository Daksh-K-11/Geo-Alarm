import 'package:flutter/material.dart';

/// "Survey": the Geo Alarm design language.
///
/// A field-instrument / topographic-map aesthetic instead of stock Material:
/// paper and ink by day, graphite by night, one vermilion *signal* colour for
/// anything that rings or needs action, and one *live* colour for things that
/// are actively being watched. Typography pairs a condensed wayfinding face (places, headlines,
/// big numbers; the lettering of station and road signs) with a monospaced
/// instrument face (readouts, labels).
@immutable
class Survey extends ThemeExtension<Survey> {
  const Survey({
    required this.ground,
    required this.surface,
    required this.raised,
    required this.ink,
    required this.inkMuted,
    required this.inkFaint,
    required this.hairline,
    required this.contour,
    required this.signal,
    required this.onSignal,
    required this.live,
    required this.onLive,
    required this.caution,
    required this.isDark,
  });

  /// Page background.
  final Color ground;

  /// Panels and cards.
  final Color surface;

  /// Inputs, tracks and inset elements.
  final Color raised;

  final Color ink;
  final Color inkMuted;
  final Color inkFaint;

  /// 1 px borders and dividers.
  final Color hairline;

  /// Topographic lines in the animated backdrop.
  final Color contour;

  /// Vermilion: ringing, primary actions, problems that need fixing.
  final Color signal;
  final Color onSignal;

  /// Being watched right now.
  final Color live;
  final Color onLive;

  /// Waiting (outside schedule, snoozed).
  final Color caution;

  final bool isDark;

  static const Survey paper = Survey(
    ground: Color(0xFFEEEAE0),
    surface: Color(0xFFF8F5EE),
    raised: Color(0xFFE5E0D3),
    ink: Color(0xFF171A18),
    inkMuted: Color(0xFF5C615C),
    inkFaint: Color(0xFF979A91),
    hairline: Color(0xFFD8D2C3),
    contour: Color(0xFFCFC7B3),
    signal: Color(0xFFE0451A),
    onSignal: Color(0xFFFFF8F3),
    live: Color(0xFF4C7A1C),
    onLive: Color(0xFFF4FAEC),
    caution: Color(0xFFAD7419),
    isDark: false,
  );

  static const Survey night = Survey(
    ground: Color(0xFF0B0E0D),
    surface: Color(0xFF131816),
    raised: Color(0xFF1C2220),
    ink: Color(0xFFECEEE7),
    inkMuted: Color(0xFF9BA39E),
    inkFaint: Color(0xFF5F6964),
    hairline: Color(0xFF242C29),
    contour: Color(0xFF1E2925),
    signal: Color(0xFFFF5B2D),
    onSignal: Color(0xFF1A0A04),
    live: Color(0xFFC5EF52),
    onLive: Color(0xFF111708),
    caution: Color(0xFFF0B54A),
    isDark: true,
  );

  static Survey of(BuildContext context) =>
      Theme.of(context).extension<Survey>() ?? paper;

  // ---------------------------------------------------------------- type ----

  static const String displayFamily = 'BigShouldersDisplay';
  static const String sansFamily = 'InstrumentSans';
  static const String monoFamily = 'JetBrainsMono';

  /// Condensed display face for places, headlines and big numbers.
  ///
  /// [size] is the nominal size; the face is condensed, so it is set ~10 %
  /// larger to carry the same visual weight. It has no italic: emphasis is
  /// carried by colour, never by a synthesised slant.
  TextStyle display(double size, {Color? color}) => TextStyle(
        fontFamily: displayFamily,
        fontSize: size * 1.1,
        fontWeight: FontWeight.w700,
        height: 1.0,
        letterSpacing: size >= 32 ? -0.3 : 0,
        color: color ?? ink,
      );

  /// Monospaced instrument readout. Labels are upper-case and tracked out.
  TextStyle mono(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w500,
    double tracking = 1.2,
  }) =>
      TextStyle(
        fontFamily: monoFamily,
        fontSize: size,
        fontWeight: weight,
        letterSpacing: tracking,
        height: 1.2,
        color: color ?? inkMuted,
      );

  /// UI sans.
  TextStyle sans(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color? color,
    double height = 1.3,
  }) =>
      TextStyle(
        fontFamily: sansFamily,
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: -0.1,
        color: color ?? ink,
      );

  // -------------------------------------------------------------- motion ----

  static const Duration quick = Duration(milliseconds: 180);
  static const Duration medium = Duration(milliseconds: 320);
  static const Duration slow = Duration(milliseconds: 560);

  /// Decelerating curve used for nearly everything that moves into place.
  static const Curve settle = Curves.easeOutCubic;

  /// Slight overshoot for tactile controls (switch thumbs, selections).
  static const Curve snap = Curves.easeOutBack;

  @override
  Survey copyWith({
    Color? ground,
    Color? surface,
    Color? raised,
    Color? ink,
    Color? inkMuted,
    Color? inkFaint,
    Color? hairline,
    Color? contour,
    Color? signal,
    Color? onSignal,
    Color? live,
    Color? onLive,
    Color? caution,
    bool? isDark,
  }) =>
      Survey(
        ground: ground ?? this.ground,
        surface: surface ?? this.surface,
        raised: raised ?? this.raised,
        ink: ink ?? this.ink,
        inkMuted: inkMuted ?? this.inkMuted,
        inkFaint: inkFaint ?? this.inkFaint,
        hairline: hairline ?? this.hairline,
        contour: contour ?? this.contour,
        signal: signal ?? this.signal,
        onSignal: onSignal ?? this.onSignal,
        live: live ?? this.live,
        onLive: onLive ?? this.onLive,
        caution: caution ?? this.caution,
        isDark: isDark ?? this.isDark,
      );

  @override
  Survey lerp(ThemeExtension<Survey>? other, double t) {
    if (other is! Survey) return this;
    return Survey(
      ground: Color.lerp(ground, other.ground, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      inkFaint: Color.lerp(inkFaint, other.inkFaint, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      contour: Color.lerp(contour, other.contour, t)!,
      signal: Color.lerp(signal, other.signal, t)!,
      onSignal: Color.lerp(onSignal, other.onSignal, t)!,
      live: Color.lerp(live, other.live, t)!,
      onLive: Color.lerp(onLive, other.onLive, t)!,
      caution: Color.lerp(caution, other.caution, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}
