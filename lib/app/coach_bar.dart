import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/l10n.dart';
import '../state/fit_state.dart';
import '../widgets/look.dart';
import 'nav.dart';

/// Bottom bar with a server: two places, the training button, two places, each with its word.
/// It follows the reading direction, so in Persian the first place is on the right.
class CoachBar extends StatelessWidget {
  const CoachBar({super.key, required this.onPlay, required this.onHold});

  static const height = LookNav.height;

  /// How far the button stands out above the bar.
  static const lift = LookNav.lift;
  static const button = LookNav.middle;

  final VoidCallback onPlay;
  final VoidCallback onHold;

  /// Outlined icons, heavier than those of the sidebar: they stand small under a word.
  static const _icons = {
    'home': PhosphorIconsBold.sun,
    'training': PhosphorIconsBold.barbell,
    'nutrition': PhosphorIconsBold.forkKnife,
    'settings': PhosphorIconsBold.user,
  };

  @override
  Widget build(BuildContext context) {
    final dests = navDests();
    final current = navParent(fit.route);
    return LookBottomBar(
      items: [for (final d in dests) LookNavItem(d.label, _icons[d.route] ?? d.icon, d.go)],
      current: dests.indexWhere((d) => d.route == current),
      middle: Semantics(
        onLongPressHint: t.startTitle,
        child: BlueRoundButton(
          key: const ValueKey('coach-play'),
          icon: PhosphorIconsFill.play,
          size: button,
          semanticLabel: fit.sessionOpen ? t.resumeWorkout : t.startWorkout,
          onTap: onPlay,
          onLongPress: () {
            HapticFeedback.mediumImpact();
            onHold();
          },
        ),
      ),
    );
  }
}
