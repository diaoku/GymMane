import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/look.dart';
import 'ui_kit.dart';

Duration lookMotion(BuildContext context, [int ms = 320]) =>
    Duration(milliseconds: (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ? 0 : ms);

/// True when text is so large that a row has to put its action under the text.
bool lookRoomy(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) > 20.5;

/// Large page title. [ring] sits at the far end (a ChatButton or a [ProgressRing]), [leading] (icon
/// tile, app icon) before the text.
class LookTitle extends StatelessWidget {
  const LookTitle(
    this.title, {
    super.key,
    this.subtitle,
    this.leading,
    this.ring,
    this.size = 34,
    this.live = false,
  });

  final String title;
  final String? subtitle;

  /// The small line says where one is right now ("set 3 of 4"): larger and blue.
  final bool live;
  final Widget? leading;
  final Widget? ring;
  final double size;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Row(children: [
      if (leading != null) ...[leading!, const SizedBox(width: 12)],
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(
            header: true,
            child: Text(title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.f(size, weight: FontWeight.w700, color: gc.text, height: 1.35)),
          ),
          if (subtitle != null)
            Text(subtitle!,
                style: live
                    ? AppTheme.f(18, weight: FontWeight.w500, color: gc.pillText, height: 1.45)
                    : AppTheme.f(14.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.45)),
        ]),
      ),
      if (ring != null) ...[const SizedBox(width: 12), ring!],
    ]);
  }
}

/// Small heading over a card. Brings its own space above and below.
class LookSection extends StatelessWidget {
  const LookSection(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(2, 18, 2, 8),
        child: Semantics(
          header: true,
          child: Text(text,
              style: AppTheme.f(15, weight: FontWeight.w400, color: context.gc.textSecondary, height: 1.4)),
        ),
      );
}

/// Coloured rounded square with a white icon. The subject decides the colour everywhere.
class IconTile extends StatelessWidget {
  const IconTile(this.subject, {super.key, this.icon, this.size = 42, this.round = false});

  final LookSubject subject;
  final IconData? icon;
  final double size;
  final bool round;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: subject.gradient,
          borderRadius: BorderRadius.circular(round ? size / 2 : size * 0.29),
          border: const Border(top: BorderSide(color: Color(0x59FFFFFF))),
        ),
        child: Icon(icon ?? subject.icon, size: size * 0.52, color: const Color(0xFFFFFFFF), textDirection: TextDirection.ltr),
      );
}

/// Says where one is ("exercise 1 of 6"). Looks like a pill, does nothing.
class InfoPill extends StatelessWidget {
  const InfoPill(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(color: context.gc.pillFill, borderRadius: BorderRadius.circular(100)),
        child: Text(label,
            style: AppTheme.f(14, weight: FontWeight.w400, color: context.gc.pillText, height: 1.4)),
      );
}

