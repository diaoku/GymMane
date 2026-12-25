import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import 'app_colors.dart';

/// Every subject has one fixed colour in the whole app.
enum LookSubject {
  water(Color(0xFF14A6DE), Color(0xFF0A68BC), PhosphorIconsBold.drop),
  food(Color(0xFFF08222), Color(0xFFCB4715), PhosphorIconsBold.forkKnife),
  supplement(Color(0xFF9A7BF7), Color(0xFF5B31D6), PhosphorIconsBold.pill),
  done(Color(0xFF24B06D), Color(0xFF0A7A49), PhosphorIconsBold.check),
  recovery(Color(0xFF24B06D), Color(0xFF0A7A49), PhosphorIconsBold.personSimpleWalk),
  danger(Color(0xFFF4675F), Color(0xFFC92A3A), PhosphorIconsBold.firstAidKit),
  training(Color(0xFF3A9BFF), Color(0xFF0A50E0), PhosphorIconsBold.barbell),
  coach(Color(0xFF3A9BFF), Color(0xFF0A50E0), PhosphorIconsBold.lightning),
  sleep(Color(0xFF6C7BF2), Color(0xFF3A3FB8), PhosphorIconsBold.moonStars),
  smoking(Color(0xFF8391A7), Color(0xFF4C5870), PhosphorIconsBold.cigaretteSlash),
  body(Color(0xFFE26AAE), Color(0xFFA92E78), PhosphorIconsBold.person),
  money(Color(0xFFC99312), Color(0xFF966004), PhosphorIconsBold.wallet),
  neutral(Color(0xFF6B7689), Color(0xFF3B4454), PhosphorIconsBold.dotsThree);

  const LookSubject(this.top, this.bottom, this.icon);

  final Color top;
  final Color bottom;
  final IconData icon;

  LinearGradient get gradient => LinearGradient(
        begin: const Alignment(-0.6, -1),
        end: const Alignment(0.6, 1),
        colors: [top, bottom],
      );
}

/// Gradients, edges and shadows, all derived from [GymColors], so a theme that only registers
/// GymColors (home widgets, tests) has the whole look.
extension GymLook on GymColors {
  bool get isDark => text.computeLuminance() > 0.5;
  bool get isAmoled => isDark && bg == const Color(0xFF000000);

  Color get solidAccentSoft => Color.alphaBlend(accentSoft, bgRaised);

  // Cards.
  Color get cardTop => isDark ? Color.lerp(bgRaised, bgRaised2, 0.38)! : bgRaised;
  Color get cardBottom => isDark ? Color.lerp(bgRaised, bg, 0.24)! : Color.lerp(bgRaised, bg, 0.55)!;
  Color get cardEdge => isDark ? const Color(0x1AFFFFFF) : border;
  Color get hairline => isDark ? const Color(0x14FFFFFF) : const Color(0x141B2B4A);

  LinearGradient get cardGradient => _tilted([cardTop, cardBottom]);

