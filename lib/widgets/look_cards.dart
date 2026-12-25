import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/look.dart';
import 'app_background.dart';
import 'look_bits.dart';
import 'look_training.dart';
import 'ui_kit.dart';

/// The one big card of a page: small line, title, numbers or a small line, button. Never two on a page.
class HeroCard extends StatelessWidget {
  const HeroCard({
    super.key,
    required this.title,
    this.above,
    this.below,
    this.stats,
    this.button,
    this.titleSize = 30,
    this.onTap,
    this.tapLabel,
    this.working = false,
  });

  /// Free of words at the end side, for the plate and its light.
  static const wordless = 84.0;

  final String title;
  final String? above;
  final String? below;

  /// Exercises, sets, minutes. They need the whole width, so the plate steps aside.
  final List<LookStat>? stats;

  /// Normally a [HeroButton].
  final Widget? button;
  final double titleSize;

  /// Everything but the button, to see more. [tapLabel] says what comes.
  final VoidCallback? onTap;
  final String? tapLabel;

  /// Something is being made: a moving bar instead of a button.
  final bool working;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final shape = BorderRadius.circular(20);
    final small = AppTheme.f(14, weight: FontWeight.w400, color: gc.onHeroSoft, height: 1.5);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: gc.heroGradient, borderRadius: shape, boxShadow: gc.heroShadow),
      child: ClipRRect(
        borderRadius: shape,
        child: CustomPaint(
          painter: _HeroPainter(gc, Directionality.of(context), stats == null),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _tappable(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: wordless),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (above != null) Text(above!, style: small),
                  const SizedBox(height: 2),
                  Semantics(
                    header: true,
                    child: Text(title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.f(titleSize, weight: FontWeight.w700, color: gc.onHero, height: 1.35)),
                  ),
                  if (below != null) Text(below!, style: small),
                ]),
              ),
              if (stats != null) ...[const SizedBox(height: 12), StatRow(stats!, onHero: true)],
              ])),
              if (working) ...[
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                      minHeight: 6, color: gc.onHero, backgroundColor: gc.onHero.withValues(alpha: 0.24)),
                ),
              ],
              if (button != null) ...[const SizedBox(height: 16), button!],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _tappable(Widget child) => onTap == null
      ? child
      : Semantics(onTapHint: tapLabel, child: Pressable(onTap: onTap, scale: 0.99, child: child));
}

/// White button for the inside of a [HeroCard].
class HeroButton extends StatelessWidget {
  const HeroButton(this.label, {super.key, required this.onTap, this.icon});

  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF0A4FE0);
    return Semantics(
      button: true,
      child: Pressable.builder(
        onTap: onTap,
        builder: (context, down) => Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: down ? const Color(0xFFD9E4F7) : const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, size: 19, color: ink, textDirection: TextDirection.ltr), const SizedBox(width: 9)],
            Flexible(
              child: Text(label,
                  textAlign: TextAlign.center,
                  style: AppTheme.f(18, weight: FontWeight.w500, color: ink, height: 1.35)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _HeroPainter extends CustomPainter {
  _HeroPainter(this.gc, this.direction, this.plated);

  final GymColors gc;
  final TextDirection direction;
  final bool plated;

  @override
  void paint(Canvas canvas, Size size) {
    final rtl = direction == TextDirection.rtl;
    double at(double fromEnd) => rtl ? fromEnd : size.width - fromEnd;

    paintCarbon(canvas, Offset.zero & size, const Color(0x0BFFFFFF), fade: false);

    // Stays inside HeroCard.wordless as far as contrast needs it.
    final light = Offset(at(28), 22);
    canvas.drawCircle(
      light,
      104,
      Paint()
        ..shader = ui.Gradient.radial(
          light,
          104,
          [gc.heroGlow.withValues(alpha: 0.85), gc.heroGlow.withValues(alpha: 0.26), gc.heroGlow.withValues(alpha: 0)],
          const [0, 0.45, 1],
        ),
    );

    if (plated) _plate(canvas, at);

    final edge = Paint()
      ..shader = ui.Gradient.linear(
          Offset.zero, const Offset(0, 16), [gc.heroEdge, gc.heroEdge.withValues(alpha: 0)])
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, 16));
    canvas.drawRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.5), const Radius.circular(20)), edge);
    canvas.restore();
  }

  void _plate(Canvas canvas, double Function(double) at) {
    final plate = Offset(at(59), 67);
    void groove(double r, double width, double alpha) => canvas.drawCircle(
        plate,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..shader = ui.Gradient.linear(Offset(at(60), 0), Offset(at(HeroCard.wordless + 18), 0),
              [Color.fromRGBO(255, 255, 255, alpha), Color.fromRGBO(255, 255, 255, alpha * 0.25)]));
    groove(97, 7, 0.24);
    for (final r in const [82.0, 73.5, 65.0, 56.5]) {
      groove(r, 2, 0.12);
    }
    groove(38, 6, 0.25);
    groove(13, 5, 0.3);
  }

  @override
  bool shouldRepaint(_HeroPainter old) =>
      old.gc != gc || old.direction != direction || old.plated != plated;
}

/// Tile, title, small line, action; a bar below when there is something to count.
class LookRow extends StatelessWidget {
  const LookRow({
    super.key,
    required this.title,
    this.subtitle,
    this.tile,
    this.action,
    this.progress,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(vertical: 11),
  });

  final String title;
  final String? subtitle;

