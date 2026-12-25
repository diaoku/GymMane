import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'look.dart';

class AppTheme {
  AppTheme._();

  static String _family = 'Nunito';

  /// The Persian font: a font installed on the server (see CustomFont) or the bundled Vazirmatn.
  static String persian = 'Vazirmatn';

  /// Glyphs missing from the main font come from these, so Persian text never renders empty.
  static List<String> get fallback => [persian, 'Vazirmatn', 'Nunito'];

  static String get disp => _family;
  static String get sans => _family;
  static String get round => _family;

  /// Persian, Arabic and Urdu use the Persian font for everything; other languages keep Nunito.
  static void useLanguage(String code) {
    _joined = const {'fa', 'ar', 'ur'}.contains(code.split(RegExp('[-_]')).first);
    _family = _joined ? persian : 'Nunito';
  }

  static bool _joined = false;

  /// Extra letter spacing tears joined scripts apart, so they never get any. Zero and not null: null
  /// would inherit the spacing Material gives its default text style.
  static double? _spacing(double? v) => _joined ? 0 : v;

  /// Order comes from size, space and colour, not from heavy type. Callers may still ask for 700 to
  /// 900; only titles and numbers of 26 and up stay slightly stronger.
  static FontWeight weightFor(double size, FontWeight asked) {
    if (asked.value >= 700) return size >= 26 ? FontWeight.w600 : FontWeight.w500;
    return asked.value > 500 ? FontWeight.w500 : asked;
  }

  static ThemeData get dark => _build(Brightness.dark, GymColors.dark);
  static ThemeData get amoled => _build(Brightness.dark, GymColors.amoled);
  static ThemeData get light => _build(Brightness.light, GymColors.light);

  static ThemeData _build(Brightness brightness, GymColors gc) {
    final base = ThemeData(brightness: brightness, useMaterial3: true, fontFamily: sans);
    return base.copyWith(
      scaffoldBackgroundColor: gc.bg,
      colorScheme: base.colorScheme.copyWith(
        surface: gc.bgRaised,
        surfaceContainerLowest: gc.bg,
        surfaceContainerLow: gc.bgRaised,
        surfaceContainer: gc.bgRaised,
        surfaceContainerHigh: gc.bgRaised2,
        surfaceContainerHighest: gc.bgRaised2,
        surfaceTint: Colors.transparent,
        primary: gc.accent,
        onPrimary: gc.onEmber,
        primaryContainer: gc.solidAccentSoft,
        onPrimaryContainer: gc.text,
        secondary: gc.accent,
        onSecondary: gc.onEmber,
        secondaryContainer: gc.solidAccentSoft,
        onSecondaryContainer: gc.text,
        tertiary: gc.info,
        onTertiary: gc.onEmber,
        onSurface: gc.text,
        onSurfaceVariant: gc.textSecondary,
        outline: gc.textTertiary,
        outlineVariant: gc.border,
        error: gc.danger,
        onError: gc.onEmber,
      ),
      textTheme: base.textTheme.apply(
        fontFamily: sans,
        fontFamilyFallback: fallback,
        bodyColor: gc.text,
        displayColor: gc.text,
      ),
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      dividerColor: gc.border,
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateColor.resolveWith(
            (s) => s.contains(WidgetState.selected) ? gc.onPrimary : gc.textSecondary),
        trackColor: WidgetStateColor.resolveWith(
            (s) => s.contains(WidgetState.selected) ? gc.buttonMain : gc.bgRaised2),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: gc.accent,
        inactiveTrackColor: gc.progressTrack,
        thumbColor: gc.accent,
        activeTickMarkColor: Colors.transparent,
        inactiveTickMarkColor: Colors.transparent,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: gc.buttonSecond,
        selectedColor: gc.buttonMain,
        showCheckmark: false,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        labelStyle: f(14.5, weight: FontWeight.w400, color: gc.pillText),
        secondaryLabelStyle: f(14.5, weight: FontWeight.w400, color: gc.onPrimary),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: gc.bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        hourMinuteShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        hourMinuteColor: WidgetStateColor.resolveWith(
            (s) => s.contains(WidgetState.selected) ? gc.accentSoft : gc.bgRaised2),
        hourMinuteTextColor: WidgetStateColor.resolveWith(
            (s) => s.contains(WidgetState.selected) ? gc.accent : gc.text),
        dayPeriodColor: WidgetStateColor.resolveWith(
            (s) => s.contains(WidgetState.selected) ? gc.accentSoft : Colors.transparent),
        dayPeriodTextColor: WidgetStateColor.resolveWith(
            (s) => s.contains(WidgetState.selected) ? gc.accent : gc.textSecondary),
        dayPeriodBorderSide: BorderSide(color: gc.border),
        helpTextStyle: f(12, weight: FontWeight.w500, letterSpacing: 1.2, color: gc.textSecondary),
        entryModeIconColor: gc.textSecondary,
        cancelButtonStyle: TextButton.styleFrom(foregroundColor: gc.textSecondary),
        confirmButtonStyle: TextButton.styleFrom(foregroundColor: gc.accent),
      ),
      extensions: [gc],
    );
  }

  static TextStyle d(
    double size, {
    FontWeight weight = FontWeight.w700,
    Color? color,
    double? letterSpacing,
    double height = 1.0,
  }) =>
      TextStyle(
        fontFamily: disp,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: weightFor(size, weight),
        color: color,
        letterSpacing: _spacing(letterSpacing),
        height: height,
      );

  static TextStyle f(
    double size, {
    FontWeight weight = FontWeight.w700,
    Color? color,
    double? letterSpacing,
    double height = 1.15,
  }) =>
      TextStyle(
        fontFamily: round,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: weightFor(size, weight),
        color: color,
        letterSpacing: _spacing(letterSpacing),
        height: height,
      );

  static TextStyle s(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? letterSpacing,
    double height = 1.35,
  }) =>
      TextStyle(
        fontFamily: sans,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: weightFor(size, weight),
        color: color,
        letterSpacing: _spacing(letterSpacing),
        height: height,
      );
}