  /// On pure black a shadow cannot be seen, so amoled does not pay for one.
  List<BoxShadow>? get cardShadow => isAmoled
      ? null
      : [
          isDark
              ? const BoxShadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 6))
              : const BoxShadow(color: Color(0x141B2B4A), blurRadius: 14, offset: Offset(0, 5)),
        ];

  /// Lit from the top: one line in the dark, a full hairline on light.
  BoxBorder get cardBorder => isDark ? Border(top: BorderSide(color: cardEdge)) : Border.all(color: cardEdge);

  /// What an old page draws by hand, looking like a SoftCard. Without its shadow: many of them stand close.
  BoxDecoration card(double radius) => BoxDecoration(
        gradient: cardGradient,
        borderRadius: BorderRadius.circular(radius > 20 ? 20 : radius),
        border: cardBorder,
      );

  // Page background.
  Color get glow => isAmoled ? const Color(0xFF082B5C) : (isDark ? const Color(0xFF0A3168) : const Color(0xFFD3E4FF));
  Color get glowMid => isAmoled ? const Color(0xFF04101F) : (isDark ? const Color(0xFF07182F) : const Color(0xFFE6EFFD));
  Color get carbon => isDark ? const Color(0x05FFFFFF) : const Color(0x050A4FE0);

  // Buttons: one flat colour each, no edge, no glow. White on the main one is 4.56:1, do not lighten it.
  Color get buttonMain => const Color(0xFF0A6CFF);
  Color get buttonSecond => isDark ? const Color(0xFF262B35) : bgRaised2;
  Color get buttonDanger => const Color(0xFFCB3040);

  /// Switched off: see-through, so it cannot pass for the grey second button.
  Color get buttonOff => isDark ? const Color(0x0DFFFFFF) : const Color(0x0A1B2B4A);
  Color get onPrimary => const Color(0xFFFFFFFF);

  /// The same button under a finger, one step darker. Also right for see-through fills.
  Color pressed(Color fill) {
    final deep = isDark || (fill.a == 1 && fill.computeLuminance() < 0.4);
    return Color.alphaBlend(deep ? const Color(0x33000000) : const Color(0x14000000), fill);
  }

  // The one big card of a page.
  LinearGradient get heroGradient => LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: isDark
            ? const [Color(0xFF0B5BE8), Color(0xFF2A35E0), Color(0xFF3B1FB0)]
            : const [Color(0xFF1157D2), Color(0xFF303FCB), Color(0xFF4534AE)],
        stops: const [0, 0.68, 1],
      );
  Color get heroEdge => const Color(0x59FFFFFF);
  List<BoxShadow> get heroShadow => [
        BoxShadow(
          color: isDark ? const Color(0x470A6CFF) : const Color(0x330A4FE0),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ];
  Color get heroGlow => const Color(0xFF5CC8FF);
  Color get onHero => const Color(0xFFFFFFFF);
  Color get onHeroSoft => const Color(0xFFEAF2FF);

  // Progress.
  List<Color> get progress =>
      isDark ? const [Color(0xFF5CE1FF), Color(0xFF0A84FF)] : const [Color(0xFF22A7E8), Color(0xFF0A58D8)];
  List<Color> get numberInk =>
      isDark ? const [Color(0xFFFFFFFF), Color(0xFFA9D8FF)] : const [Color(0xFF10151F), Color(0xFF0A4BB0)];
  Color get progressTrack => isDark ? const Color(0x1FFFFFFF) : const Color(0x1F1B2B4A);

  // Small action pill in a row.
  Color get pillFill => isDark ? const Color(0x2B0A84FF) : const Color(0x120A6CFF);
  /// The row it is the turn of. Fainter than a pill, because coloured set tags stand on it.
  Color get currentRow => isDark ? const Color(0x140A84FF) : const Color(0x0F0A6CFF);
  Color get pillText => isDark ? const Color(0xFF7CC8FF) : accent;

  /// "Done, you can take it back".
  LinearGradient get doneGradient => _tilted(
      isDark ? const [Color(0xFF0F3A2A), Color(0xFF101A17)] : const [Color(0xFFDDF5E8), Color(0xFFF1FAF5)]);

  // Chat.
  LinearGradient get personBubble => _tilted(const [Color(0xFF1266F0), Color(0xFF1A43D8)]);
  LinearGradient get coachBubble =>
      _tilted(isDark ? const [Color(0xFF262B36), Color(0xFF181B22)] : const [Color(0xFFFFFFFF), Color(0xFFEFF3FA)]);

  /// Ties exercises of one superset together. No set kind uses this colour.
  Color get superset => isDark ? const Color(0xFFB79CFF) : const Color(0xFF5B31D6);

  LinearGradient _tilted(List<Color> colors) =>
      LinearGradient(begin: const Alignment(-0.4, -1), end: const Alignment(0.4, 1), colors: colors);
}
