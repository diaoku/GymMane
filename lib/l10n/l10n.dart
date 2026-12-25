import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' hide TextDirection;

import 'app_localizations.dart';
import 'calendar.dart';
import 'catalog_es.dart';
import 'catalog_it.dart';
import 'catalog_pt.dart';
import 'catalog_ru.dart';
import 'catalog_uk.dart';
import 'catalog_vi.dart';
import 'catalog_zh.dart';
import 'jalali.dart';

export 'app_localizations.dart';
export 'calendar.dart';
export 'jalali.dart' show faDigits, latinDigits, latinNumbers, parseNumber;

final Map<String, String> _decimalSeparators = {};

String get decimalSeparator => _decimalSeparators.putIfAbsent(intlLocale, () {
      if (intlLocale == 'fa') return '٫';
      final sep = NumberFormat.decimalPattern(intlLocale).symbols.DECIMAL_SEP;
      return sep == '٫' ? '.' : sep;
    });

String decimalText(String s) => s.replaceFirst('.', decimalSeparator);

const Set<String> kRtlLanguages = {'ar', 'fa', 'ur'};

bool get isRtlLanguage => kRtlLanguages.contains(appLanguage);

String ltr(String s) => isRtlLanguage ? '\u2066$s\u2069' : s;

/// A letter, so not a Persian digit or number sign, which sit between the letters in Unicode.
final _persianLetter = RegExp('[\u0621-\u064A\u067E-\u06D3]');

/// The direction to draw a chart's label in. Charts run left to right, but a Persian date in one ('۲۹ آذر') would show
/// its day on the wrong side of the month.
TextDirection chartTextDirection(String label) =>
    jalaliCalendar && label.contains(_persianLetter) ? TextDirection.rtl : TextDirection.ltr;

/// An amount with a Latin unit, such as '82٫5 kg', kept in one piece inside a Persian line. Without this the direction
/// of the unit pulls in the number that follows it: '63 min · 128' would show as '63 128 · min'.
String amountText(String s) => jalaliCalendar ? '\u2066$s\u2069' : s;

/// The direction of a [text] that sits in a part of the page running left to right: a Persian line in there ('۲۴ ست')
/// still has to run right to left. Null, as the place itself runs, for all other texts and languages.
TextDirection? lineDirection(String text) =>
    jalaliCalendar && text.contains(_persianLetter) ? TextDirection.rtl : null;

/// The direction of a number with its [unit] in a smaller style behind it, for a [Text.rich] of the two: in Persian
/// left to right for a Latin unit ('82٫5 kg'), and as the page runs for a Persian one and in other languages.
TextDirection? amountDirection(String unit) =>
    jalaliCalendar && !unit.contains(_persianLetter) ? TextDirection.ltr : null;

final _grouped = <String, NumberFormat>{};

String groupedInt(int n) {
  final locale = appLanguage == 'fa' || appLanguage == 'bn' ? 'en' : intlLocale;
  final text = (_grouped[locale] ??= NumberFormat.decimalPattern(locale)).format(n);
  return appLanguage == 'fa' ? text.replaceAll(',', '٬') : text;
}

final _decimalPoint = RegExp(r'([0-9۰-۹])\.(?=[0-9۰-۹])');
final _thousandsComma = RegExp(r'([0-9۰-۹]),(?=[0-9۰-۹]{3}(?![0-9۰-۹]))');
final _percent = RegExp(r'([0-9۰-۹]\s?)%');

/// Text that leaves the app's own font (notifications, home widgets, copied and shared text): in Persian its digits,
/// decimal, thousands and percent signs become the Persian characters. Other languages get it back unchanged.
///
/// Inside the app this is not needed: the font of the Persian app draws Latin digits as Persian ones.
String shownDigits(String s) => appLanguage != 'fa'
    ? s
    : faDigits(s
        .replaceAllMapped(_decimalPoint, (m) => '${m[1]}٫')
        .replaceAllMapped(_thousandsComma, (m) => '${m[1]}٬')
        .replaceAllMapped(_percent, (m) => '${m[1]}٪'));

const Map<String, Map<String, String>> _catalogNames = {'es': kExerciseNameEs, 'it': kExerciseNameIt, 'pt': kExerciseNamePt, 'ru': kExerciseNameRu, 'uk': kExerciseNameUk, 'zh': kExerciseNameZh};
const Map<String, Map<String, List<String>>> _catalogSteps = {'es': kExerciseStepsEs, 'it': kExerciseStepsIt, 'pt': kExerciseStepsPt, 'ru': kExerciseStepsRu, 'uk': kExerciseStepsUk, 'vi': kExerciseStepsVi, 'zh': kExerciseStepsZh};

