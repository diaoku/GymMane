import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/workout.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/look.dart';
import 'set_kind.dart';

/// Small tag for warm-up, drop, failure, rest-pause and cluster. Nothing for a normal set.
class SetTag extends StatelessWidget {
  const SetTag(this.kind, {super.key, this.short = false});

  final SetKind kind;

  /// Only the letter (W, D, F, RP, C), for tight tables.
  final bool short;

  @override
  Widget build(BuildContext context) {
    if (kind == SetKind.normal) return const SizedBox.shrink();
    final tone = setKindColor(context.gc, kind);
    return Semantics(
      label: setKindLabel(kind),
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 24),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: context.gc.isDark ? 0.16 : 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(short ? setKindTag(kind) : setKindLabel(kind),
            softWrap: false,
            textAlign: TextAlign.center,
            style: AppTheme.f(12, weight: FontWeight.w500, color: tone, height: 1.5)),
      ),
    );
  }
}

/// Where an exercise stands in its superset.
enum RailPart {
  first,
  middle,
  last;

  static RailPart of(int index, int count) =>
      index == 0 ? first : (index == count - 1 ? last : middle);
}

/// The coloured bracket beside one exercise of a superset. Built per item, so it also works in a
/// lazy or reorderable list; the pieces meet when nothing stands between them. [gap] is the space
/// under the item and belongs to the rail.
class SupersetRail extends StatelessWidget {
  const SupersetRail({super.key, required this.part, required this.child, this.gap = 8, this.active = false});

  final RailPart part;
  final Widget child;
  final double gap;

  /// The exercise it is the turn of.
  final bool active;

  static const width = 18.0;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final space = part == RailPart.last ? 0.0 : gap;
    return CustomPaint(
      painter: _RailPainter(part, space, gc.superset, gc.bg, active, Directionality.of(context)),
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: width, bottom: space),
        child: child,
      ),
    );
  }
}

class _RailPainter extends CustomPainter {
  _RailPainter(this.part, this.gap, this.color, this.hole, this.active, this.direction);

  final RailPart part;
  final double gap;
  final Color color;
  final Color hole;
  final bool active;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final rtl = direction == TextDirection.rtl;
    double x(double v) => rtl ? size.width - v : v;
    const line = 5.0, bend = 9.0, tick = 13.0, inset = 14.0;
    final bottom = size.height - gap;
    final path = Path();
    if (part == RailPart.first) {
      path
        ..moveTo(x(tick), inset)
        ..quadraticBezierTo(x(line), inset, x(line), inset + bend)
        ..lineTo(x(line), size.height);
    } else if (part == RailPart.last) {
      path
        ..moveTo(x(line), 0)
        ..lineTo(x(line), bottom - inset - bend)
        ..quadraticBezierTo(x(line), bottom - inset, x(tick), bottom - inset);
    } else {
      path
        ..moveTo(x(line), 0)
        ..lineTo(x(line), size.height);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.butt);
    final dot = Offset(x(line), bottom / 2);
    canvas.drawCircle(dot, active ? 6 : 5, Paint()..color = color);
    if (!active) canvas.drawCircle(dot, 2.4, Paint()..color = hole);
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.part != part ||
      old.gap != gap ||
      old.color != color ||
      old.hole != hole ||
      old.active != active ||
      old.direction != direction;
}

/// Exercises done back to back: a small heading and the bracket that ties them together.
class SupersetGroup extends StatelessWidget {
  const SupersetGroup({super.key, required this.label, required this.children, this.detail, this.active, this.gap = 8});

  /// "Superset", "Giant set": the page passes the translated word.
  final String label;

  /// Behind the heading, for example "round 2 of 3".
  final String? detail;
  final List<Widget> children;
  final int? active;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(PhosphorIconsBold.link, size: 15, color: gc.superset, textDirection: TextDirection.ltr),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(label,
                    style: AppTheme.f(14, weight: FontWeight.w500, color: gc.superset, height: 1.4)),
                ),
              ]),
              if (detail != null)
                Text(detail!,
                    style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.4)),
            ]),
          ),
        ),
        for (var i = 0; i < children.length; i++)
          SupersetRail(
            part: RailPart.of(i, children.length),
            gap: gap,
            active: active == i,
            child: children[i],
          ),
      ]),
    );
  }
}