  /// Normally an [IconTile].
  final Widget? tile;

  /// Normally an [ActionPill]; also a switch or a chevron.
  final Widget? action;
  final double? progress;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final under = action != null && lookRoomy(context);
    final body = ConstrainedBox(
      constraints: BoxConstraints(minHeight: onTap == null ? 0 : 44),
      child: Padding(
        padding: padding,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (tile != null) ...[tile!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTheme.f(17, weight: FontWeight.w500, color: gc.text, height: 1.4)),
                  if (subtitle != null)
                    Text(subtitle!,
                        style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.45)),
                ],
              ),
            ),
            if (action != null && !under) ...[
              const SizedBox(width: 10),
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 150), child: action),
            ],
          ]),
          if (under) ...[
            const SizedBox(height: 6),
            Align(alignment: AlignmentDirectional.centerEnd, child: action),
          ],
          if (progress != null) ...[const SizedBox(height: 10), LookBar(progress!)],
        ]),
      ),
    );
    if (onTap == null) return body;
    return Semantics(button: true, child: Pressable(onTap: onTap, scale: 0.985, child: body));
  }
}

/// A row that opens another page: tile, name, sometimes a value, arrow.
class LookLink extends StatelessWidget {
  const LookLink(this.label, this.onTap,
      {super.key, required this.icon, this.subject = LookSubject.training, this.value = ''});

  final String label;
  final VoidCallback onTap;
  final IconData icon;
  final LookSubject subject;
  final String value;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Semantics(
      button: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(children: [
            IconTile(subject, icon: icon, size: 34),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: AppTheme.f(16, weight: FontWeight.w400, color: gc.text, height: 1.5))),
            if (value.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(value, style: AppTheme.f(14, weight: FontWeight.w400, color: gc.textSecondary)),
            ],
            const SizedBox(width: 8),
            Icon(rtl ? PhosphorIconsRegular.caretLeft : PhosphorIconsRegular.caretRight,
                size: 15, color: gc.textTertiary, textDirection: TextDirection.ltr),
          ]),
        ),
      ),
    );
  }
}

/// One card holding several [LookRow]s with hairlines between them.
class LookGroup extends StatelessWidget {
  const LookGroup(this.children, {super.key, this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 5)});

  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => SoftCard(
        padding: padding,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(height: 1, child: ColoredBox(color: context.gc.hairline)),
            children[i],
          ],
        ]),
      );
}

/// A choice the coach offers, with one pill to take it.
class OptionCard extends StatelessWidget {
  const OptionCard({
    super.key,
    required this.title,
    required this.actionLabel,
    required this.onPick,
    this.detail,
    this.subject = LookSubject.coach,
    this.icon,
    this.picked = false,
  });

  final String title;
  final String? detail;
  final String actionLabel;

  /// Null once the choice is closed.
  final VoidCallback? onPick;
  final LookSubject subject;
  final IconData? icon;
  final bool picked;

  @override
  Widget build(BuildContext context) => SoftCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        borderColor: picked ? context.gc.accent : null,
        child: LookRow(
          padding: EdgeInsets.zero,
          tile: IconTile(subject, icon: icon),
          title: title,
          subtitle: detail,
          action: ActionPill(actionLabel, onTap: onPick, semanticLabel: '$actionLabel: $title'),
        ),
      );
}

/// "Done, take it back": what changed, with undo.
class DoneCard extends StatelessWidget {
  const DoneCard({super.key, required this.title, required this.undoLabel, required this.onUndo, this.detail});

  final String title;
  final String? detail;
  final String undoLabel;

  /// Null when it can no longer be undone; the pill goes away then.
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          gradient: context.gc.doneGradient,
          child: LookRow(
            padding: EdgeInsets.zero,
            tile: const IconTile(LookSubject.done),
            title: title,
            subtitle: detail,
            action: onUndo == null
                ? null
                : ActionPill(undoLabel, onTap: onUndo, semanticLabel: '$undoLabel: $title'),
          ),
        ),
      );
}

/// A line the page has to say: something happened, something waits. [danger] only for health and data.
class LookNotice extends StatelessWidget {
  const LookNotice(
    this.text, {
    super.key,
    required this.icon,
    this.danger = false,
    this.action,
    this.onAction,
    this.onClose,
    this.closeLabel,
  });

  final String text;
  final IconData icon;
  final bool danger;
  final String? action;
  final VoidCallback? onAction;
  final VoidCallback? onClose;
  final String? closeLabel;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
      constraints: const BoxConstraints(minHeight: 48),
      decoration: BoxDecoration(
        color: danger ? Color.alphaBlend(gc.danger.withValues(alpha: 0.14), gc.bgRaised) : gc.bgRaised,
        borderRadius: BorderRadius.circular(16),
        border: gc.cardBorder,
      ),
      child: Row(children: [
        Icon(icon, size: 20, color: danger ? gc.danger : gc.accent, textDirection: TextDirection.ltr),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(text, style: AppTheme.f(14, weight: FontWeight.w400, color: gc.text, height: 1.6)),
            ),
            if (action != null) LinkButton(action!, onTap: onAction ?? () {}, size: 14),
          ]),
        ),
        if (onClose != null)
          IconButton(
            tooltip: closeLabel,
            onPressed: onClose,
            icon: Icon(PhosphorIconsRegular.x, size: 17, color: gc.textSecondary),
          )
        else
          const SizedBox(width: 8),
      ]),
    );
  }
}