String appLanguage = 'en';
AppLocalizations t = lookupAppLocalizations(const Locale('en'));

String health(String text) => !kIsWeb && Platform.isIOS ? text.replaceAll('Health Connect', 'Apple Health') : text;

String _codeOf(Locale l) => l.scriptCode == null ? l.languageCode : '${l.languageCode}_${l.scriptCode}';

List<String> get appLanguages => AppLocalizations.supportedLocales.map(_codeOf).toList();

Locale localeOf(String code) {
  final parts = code.split('_');
  return parts.length > 1
      ? Locale.fromSubtags(languageCode: parts.first, scriptCode: parts[1])
      : Locale(code);
}

String languageNameOf(String code) => lookupAppLocalizations(localeOf(code)).languageName;

String get intlLocale => appLanguage == 'zh_Hant' ? 'zh_TW' : appLanguage;

String? voiceLanguage;
AppLocalizations? _voiceText;
String? _voiceTextCode;

String get voiceCode => voiceLanguage != null && appLanguages.contains(voiceLanguage) ? voiceLanguage! : appLanguage;

AppLocalizations get vt {
  final code = voiceCode;
  if (code == appLanguage) return t;
  if (_voiceTextCode != code) {
    _voiceText = lookupAppLocalizations(localeOf(code));
    _voiceTextCode = code;
  }
  return _voiceText!;
}

String get voiceLocale => voiceCode == 'zh_Hant' ? 'zh_TW' : voiceCode;

String voiceCatalogName(String id, String fallback) => _catalogNames[voiceCode]?[id] ?? fallback;

String resolveLanguage(String code) {
  if (appLanguages.contains(code)) return code;
  final parts = code.toLowerCase().split(RegExp('[-_]'));
  final base = parts.first;
  if (base == 'zh' && parts.skip(1).any(const {'hant', 'tw', 'hk', 'mo'}.contains)) return 'zh_Hant';
  return appLanguages.contains(base) ? base : 'en';
}

void setAppLanguage(String code) {
  appLanguage = resolveLanguage(code);
  t = lookupAppLocalizations(localeOf(appLanguage));
  Intl.defaultLocale = intlLocale;
}

bool _dateSymbolsReady = false;

DateFormat _dates(DateFormat Function(String locale) build) {
  if (!_dateSymbolsReady) {
    initializeDateFormatting();
    _dateSymbolsReady = true;
  }
  return build(intlLocale);
}

extension GymL10n on AppLocalizations {
  String finishHeadline({required int prs, required int streak, required bool goalHit}) {
    if (prs > 0) return finishHeadlinePr;
    if (goalHit) return finishHeadlineGoal;
    if (streak >= 3) return finishHeadlineStreak;
    return finishHeadlineDefault;
  }

  String finishBody({required int prs, required int streak, required bool goalHit}) {
    if (prs > 0) return finishBodyPr(prs);
    if (goalHit) return finishBodyGoal;
    if (streak >= 3) return finishBodyStreak(streak);
    return finishBodyDefault;
  }

  String vsLastMonth(int pct) => vsLastMonthLabel('${pct >= 0 ? '+' : ''}$pct');

  String levelStreak(int level, int streak) => levelStreakLabel(level, streakDays(streak));

  String toolName(String id) => switch (id) {
        'rm' => toolNameRm,
        'bmi' => toolNameBmi,
        'cal' => toolNameCal,
        'bf' => toolNameBf,
        'plate' => toolNamePlate,
        'rpe' => toolNameRpe,
        'dots' => toolNameDots,
        'wilks' => toolNameWilks,
        'ffmi' => toolNameFfmi,
        'protein' => toolNameProtein,
        'water' => toolNameWater,
        _ => toolNameWarmup,
      };

  String toolTitle(String id) => switch (id) {
        'rm' => toolTitleRm,
        'bmi' => toolTitleBmi,
        'cal' => toolTitleCal,
        'bf' => toolTitleBf,
        'plate' => toolTitlePlate,
        'rpe' => toolTitleRpe,
        'dots' => toolTitleDots,
        'wilks' => toolTitleWilks,
        'ffmi' => toolTitleFfmi,
        'protein' => toolTitleProtein,
        'water' => toolTitleWater,
        _ => toolTitleWarmup,
      };

