import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/look.dart';
import 'look_chat.dart';
import 'ui_kit.dart';

/// Values of the bottom bar, for a page that has to leave room for it.
abstract final class LookNav {
  static const height = 72.0;
  static const middle = 56.0;
  static const lift = 20.0;
  static const icon = 25.0;
  static const label = 12.0;

  static Color fill(GymColors gc) => gc.navBg;
  static Color line(GymColors gc) => gc.isDark ? gc.hairline : gc.border;
  static Color ink(GymColors gc, {required bool on}) => on ? gc.accent : gc.textSecondary;

  static double space(BuildContext context) => height + MediaQuery.viewPaddingOf(context).bottom;
}

/// Holds the main button of a page at its lower edge. The page fades out behind it, so no half lines
/// show around the button. Leave [space] free at the end of the list.
class LookFooter extends StatelessWidget {
  const LookFooter({super.key, required this.child});

  /// Normally a PrimaryButton of 56.
  final Widget child;

  static double space(BuildContext context) => 116 + MediaQuery.viewPaddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    final bg = context.gc.bg;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [bg.withValues(alpha: 0), bg],
          stops: const [0, 0.42],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 30, 20, 18 + MediaQuery.viewPaddingOf(context).bottom),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: child),
        ),
      ),
    );
  }
}

class LookNavItem {
  const LookNavItem(this.label, this.icon, this.onTap, {this.activeIcon});

  final String label;
  final IconData icon;
  final IconData? activeIcon;
  final VoidCallback onTap;
}

/// Bottom bar with four pages and a blue button in the middle.
class LookBottomBar extends StatelessWidget {
  const LookBottomBar({super.key, required this.items, required this.current, required this.middle})
      : assert(items.length % 2 == 0);

  final List<LookNavItem> items;
  final int current;

  /// Normally a [BlueRoundButton] of size [LookNav.middle].
  final Widget middle;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final half = items.length ~/ 2;
    return Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
      // The space above the bar belongs to the bar, or the raised half of the button gets no taps.
      Padding(
        padding: const EdgeInsets.only(top: LookNav.lift),
        child: Container(
          padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom),
          decoration: BoxDecoration(
            color: LookNav.fill(gc),
            border: Border(top: BorderSide(color: LookNav.line(gc))),
          ),
          child: SizedBox(
            height: LookNav.height,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Row(children: [
                  for (var i = 0; i < half; i++) Expanded(child: _item(gc, i)),
                  const SizedBox(width: LookNav.middle + 12),
                  for (var i = half; i < items.length; i++) Expanded(child: _item(gc, i)),
                ]),
              ),
            ),
          ),
        ),
      ),
      Positioned(top: LookNav.lift * 0.6, child: middle),
    ]);
  }

  Widget _item(GymColors gc, int i) {
    final item = items[i];
    final on = i == current;
    final ink = LookNav.ink(gc, on: on);
    return Semantics(
      button: true,
      selected: on,
      child: Pressable(
        onTap: item.onTap,
        scale: 0.94,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(on ? item.activeIcon ?? item.icon : item.icon, size: LookNav.icon, color: ink, textDirection: TextDirection.ltr),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(item.label,
                  maxLines: 1,
                  style: AppTheme.f(LookNav.label,
                      weight: FontWeight.w400, color: ink, height: 1.35)),
            ),
          ),
        ]),
      ),
    );
  }
}