/// Small blue pill for the one action of a row. Looks small, but answers to a 44 px area.
/// All pills under each other need one width: give every row the same [minWidth] when a label is long.
class ActionPill extends StatelessWidget {
  const ActionPill(this.label,
      {super.key, required this.onTap, this.icon, this.semanticLabel, this.minWidth = 84});

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  /// Says what the row is about, for screen readers: "add a glass of water".
  final String? semanticLabel;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final ink = onTap == null ? gc.textTertiary : gc.pillText;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      onTap: semanticLabel == null ? null : onTap,
      child: Pressable.builder(
        onTap: onTap,
        scale: 0.94,
        builder: (context, down) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              constraints: BoxConstraints(minWidth: MediaQuery.textScalerOf(context).scale(minWidth)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: onTap == null ? gc.buttonOff : (down ? gc.pressed(gc.pillFill) : gc.pillFill),
                borderRadius: BorderRadius.circular(100),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                if (icon != null) ...[Icon(icon, size: 15, color: ink, textDirection: TextDirection.ltr), const SizedBox(width: 5)],
                Flexible(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.f(14, weight: FontWeight.w400, color: ink, height: 1.4)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A sentence the person can tap instead of typing.
class SuggestionChip extends StatelessWidget {
  const SuggestionChip(this.label, {super.key, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Semantics(
      button: true,
      child: Pressable.builder(
        onTap: onTap,
        scale: 0.95,
        builder: (context, down) => Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: down ? gc.pressed(gc.buttonSecond) : gc.buttonSecond,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17, color: gc.accent, textDirection: TextDirection.ltr),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label, style: AppTheme.f(14, weight: FontWeight.w400, color: gc.text, height: 1.4)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Progress from 0 to 1, filled from the reading side.
class LookBar extends StatelessWidget {
  const LookBar(this.value, {super.key, this.height = 6, this.subject, this.semanticLabel});

  final double value;
  final double height;

  /// Blue when null; a subject only where several bars have to be told apart.
  final LookSubject? subject;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final to = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    final shape = BorderRadius.circular(height);
    final s = subject;
    return Semantics(
      label: semanticLabel,
      value: '${(to * 100).round()}%',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(color: gc.progressTrack, borderRadius: shape),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: to),
            duration: lookMotion(context),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: v,
              child: v == 0
                  ? null
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: shape,
                        gradient: LinearGradient(
                          begin: AlignmentDirectional.centerStart,
                          end: AlignmentDirectional.centerEnd,
                          colors: s == null ? gc.progress : [s.top, s.bottom],
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One piece per set: full, part of the current one, empty.
class SetProgress extends StatelessWidget {
  const SetProgress(this.parts, {super.key, this.height = 6, this.semanticLabel});

  final List<double> parts;
  final double height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
        label: semanticLabel,
        excludeSemantics: true,
        child: Row(children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0) SizedBox(width: parts.length > 8 ? 3 : 6),
            Expanded(child: LookBar(parts[i], height: height)),
          ],
        ]),
      );
}

class ProgressRing extends StatelessWidget {
  const ProgressRing(
    this.value, {
    super.key,
    this.text,
    this.caption,
    this.size = 56,
    this.stroke = 6,
    this.center,
  });

  final double value;
  final String? text;
  final String? caption;
  final double size;
  final double stroke;

  /// Instead of [text], for an icon.
  final Widget? center;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final to = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    return MergeSemantics(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox.square(
          dimension: size,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: to),
            duration: lookMotion(context, 420),
            curve: Curves.easeOutCubic,
            builder: (context, v, child) => CustomPaint(
              painter: _RingPainter(v, gc.progress, gc.progressTrack, stroke),
              child: child,
            ),
            child: Padding(
              padding: EdgeInsets.all(stroke + 5),
              child: Center(
                child: center ??
                    FittedBox(
                      child: Text(text ?? '', style: AppTheme.f(17, weight: FontWeight.w500, color: gc.text, height: 1.2)),
                    ),
              ),
            ),
          ),
        ),
        if (caption != null)
          Text(caption!, style: AppTheme.f(12, weight: FontWeight.w400, color: gc.textSecondary, height: 1.4)),
      ]),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.colors, this.track, this.stroke);

  final double value;
  final List<Color> colors;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(rect, paint..color = track);
    if (value <= 0) return;
    // The round start cap reaches back over 12 o'clock; the sweep starts before it to keep one colour.
    final cap = stroke / rect.width;
    paint
      ..color = const Color(0xFFFFFFFF)
      ..shader = SweepGradient(
        colors: colors,
        stops: [0, math.max(value, 0.05)],
        transform: GradientRotation(-math.pi / 2 - cap * 1.6),
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, math.max(value, 0.005) * 2 * math.pi, false, paint);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.colors != colors || old.track != track || old.stroke != stroke;
}

/// The number a page is about. Always left to right, shrinks instead of wrapping.
class BigNumber extends StatelessWidget {
  const BigNumber(this.value, {super.key, this.size = 46, this.unit});

  final String value;
  final double size;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final number = ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: gc.numberInk,
      ).createShader(r),
      child: Text(value,
          textDirection: TextDirection.ltr,
          maxLines: 1,
          style: AppTheme.f(size, weight: FontWeight.w500, color: gc.text, height: 1.25)),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: unit == null
          ? number
          : Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                number,
                const SizedBox(width: 6),
                Text(unit!, style: AppTheme.f(size * 0.34, weight: FontWeight.w400, color: gc.textSecondary)),
              ],
            ),
    );
  }
}

/// Plus or minus on the live page, big enough for a sweaty thumb.
class StepButton extends StatelessWidget {
  const StepButton.plus({super.key, required this.onTap, required this.semanticLabel, this.width = 52, this.height = 52})
      : _plus = true;
  const StepButton.minus({super.key, required this.onTap, required this.semanticLabel, this.width = 52, this.height = 52})
      : _plus = false;

  final VoidCallback? onTap;
  final String semanticLabel;
  final double width;
  final double height;
  final bool _plus;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      child: Pressable.builder(
        onTap: onTap,
        scale: 0.92,
        builder: (context, down) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: onTap == null ? gc.buttonOff : (down ? gc.pressed(gc.buttonSecond) : gc.buttonSecond),
            borderRadius: BorderRadius.circular(14),
          ),
          child: CustomPaint(painter: _SignPainter(_plus, onTap == null ? gc.textTertiary : gc.pillText)),
        ),
      ),
    );
  }
}

class _SignPainter extends CustomPainter {
  _SignPainter(this.plus, this.color);

  final bool plus;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final p = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c.translate(-7.5, 0), c.translate(7.5, 0), p);
    if (plus) canvas.drawLine(c.translate(0, -7.5), c.translate(0, 7.5), p);
  }

  @override
  bool shouldRepaint(_SignPainter old) => old.plus != plus || old.color != color;
}

/// Minus, big number with its word below, plus. Minus is left and plus right in every language.
class NumberStepper extends StatelessWidget {
  const NumberStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
    required this.minusLabel,
    required this.plusLabel,
    this.onEdit,
    this.numberSize = 46,
  });

  final String label;
  final String value;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final String minusLabel;
  final String plusLabel;

  /// Tap on the number, to type it.
  final VoidCallback? onEdit;
  final double numberSize;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Row(textDirection: TextDirection.ltr, children: [
      StepButton.minus(onTap: onMinus, semanticLabel: minusLabel),
      Expanded(
        child: Semantics(
          button: onEdit != null,
          label: label,
          value: value,
          excludeSemantics: true,
          onTap: onEdit,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onEdit,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                BigNumber(value, size: numberSize),
                Text(label,
                    textAlign: TextAlign.center,
                    textDirection: Directionality.of(context),
                    style: AppTheme.f(14, weight: FontWeight.w400, color: gc.textSecondary, height: 1.4)),
              ]),
            ),
          ),
        ),
      ),
      StepButton.plus(onTap: onPlus, semanticLabel: plusLabel),
    ]);
  }
}
