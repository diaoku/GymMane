import 'package:flutter/material.dart';

@immutable
class GymColors extends ThemeExtension<GymColors> {
  const GymColors({
    required this.pageBg,
    required this.bg,
    required this.bgRaised,
    required this.bgRaised2,
    required this.border,
    required this.navBg,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.ember,
    required this.emberDeep,
    required this.onEmber,
    required this.emberSoft,
    required this.emberShadow,
    required this.accent,
    required this.accentSoft,
    required this.brass,
    required this.sage,
    required this.sageSoft,
    required this.mutedFill,
    required this.heatEmpty,
    required this.info,
    required this.warn,
    required this.danger,
  });

  final Color pageBg;
  final Color bg;
  final Color bgRaised;
  final Color bgRaised2;
  final Color border;
  final Color navBg;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color ember;
  final Color emberDeep;
  final Color onEmber;
  final Color emberSoft;
  final Color emberShadow;
  final Color accent;
  final Color accentSoft;
  final Color brass;
  final Color sage;
  final Color sageSoft;
  final Color mutedFill;
  final Color heatEmpty;
  final Color info;
  final Color warn;
  final Color danger;

  static const dark = GymColors(
    pageBg: Color(0xFF030509),
    bg: Color(0xFF030509),
    bgRaised: Color(0xFF1A1D25),
    bgRaised2: Color(0xFF2A303B),
    border: Color(0xFF2E3542),
    navBg: Color(0xFA0A0D13),
    text: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFA9B3C3),
    textTertiary: Color(0xFF9DA7B7),
    ember: Color(0xFFFFFFFF),
    emberDeep: Color(0xFFD3DBE6),
    onEmber: Color(0xFF070A10),
    emberSoft: Color(0x1AFFFFFF),
    emberShadow: Color(0x80000000),
    accent: Color(0xFF5BB8FF),
    accentSoft: Color(0x2B0A84FF),
    brass: Color(0xFFF2C14E),
    sage: Color(0xFF3FC581),
    sageSoft: Color(0x293FC581),
    mutedFill: Color(0xFF262B36),
    heatEmpty: Color(0xFF1E232C),
    info: Color(0xFF62D3F5),
    warn: Color(0xFFFF9F45),
    danger: Color(0xFFFF877E),
  );

  static const amoled = GymColors(
    pageBg: Color(0xFF000000),
    bg: Color(0xFF000000),
    bgRaised: Color(0xFF111419),
    bgRaised2: Color(0xFF1F242D),
    border: Color(0xFF262C37),
    navBg: Color(0xFA000000),
    text: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFA9B3C3),
    textTertiary: Color(0xFF9DA7B7),
    ember: Color(0xFFFFFFFF),
    emberDeep: Color(0xFFD3DBE6),
    onEmber: Color(0xFF000000),
    emberSoft: Color(0x1AFFFFFF),
    emberShadow: Color(0x80000000),
    accent: Color(0xFF5BB8FF),
    accentSoft: Color(0x2B0A84FF),
    brass: Color(0xFFF2C14E),
    sage: Color(0xFF3FC581),
    sageSoft: Color(0x293FC581),
    mutedFill: Color(0xFF1B2029),
    heatEmpty: Color(0xFF151920),
    info: Color(0xFF62D3F5),
    warn: Color(0xFFFF9F45),
    danger: Color(0xFFFF877E),
  );

  static const light = GymColors(
    pageBg: Color(0xFFFBFCFE),
    bg: Color(0xFFF3F6FB),
    bgRaised: Color(0xFFFFFFFF),
    bgRaised2: Color(0xFFE6EBF3),
    border: Color(0xFFD9E1EC),
    navBg: Color(0xFAFBFCFE),
    text: Color(0xFF10151F),
    textSecondary: Color(0xFF465062),
    textTertiary: Color(0xFF566072),
    ember: Color(0xFF10151F),
    emberDeep: Color(0xFF000000),
    onEmber: Color(0xFFFFFFFF),
    emberSoft: Color(0x1210151F),
    emberShadow: Color(0x1F1B2B4A),
    accent: Color(0xFF0A58C8),
    accentSoft: Color(0x1F0A6CFF),
    brass: Color(0xFF7D5A00),
    sage: Color(0xFF126B42),
    sageSoft: Color(0x1F126B42),
    mutedFill: Color(0xFFE3E9F2),
    heatEmpty: Color(0xFFE1E8F2),
    info: Color(0xFF07668A),
    warn: Color(0xFF964A00),
    danger: Color(0xFFB32632),
  );

  @override
  GymColors copyWith({
    Color? pageBg,
    Color? bg,
    Color? bgRaised,
    Color? bgRaised2,
    Color? border,
    Color? navBg,
    Color? text,
    Color? textSecondary,
    Color? textTertiary,
    Color? ember,
    Color? emberDeep,
    Color? onEmber,
    Color? emberSoft,
    Color? emberShadow,
    Color? accent,
    Color? accentSoft,
    Color? brass,
    Color? sage,
    Color? sageSoft,
    Color? mutedFill,
    Color? heatEmpty,
    Color? info,
    Color? warn,
    Color? danger,
  }) {
    return GymColors(
      pageBg: pageBg ?? this.pageBg,
      bg: bg ?? this.bg,
      bgRaised: bgRaised ?? this.bgRaised,
      bgRaised2: bgRaised2 ?? this.bgRaised2,
      border: border ?? this.border,
      navBg: navBg ?? this.navBg,
      text: text ?? this.text,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      ember: ember ?? this.ember,
      emberDeep: emberDeep ?? this.emberDeep,
      onEmber: onEmber ?? this.onEmber,
      emberSoft: emberSoft ?? this.emberSoft,
      emberShadow: emberShadow ?? this.emberShadow,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      brass: brass ?? this.brass,
      sage: sage ?? this.sage,
      sageSoft: sageSoft ?? this.sageSoft,
      mutedFill: mutedFill ?? this.mutedFill,
      heatEmpty: heatEmpty ?? this.heatEmpty,
      info: info ?? this.info,
      warn: warn ?? this.warn,
      danger: danger ?? this.danger,
    );
  }

  @override
  GymColors lerp(GymColors? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return GymColors(
      pageBg: c(pageBg, other.pageBg),
      bg: c(bg, other.bg),
      bgRaised: c(bgRaised, other.bgRaised),
      bgRaised2: c(bgRaised2, other.bgRaised2),
      border: c(border, other.border),
      navBg: c(navBg, other.navBg),
      text: c(text, other.text),
      textSecondary: c(textSecondary, other.textSecondary),
      textTertiary: c(textTertiary, other.textTertiary),
      ember: c(ember, other.ember),
      emberDeep: c(emberDeep, other.emberDeep),
      onEmber: c(onEmber, other.onEmber),
      emberSoft: c(emberSoft, other.emberSoft),
      emberShadow: c(emberShadow, other.emberShadow),
      accent: c(accent, other.accent),
      accentSoft: c(accentSoft, other.accentSoft),
      brass: c(brass, other.brass),
      sage: c(sage, other.sage),
      sageSoft: c(sageSoft, other.sageSoft),
      mutedFill: c(mutedFill, other.mutedFill),
      heatEmpty: c(heatEmpty, other.heatEmpty),
      info: c(info, other.info),
      warn: c(warn, other.warn),
      danger: c(danger, other.danger),
    );
  }
}

extension GymColorsX on BuildContext {
  GymColors get gc => Theme.of(this).extension<GymColors>()!;
}
