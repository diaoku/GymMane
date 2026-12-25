import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/theme/app_colors.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:gymmane/theme/look.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('light theme belongs to the same family as dark', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await Store.instance.init();
      fit.resetAllData();
      fit.onboarded = true;
      setAppLanguage('en');
    });

    double lin(double c) => c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
    double lum(Color c) => 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
    double contrast(Color a, Color b) {
      final la = lum(a), lb = lum(b);
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    test('light neutrals lean blue, like the dark ones', () {
      for (final gc in [GymColors.light, GymColors.dark]) {
        for (final c in [gc.bg, gc.bgRaised2, gc.border]) {
          expect(c.b, greaterThan(c.r), reason: '$c');
        }
      }
    });

    test('every text colour on light is actually readable', () {
      final bg = GymColors.light.bg;
      expect(contrast(bg, GymColors.light.text), greaterThan(7), reason: 'principal, AAA');
      expect(contrast(bg, GymColors.light.textSecondary), greaterThan(4.5), reason: 'secundario, AA');

      expect(contrast(bg, GymColors.light.textTertiary), greaterThan(4.5), reason: 'terciario');
    });

    test('the light accent reads on the page', () {

      expect(contrast(GymColors.light.bg, GymColors.light.accent), greaterThanOrEqualTo(4.5));
    });

    test('dark text stays readable too', () {
      final bg = GymColors.dark.bg;
      expect(contrast(bg, GymColors.dark.text), greaterThan(7));
      expect(contrast(bg, GymColors.dark.textSecondary), greaterThan(4.5));
    });

    test('action colour flips with the theme but keeps its contrast', () {
      expect(contrast(GymColors.dark.ember, GymColors.dark.onEmber), greaterThan(7));
      expect(contrast(GymColors.light.ember, GymColors.light.onEmber), greaterThan(7));
    });

    test('no style of the theme is heavy', () {
      for (final style in [AppTheme.d, AppTheme.f, AppTheme.s]) {
        for (final w in FontWeight.values) {
          expect(style(34, weight: w).fontWeight!.value, lessThanOrEqualTo(600));
          expect(style(16, weight: w).fontWeight!.value, lessThanOrEqualTo(500));
        }
        expect(style(26, weight: FontWeight.w800).fontWeight, FontWeight.w600);
        expect(style(25, weight: FontWeight.w800).fontWeight, FontWeight.w500);
        expect(style(16, weight: FontWeight.w400).fontWeight, FontWeight.w400);
      }
    });

    test('Persian letters never get spacing, not even an inherited one', () {
      addTearDown(() => AppTheme.useLanguage('en'));
      AppTheme.useLanguage('fa');
      expect(AppTheme.f(14).letterSpacing, 0);
      expect(AppTheme.f(14, letterSpacing: 1.2).letterSpacing, 0);
      AppTheme.useLanguage('en');
      expect(AppTheme.f(14, letterSpacing: 1.2).letterSpacing, 1.2);
    });

    for (final (name, gc) in [
      ('dark', GymColors.dark),
      ('amoled', GymColors.amoled),
      ('light', GymColors.light),
    ]) {
      test('$name: every text colour reads on every surface', () {
        final surfaces = {
          'page': gc.bg,
          'glow': Color.alphaBlend(gc.carbon, gc.glow),
          'card top': gc.cardTop,
          'card bottom': gc.cardBottom,
          'inner': gc.bgRaised2,
          'coach bubble': gc.coachBubble.colors.first,
          'done': gc.doneGradient.colors.first,
          'second button': gc.buttonSecond,
          'button that is off': Color.alphaBlend(gc.buttonOff, gc.cardTop),
        };
        final inks = {
          'text': gc.text,
          'second': gc.textSecondary,
          'third': gc.textTertiary,
          'accent': gc.accent,
          'pill': gc.pillText,
          'sage': gc.sage,
          'warn': gc.warn,
          'danger': gc.danger,
          'info': gc.info,
          'brass': gc.brass,
          'superset': gc.superset,
        };
        inks.forEach((ink, c) {
          final worst = surfaces.entries.reduce((a, b) => contrast(a.value, c) < contrast(b.value, c) ? a : b);
          expect(contrast(worst.value, c), greaterThanOrEqualTo(4.5), reason: '$ink on ${worst.key}');
        });
        for (final bg in surfaces.values) {
          expect(contrast(Color.alphaBlend(gc.pillFill, bg), gc.pillText), greaterThanOrEqualTo(4.5), reason: 'pill');
        }
        for (final kind in [gc.warn, gc.info, gc.danger, gc.brass, gc.sage]) {
          for (final card in [gc.cardTop, gc.cardBottom]) {
            for (final row in [card, Color.alphaBlend(gc.currentRow, card)]) {
              final tag = Color.alphaBlend(kind.withValues(alpha: gc.isDark ? 0.16 : 0.1), row);
              expect(contrast(tag, kind), greaterThanOrEqualTo(4.5), reason: 'set tag $kind on $row');
            }
          }
        }
      });

      test('$name: words read on flat and held buttons', () {
        for (final fill in [gc.buttonMain, gc.buttonDanger]) {
          expect(contrast(fill, gc.onPrimary), greaterThanOrEqualTo(4.5));
          expect(contrast(gc.pressed(fill), gc.onPrimary), greaterThanOrEqualTo(4.5));
        }
        expect(contrast(gc.pressed(gc.buttonSecond), gc.pillText), greaterThanOrEqualTo(4.5));
        expect(gc.buttonOff, isNot(gc.buttonSecond));
      });

      test('$name: white reads on every point of the gradients', () {
        for (final g in [gc.personBubble, gc.heroGradient]) {
          for (final c in g.colors) {
            expect(contrast(c, gc.onPrimary), greaterThanOrEqualTo(4.5), reason: '$c');
          }
        }
        for (final s in LookSubject.values) {
          // The corner of the glyph nearest to the light, not the corner of the tile.
          expect(contrast(Color.lerp(s.top, s.bottom, 0.25)!, gc.onPrimary), greaterThanOrEqualTo(3),
              reason: 'icon on ${s.name}');
        }
      });
    }
  });
}
