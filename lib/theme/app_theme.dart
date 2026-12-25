import 'package:flutter/material.dart';

import 'app_colors.dart';

class AppTheme {
  AppTheme._();

  static String _family = 'Nunito';

  /// The Persian font: a font installed on the server (see CustomFont) or the bundled Vazirmatn.
  static String persian = 'Vazirmatn';

  /// The font of the Persian app, which draws Latin digits and '%' as Persian ones: the bundled copy of Vazirmatn, or
  /// the server's font with its digits remapped.
  static const digits = 'VazirmatnFa';
  static String persianNumerals = digits;
  static bool _numerals = false;

  /// Glyphs missing from the main font come from these, so Persian text never renders empty.
  static List<String> get fallback => [persian, 'Vazirmatn', 'Nunito'];

  /// The first family of every style: like [sans], and in Persian with Persian digits. Always give [fallback] with it.
  static String get lead => _numerals ? persianNumerals : _family;

  /// For technical text that keeps its Latin digits in Persian: addresses, keys, codes, versions and file names.
  static TextStyle latin(TextStyle style) =>
      _numerals ? style.copyWith(fontFamily: 'Nunito', fontFamilyFallback: [persian, 'Vazirmatn']) : style;

  /// For styles built on another font, which has no Persian letters or digits: in Persian they use the app's font.
  static TextStyle local(TextStyle style, {FontWeight? weight}) =>
      _numerals ? style.copyWith(fontFamily: lead, fontFamilyFallback: fallback, fontWeight: weight) : style;

  static String get disp => _family;
  static String get sans => _family;
  static String get round => _family;

  /// Persian, Arabic and Urdu use the Persian font for everything; other languages keep Nunito.
  static void useLanguage(String code) {
    _numerals = code == 'fa';
    _family = const {'fa', 'ar', 'ur'}.contains(code.split(RegExp('[-_]')).first) ? persian : 'Nunito';
  }

  static ThemeData get dark => _build(Brightness.dark, GymColors.dark);
  static ThemeData get amoled => _build(Brightness.dark, GymColors.amoled);
  static ThemeData get light => _build(Brightness.light, GymColors.light);

  static ThemeData _build(Brightness brightness, GymColors gc) {
    final base = ThemeData(brightness: brightness, useMaterial3: true, fontFamily: lead, fontFamilyFallback: fallback);
    return base.copyWith(
      scaffoldBackgroundColor: gc.bg,
      colorScheme: base.colorScheme.copyWith(
        surface: gc.bgRaised,
        primary: gc.accent,
        onPrimary: gc.onEmber,
        onSurface: gc.text,
        error: const Color(0xFFE5563B),
      ),
      textTheme: base.textTheme.apply(
        fontFamily: lead,
        fontFamilyFallback: fallback,
        bodyColor: gc.text,
        displayColor: gc.text,
      ),
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      dividerColor: gc.border,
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
        helpTextStyle: TextStyle(
            fontFamily: lead,
            fontFamilyFallback: fallback,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            color: gc.textSecondary),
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
        fontFamily: lead,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: letterSpacing,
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
        fontFamily: lead,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: letterSpacing,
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
        fontFamily: lead,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: letterSpacing,
        height: height,
      );
}
