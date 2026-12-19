import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'survey.dart';

/// Maps the [Survey] palette onto Material so that framework widgets we still
/// use (dialogs, date/time pickers, snack bars, text selection) match the
/// custom components.
class AppTheme {
  const AppTheme._();

  static ThemeData light() => _build(Survey.paper);
  static ThemeData dark() => _build(Survey.night);

  static ThemeData _build(Survey s) {
    final Brightness brightness = s.isDark ? Brightness.dark : Brightness.light;

    final ColorScheme scheme = ColorScheme(
      brightness: brightness,
      primary: s.signal,
      onPrimary: s.onSignal,
      primaryContainer: Color.alphaBlend(
        s.signal.withValues(alpha: 0.16),
        s.surface,
      ),
      onPrimaryContainer: s.ink,
      secondary: s.live,
      onSecondary: s.onLive,
      tertiary: s.caution,
      onTertiary: s.ground,
      error: s.signal,
      onError: s.onSignal,
      errorContainer: Color.alphaBlend(
        s.signal.withValues(alpha: 0.14),
        s.surface,
      ),
      onErrorContainer: s.ink,
      surface: s.surface,
      onSurface: s.ink,
      onSurfaceVariant: s.inkMuted,
      surfaceContainerLowest: s.ground,
      surfaceContainerLow: s.surface,
      surfaceContainer: s.surface,
      surfaceContainerHigh: s.raised,
      surfaceContainerHighest: s.raised,
      outline: s.inkFaint,
      outlineVariant: s.hairline,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: s.ink,
      onInverseSurface: s.ground,
      inversePrimary: s.signal,
      surfaceTint: Colors.transparent,
    );

    final TextTheme base = (s.isDark
            ? Typography.material2021().white
            : Typography.material2021().black)
        .apply(
      fontFamily: Survey.sansFamily,
      bodyColor: s.ink,
      displayColor: s.ink,
    );

    final TextTheme text = base.copyWith(
      displayLarge: s.display(64),
      displayMedium: s.display(52),
      displaySmall: s.display(42),
      headlineLarge: s.display(36),
      headlineMedium: s.display(30),
      headlineSmall: s.display(26),
      titleLarge: s.sans(20, weight: FontWeight.w600),
      titleMedium: s.sans(16, weight: FontWeight.w600),
      titleSmall: s.sans(14, weight: FontWeight.w600),
      bodyLarge: s.sans(16, weight: FontWeight.w400, height: 1.45),
      bodyMedium: s.sans(14, weight: FontWeight.w400, height: 1.45),
      bodySmall: s.sans(12.5, weight: FontWeight.w400, color: s.inkMuted),
      labelLarge: s.sans(15, weight: FontWeight.w600),
      labelMedium: s.mono(11.5),
      labelSmall: s.mono(10.5),
    );

    final RoundedRectangleBorder panel = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
      side: BorderSide(color: s.hairline),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      extensions: <ThemeExtension<dynamic>>[s],
      fontFamily: Survey.sansFamily,
      textTheme: text,
      scaffoldBackgroundColor: s.ground,
      canvasColor: s.ground,
      splashFactory: InkSparkle.splashFactory,
      highlightColor: Colors.transparent,
      splashColor: s.ink.withValues(alpha: 0.06),
      dividerColor: s.hairline,
      visualDensity: VisualDensity.standard,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          // Android-only app. Predictive back follows the system gesture.
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: s.ink,
        titleTextStyle: s.sans(17, weight: FontWeight.w600),
        systemOverlayStyle: _overlay(s),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: s.signal,
        selectionColor: s.signal.withValues(alpha: 0.25),
        selectionHandleColor: s.signal,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: s.raised,
        hintStyle: s.sans(15, weight: FontWeight.w400, color: s.inkFaint),
        labelStyle: s.mono(11.5),
        floatingLabelStyle: s.mono(11.5, color: s.signal),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: s.signal, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: s.signal,
          foregroundColor: s.onSignal,
          minimumSize: const Size(64, 52),
          shape: const StadiumBorder(),
          textStyle: s.sans(15, weight: FontWeight.w600),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: s.ink,
          minimumSize: const Size(64, 52),
          shape: const StadiumBorder(),
          side: BorderSide(color: s.hairline, width: 1.2),
          textStyle: s.sans(15, weight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: s.ink,
          shape: const StadiumBorder(),
          textStyle: s.sans(15, weight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: s.ink),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: s.surface,
        surfaceTintColor: Colors.transparent,
        shape: panel,
        titleTextStyle: s.display(28),
        contentTextStyle:
            s.sans(15, weight: FontWeight.w400, color: s.inkMuted),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: s.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: s.surface,
        showDragHandle: true,
        dragHandleColor: s.inkFaint,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: s.ink,
        contentTextStyle: s.sans(14, color: s.ground),
        actionTextColor: s.isDark ? s.signal : const Color(0xFFFF8A63),
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: s.signal,
        linearTrackColor: s.raised,
        circularTrackColor: Colors.transparent,
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: s.surface,
        shape: panel,
        hourMinuteColor: s.raised,
        hourMinuteTextColor: s.ink,
        hourMinuteTextStyle: s.display(52),
        dialBackgroundColor: s.raised,
        dialHandColor: s.signal,
        dialTextColor: WidgetStateColor.resolveWith(
          (Set<WidgetState> states) =>
              states.contains(WidgetState.selected) ? s.onSignal : s.ink,
        ),
        dayPeriodColor: s.raised,
        dayPeriodTextColor: s.ink,
        entryModeIconColor: s.inkMuted,
        helpTextStyle: s.mono(11.5),
        confirmButtonStyle: TextButton.styleFrom(foregroundColor: s.signal),
        cancelButtonStyle: TextButton.styleFrom(foregroundColor: s.inkMuted),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: s.surface,
        surfaceTintColor: Colors.transparent,
        shape: panel,
        headerBackgroundColor: s.surface,
        headerForegroundColor: s.ink,
        headerHeadlineStyle: s.display(34),
        headerHelpStyle: s.mono(11.5),
        weekdayStyle: s.mono(11, color: s.inkFaint),
        dayStyle: s.sans(14),
        todayBorder: BorderSide(color: s.signal),
        todayForegroundColor: WidgetStateColor.resolveWith(
          (Set<WidgetState> states) =>
              states.contains(WidgetState.selected) ? s.onSignal : s.signal,
        ),
        dayBackgroundColor: WidgetStateColor.resolveWith(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? s.signal
              : Colors.transparent,
        ),
        dayForegroundColor: WidgetStateColor.resolveWith(
          (Set<WidgetState> states) {
            if (states.contains(WidgetState.selected)) return s.onSignal;
            if (states.contains(WidgetState.disabled)) return s.inkFaint;
            return s.ink;
          },
        ),
        confirmButtonStyle: TextButton.styleFrom(foregroundColor: s.signal),
        cancelButtonStyle: TextButton.styleFrom(foregroundColor: s.inkMuted),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: s.ink,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: s.mono(11, color: s.ground),
      ),
    );
  }

  static SystemUiOverlayStyle _overlay(Survey s) => SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: s.isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: s.isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness:
            s.isDark ? Brightness.light : Brightness.dark,
      );

  /// The status/navigation bar style for a given palette; screens without an
  /// AppBar apply it through an [AnnotatedRegion].
  static SystemUiOverlayStyle overlayFor(Survey s) => _overlay(s);
}
