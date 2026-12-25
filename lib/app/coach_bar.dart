import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/l10n.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';
import 'nav.dart';

/// Bottom bar with a server: two places, the training button, two places, each with its word.
/// It follows the reading direction, so in Persian the first place is on the right.
class CoachBar extends StatelessWidget {
  const CoachBar({super.key, required this.onPlay, required this.onHold});

  static const height = 72.0;

  /// How far the button stands out above the bar.
  static const lift = 20.0;
  static const button = 56.0;

  final VoidCallback onPlay;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final dests = navDests();
    final current = navParent(fit.route);
    // The space above the bar belongs to it, or the raised part of the button would get no taps.
    return Stack(alignment: Alignment.topCenter, children: [
      Padding(
        padding: const EdgeInsets.only(top: lift),
        child: Container(
          padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom),
          decoration: BoxDecoration(
            color: gc.bg,
            border: Border(top: BorderSide(color: gc.border.withValues(alpha: 0.5))),
          ),
          child: SizedBox(
            height: height,
            child: Row(children: [
              for (final d in dests.take(2)) Expanded(child: _Item(d, on: d.route == current)),
              const SizedBox(width: button + 12),
              for (final d in dests.skip(2)) Expanded(child: _Item(d, on: d.route == current)),
            ]),
          ),
        ),
      ),
      Positioned(
        top: lift * 0.6,
        child: Semantics(
          button: true,
          label: fit.sessionOpen ? t.resumeWorkout : t.startWorkout,
          onLongPressHint: t.startTitle,
          child: Pressable(
            onTap: onPlay,
            onLongPress: () {
              HapticFeedback.mediumImpact();
              onHold();
            },
            scale: 0.94,
            child: Container(
              key: const ValueKey('coach-play'),
              width: button,
              height: button,
              decoration: BoxDecoration(color: gc.ember, shape: BoxShape.circle),
              child: Icon(PhosphorIconsFill.play, size: 22, color: gc.onEmber, textDirection: TextDirection.ltr),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _Item extends StatelessWidget {
  const _Item(this.dest, {required this.on});

  final NavDest dest;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final ink = on ? gc.accent : gc.textSecondary;
    return Semantics(
      button: true,
      selected: on,
      label: dest.label,
      excludeSemantics: true,
      onTap: dest.go,
      child: Pressable(
        onTap: dest.go,
        scale: 0.94,
        child: SizedBox(
          height: CoachBar.height,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(on ? dest.iconFill : dest.icon, size: 25, color: ink, textDirection: TextDirection.ltr),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(dest.label, maxLines: 1, style: AppTheme.f(12, weight: FontWeight.w400, color: ink)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