  String toolResultHint(String id) => switch (id) {
        'rm' => toolHintRm,
        'cal' => toolHintCal,
        'bf' => toolHintBf,
        'plate' => toolHintPlate,
        'protein' => toolHintProtein,
        'water' => toolHintWater,
        _ => toolHintWarmup,
      };

  String templateBlurb(String id) => switch (id) {
        'fullbody' => tplFullbody,
        'ppl' => tplPpl,
        'arnold' => tplArnold,
        'upperlower' => tplUpperlower,
        'abcd' => tplAbcd,
        'abcde' => tplAbcde,
        'stronglifts' => tplStronglifts,
        'startingstrength' => tplStartingstrength,
        'rr' => tplRr,
        'calis-push' => tplCalisPush,
        'calis-pull' => tplCalisPull,
        'calis-squat' => tplCalisSquat,
        _ => tplHome,
      };

  String toolDesc(String id) => switch (id) {
        'rm' => toolDescRm,
        'bmi' => toolDescBmi,
        'cal' => toolDescCal,
        'bf' => toolDescBf,
        'plate' => toolDescPlate,
        'rpe' => toolDescRpe,
        'dots' => toolDescDots,
        'wilks' => toolDescWilks,
        'ffmi' => toolDescFfmi,
        'protein' => toolDescProtein,
        'water' => toolDescWater,
        _ => toolDescWarmup,
      };

  String dotsLevelName(int level) => switch (level) {
        0 => dotsLevel0,
        1 => dotsLevel1,
        2 => dotsLevel2,
        3 => dotsLevel3,
        _ => dotsLevel4,
      };

  String ffmiLevelName(int level) => switch (level) {
        0 => ffmiLevel0,
        1 => ffmiLevel1,
        2 => ffmiLevel2,
        3 => ffmiLevel3,
        _ => ffmiLevel4,
      };

  String bmiCategory(String key) => switch (key) {
        'Underweight' => bmiUnderweight,
        'Normal' => bmiNormal,
        'Overweight' => bmiOverweight,
        _ => bmiObese,
      };

  String activityHint(double v) => switch (v) {
        1.2 => actSedentaryHint,
        1.375 => actLightHint,
        1.725 => actActiveHint,
        _ => actModerateHint,
      };

  String activityKey(double v) => switch (v) {
        1.2 => 'Sedentary',
        1.375 => 'Light',
        1.725 => 'Active',
        _ => 'Moderate',
      };

  String activityName(String key) => switch (key) {
        'Sedentary' => actSedentary,
        'Light' => actLight,
        'Active' => actActive,
        _ => actModerate,
      };

  String muscle(String id) => switch (id) {
        'chest' => muscleChest,
        'back' => muscleBack,
        'lowerback' => muscleLowerBack,
        'shoulders' => muscleShoulders,
        'biceps' => muscleBiceps,
        'triceps' => muscleTriceps,
        'forearm' => muscleForearm,
        'trapezius' => muscleTrapezius,
        'abdomen' => muscleAbdomen,
        'obliques' => muscleObliques,
        'quads' => muscleQuads,
        'hamstrings' => muscleHamstrings,
        'glutes' => muscleGlutes,
        'calves' => muscleCalves,
        _ => id,
      };

  String poseName(String pose) => switch (pose) {
        'front' => poseFront,
        'side' => poseSide,
        _ => poseBack,
      };

  String placePresetName(String preset) => switch (preset) {
        'gym' => placeGym,
        'home' => placeHome,
        _ => placeOutdoors,
      };

  String photoInterval(int days) => days <= 0 ? photoEveryOff : photoEveryDays(days);

  String measureName(String key) => switch (key) {
        'neck' => measureNeck,
        'shoulders' => measureShoulders,
        'chest' => measureChest,
        'arm' => measureArm,
        'forearm' => measureForearm,
        'waist' => measureWaist,
        'abdomen' => measureAbdomen,
        'bp' => measureBp,
        'hips' => measureHips,
        'thigh' => measureThigh,
        'calf' => measureCalf,
        _ => measureBodyfat,
      };

  String muscleGroupName(String key) => switch (key) {
        'Chest' => mgChest,
        'Back' => mgBack,
        'Legs' => mgLegs,
        'Shoulders' => mgShoulders,
        'Arms' => mgArms,
        'Core' => mgCore,
        _ => key,
      };

  String equipment(String id) => switch (id) {
        'Barbell' => equipBarbell,
        'Dumbbell' => equipDumbbell,
        'Cable' => equipCable,
        'Machine' => equipMachine,
        'Bodyweight' => equipBodyweight,
        'Weighted' => equipWeighted,
        'Band' => equipBand,
        'Kettlebell' => equipKettlebell,
        'Rings' => equipRings,
        'Other' => equipOther,
        _ => id.isEmpty ? equipOther : id,
      };

  String exerciseKind(String id) => switch (id) {
        'calisthenics' => kindCalisthenics,
        'cardio' => kindCardio,
        'stretch' => kindStretch,
        'sport' => kindSport,
        _ => kindStrength,
      };

  String difficulty(String id) => switch (id) {
        'Beginner' => diffBeginner,
        'Advanced' => diffAdvanced,
        _ => diffIntermediate,
      };

  String weekday(int w) =>
      _capitalize(_dates(DateFormat.EEEE).format(DateTime(2024, 1, w)));

  String weekdayInline(int w) => _dates(DateFormat.EEEE).format(DateTime(2024, 1, w));

  String weekdayShort(int w) =>
      _capitalize(_dates(DateFormat.E).format(DateTime(2024, 1, w)));

  String weekdayInitial(int w) =>
      _dates((l) => DateFormat('', l)).dateSymbols.NARROWWEEKDAYS[w % 7];

  // Months are numbered 1 to 12 in the calendar of the language: use DateTime.calMonth, never DateTime.month.

  String monthInitial(int calMonth) => jalaliCalendar
      ? Jalali.months[calMonth - 1].characters.first
      : _dates((l) => DateFormat('', l)).dateSymbols.NARROWMONTHS[calMonth - 1];

  String monthNameAt(int calMonth) => jalaliCalendar
      ? Jalali.months[calMonth - 1]
      : _capitalize(_dates(DateFormat.MMMM).format(DateTime(2024, calMonth)));

  String monthInlineAt(int calMonth) =>
      jalaliCalendar ? Jalali.months[calMonth - 1] : _dates(DateFormat.MMMM).format(DateTime(2024, calMonth));

  String monthShort(DateTime d) => jalaliCalendar
      ? Jalali.fromDate(d).monthName
      : _capitalize(_dates(DateFormat.MMM).format(DateTime(2024, d.month)).replaceAll('.', ''));

  String monthInline(DateTime d) => monthInlineAt(d.calMonth);

  String monthName(DateTime d) => monthNameAt(d.calMonth);

  /// A day and month in the least room, for chart labels: 16/7, or in Persian ۲۵/۴.
  String dayMonth(DateTime d) => '${d.calDay}/${d.calMonth}';

  String monthYear(DateTime d) {
    if (appLanguage == 'fa') {
      final j = Jalali.fromDate(d);
      return '${j.monthName} ${faDigits(j.year)}';
    }
    return _capitalize(_dates(DateFormat.yMMMM).format(d));
  }

  String get _comma => jalaliCalendar ? '،' : ',';

  String fullDate(DateTime d) => '${weekday(d.weekday)}$_comma ${shortDateYear(d)}';

  String longDate(DateTime d) => '${weekday(d.weekday)}$_comma ${shortDate(d)}';

  String shortDate(DateTime d) {
    if (appLanguage == 'fa') {
      final j = Jalali.fromDate(d);
      return '${faDigits(j.day)} ${j.monthName}';
    }
    return _dates(DateFormat.MMMd).format(d);
  }

  String shortDateTime(DateTime d) => appLanguage == 'fa'
      ? '${shortDate(d)}، ${clockTime(d)}'
      : _dates((l) => DateFormat.MMMd(l).add_Hm()).format(d);

  String clockTime(DateTime d) => _dates(DateFormat.Hm).format(d);

  String shortDateYear(DateTime d) {
    if (appLanguage == 'fa') {
      final j = Jalali.fromDate(d);
      return '${faDigits(j.day)} ${j.monthName} ${faDigits(j.year)}';
    }
    return _dates(DateFormat.yMMMd).format(d);
  }

  String shortMonthYear(DateTime d) => appLanguage == 'fa' ? monthYear(d) : _dates(DateFormat.yMMM).format(d);

  String catalogName(String id, String fallback) => _catalogNames[appLanguage]?[id] ?? fallback;

  List<String> catalogSteps(String id, List<String> fallback) =>
      _catalogSteps[appLanguage]?[id] ?? fallback;
}

String _capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
