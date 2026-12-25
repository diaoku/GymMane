import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/workout.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/look.dart';
import 'look_bits.dart';
import 'look_sets.dart';
import 'set_kind.dart';
import 'ui_kit.dart';

/// A number with its word: 4 sets, 8 reps, 100 kg. Leave [value] empty for words alone ("body weight").
class LookStat {
  const LookStat(this.value, this.label);

  final String value;
  final String label;
}

final _letters = RegExp(r'[A-Za-z\u0621-\u064A\u0671-\u06D3]');

/// A bare number is read left to right in every language. One with a word in it ("3 of 20") follows the
/// text, or its numbers would change places.
TextDirection? numberDirection(String value) => _letters.hasMatch(value) ? null : TextDirection.ltr;

/// Two to four numbers side by side in equal columns, everywhere in the same order:
/// exercises, sets, minutes. For the inside of a [SoftCard] or a HeroCard.
class StatRow extends StatelessWidget {
  const StatRow(this.stats, {super.key, this.onHero = false});

  final List<LookStat> stats;
  final bool onHero;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final line = BorderSide(color: onHero ? const Color(0x38FFFFFF) : gc.hairline);
    return Row(children: [
      for (var i = 0; i < stats.length; i++)
        Expanded(
          child: MergeSemantics(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: i == 0 ? null : BoxDecoration(border: BorderDirectional(start: line)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _fit(Text(stats[i].value,
                    textDirection: numberDirection(stats[i].value),
                    style: AppTheme.f(25,
                        weight: FontWeight.w500, color: onHero ? gc.onHero : gc.text, height: 1.4))),
                _fit(Text(stats[i].label,
                    style: AppTheme.f(13,
                        weight: FontWeight.w400,
                        color: onHero ? gc.onHeroSoft : gc.textSecondary,
                        height: 1.5))),
              ]),
            ),
          ),
        ),
    ]);
  }
}

Widget _fit(Widget child, [AlignmentGeometry alignment = Alignment.center]) =>
    FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: child);

/// Top line of the live page: which exercise it is, the clock, the way out. All three on the page
/// margins, although the way out has a 44 px tap area.
class LiveTopRow extends StatelessWidget {
  const LiveTopRow({
    super.key,
    required this.step,
    required this.clock,
    required this.endLabel,
    required this.onEnd,
    this.onStep,
    this.stepHint,
    this.beside,
  });

  /// "Exercise 1 of 6".
  final String step;
  final String clock;
  final String endLabel;
  final VoidCallback onEnd;

  /// Opens the list of all exercises; [stepHint] says so to a screen reader.
  final VoidCallback? onStep;
  final String? stepHint;

  /// Before the clock, for example the pulse.
  final Widget? beside;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final roomy = lookRoomy(context);
    return Row(children: [
      Expanded(
        flex: roomy ? 5 : 1,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: onStep == null
              ? _fit(InfoPill(step))
              : Semantics(
                  button: true,
                  onTapHint: stepHint,
                  child: Pressable(
                    onTap: onStep,
                    scale: 0.96,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Center(widthFactor: 1, heightFactor: 1, child: _fit(InfoPill(step))),
                    ),
                  ),
                ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          ?beside,
          Text(clock,
              textDirection: TextDirection.ltr,
              style: AppTheme.f(15, weight: FontWeight.w400, color: gc.textSecondary, height: 1.4)),
        ]),
      ),
      Expanded(
        flex: roomy ? 3 : 1,
        child: Semantics(
          button: true,
          child: Pressable(
            onTap: onEnd,
            scale: 0.96,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: AlignmentDirectional.centerEnd,
              child: Text(endLabel,
                  style: AppTheme.f(16, weight: FontWeight.w400, color: gc.pillText, height: 1.4)),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// One exercise of a plan: its number, its name, then sets, reps and weight in fixed columns that
/// stand under those of the next row. Put several into a LookGroup.
class PlanRow extends StatelessWidget {
  const PlanRow({
    super.key,
    required this.number,
    required this.title,
    required this.values,
    this.tag,
    this.below,
    this.onTap,
    this.open,
  });

  final String number;
  final String title;

  /// For a row that opens and closes; null when it does not. Draws a small arrow.
  final bool? open;

  /// Normally three: sets, reps, weight. Empty while [below] shows every set.
  final List<LookStat> values;

  /// Behind the name, for example a [SetTag].
  final Widget? tag;

  /// Opened row, for example a [SetTable] when the sets differ.
  final Widget? below;
  final VoidCallback? onTap;

  static const badge = 30.0;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final roomy = lookRoomy(context);
    final head = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: badge,
        height: badge,
        padding: const EdgeInsets.all(4),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: gc.pillFill, borderRadius: BorderRadius.circular(9)),
        child: _fit(Text(number, style: AppTheme.f(16, weight: FontWeight.w500, color: gc.pillText, height: 1.3))),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(title, style: AppTheme.f(17, weight: FontWeight.w500, color: gc.text, height: 1.6)),
            ?tag,
          ]),
          if (values.isNotEmpty) const SizedBox(height: 4),
          if (values.isNotEmpty) Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final v in values)
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: _fit(_value(gc, v, roomy), AlignmentDirectional.centerStart),
                ),
              ),
          ]),
        ]),
      ),
      if (open != null)
        Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Icon(open! ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown, size: 15, color: gc.textTertiary),
        ),
    ]);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (onTap == null)
          MergeSemantics(child: head)
        else
          Semantics(button: true, expanded: open, child: Pressable(onTap: onTap, scale: 0.985, child: head)),
        if (below != null) ...[const SizedBox(height: 10), below!],
      ]),
    );
  }

  // Number and word are two texts: in one string a decimal weight can change places with its unit.
  Widget _value(GymColors gc, LookStat v, bool roomy) {
    final word = Text(v.label,
        style: AppTheme.f(v.value.isEmpty ? 15 : 13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.5));
    if (v.value.isEmpty) return word;
    final number = Text(v.value,
        textDirection: numberDirection(v.value),
        style: AppTheme.f(17, weight: FontWeight.w500, color: gc.text, height: 1.4));
    if (roomy) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [number, word]);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [number, const SizedBox(width: 4), word],
    );
  }
}

/// One line of a [SetTable].
class SetEntry {
  const SetEntry({
    required this.weight,
    required this.reps,
    this.number = '',
    this.kind = SetKind.normal,
    this.done = false,
    this.current = false,
    this.planned = false,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.onEnd,
    this.wrap,
  });

  final VoidCallback? onLongPress;

  /// Instead of the tick at the end; [onEnd] is a tap on that place.
  final Widget? trailing;
  final VoidCallback? onEnd;

  /// Around the finished row, for example to swipe it away.
  final Widget Function(Widget row)? wrap;

  /// In a plan nothing is done yet and no set is dimmed.
  final bool planned;

  /// Empty for warm-ups and drops, which show their tag instead.
  final String number;
  final String weight;
  final String reps;
  final SetKind kind;
  final bool done;
  final bool current;
  final VoidCallback? onTap;
}

/// The sets of one exercise under headings: done ones ticked, the current one framed, coming ones
/// dim. A drop hangs under the set above it. Stands in a [SoftCard] with 12 px padding.
class SetTable extends StatelessWidget {
  const SetTable({
    super.key,
    required this.setHead,
    required this.weightHead,
    required this.repsHead,
    required this.doneLabel,
    required this.sets,
  });

  final String setHead;

  /// With the unit: "weight (kg)".
  final String weightHead;
  final String repsHead;

  /// Read out for a finished set.
  final String doneLabel;
  final List<SetEntry> sets;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _table(context, lookRoomy(context) || box.maxWidth < 280));

  /// [tight]: a small phone or large text, where the tags need a larger share of the width.
  Widget _table(BuildContext context, bool tight) {
    final gc = context.gc;
    final tagged = sets.any((s) => s.kind != SetKind.normal);
    // With tags the numbers keep a slot of their own, or each tag would push its number elsewhere.
    final slot = MediaQuery.textScalerOf(context).scale(22).clamp(22.0, 34.0);
    final inset = tagged ? 8.0 : 0.0; // off the frame of the current set
    final flex = !tagged ? const [7, 12, 12] : (tight ? const [17, 10, 8] : const [13, 12, 11]);
    Widget line(Widget a, Widget b, Widget c, Widget? end) => Row(children: [
          Expanded(flex: flex[0], child: tagged ? a : _fit(a)),
          const SizedBox(width: 6),
          Expanded(flex: flex[1], child: _fit(b)),
          const SizedBox(width: 6),
          Expanded(flex: flex[2], child: _fit(c)),
          SizedBox(width: tight ? 28 : 40, child: end),
        ]);
    Widget head(String s) =>
        Text(s, style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary, height: 1.5));

    Widget row(SetEntry s) {
      final ink = s.done || s.current || s.planned ? gc.text : gc.textTertiary;
      final drop = s.kind == SetKind.drop;
      Widget amount(String v) => Text(v,
          textDirection: numberDirection(v),
          style: AppTheme.f(drop ? 17 : 20, weight: FontWeight.w500, color: ink, height: 1.4));
      final name = !tagged
          ? amount(s.number)
          : Row(children: [
              SizedBox(
                width: slot,
                height: drop ? 24 : null,
                child: s.number.isNotEmpty
                    ? _fit(amount(s.number))
                    : drop
                        ? CustomPaint(painter: _ElbowPainter(gc.info, Directionality.of(context)))
                        : null,
              ),
              const SizedBox(width: 6),
              Expanded(child: _fit(SetTag(s.kind), AlignmentDirectional.centerStart)),
            ]);
      final box = Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: EdgeInsetsDirectional.fromSTEB(inset, 4, 0, 4),
        // The frame is there for every row, or the numbers would jump when the set changes.
        decoration: BoxDecoration(
          color: s.current ? gc.currentRow : null,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: s.current ? gc.accent : const Color(0x00000000), width: 1.5),
        ),
        child: line(
          name,
          amount(s.weight),
          amount(s.reps),
          s.trailing ??
              (s.done
                  ? Icon(PhosphorIconsBold.check, size: 22, color: gc.sage, textDirection: TextDirection.ltr)
                  : null),
        ),
      );
      final kind = s.kind == SetKind.normal ? '' : ' ${setKindLabel(s.kind)}';
      final framed = Semantics(
        label: '$setHead ${s.number}$kind, $weightHead ${s.weight}, $repsHead ${s.reps}${s.done ? ', $doneLabel' : ''}',
        selected: s.current,
        button: s.onTap != null,
        onTap: s.onTap,
        onLongPress: s.onLongPress,
        excludeSemantics: true,
        child: s.onTap == null
            ? box
            : Builder(
                builder: (row) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (tap) {
                    final width = row.size?.width ?? 0, x = tap.localPosition.dx;
                    final fromEnd = Directionality.of(row) == TextDirection.rtl ? x : width - x;
                    (fromEnd < _endWidth ? s.onEnd ?? s.onTap! : s.onTap!)();
                  },
                  onLongPress: s.onLongPress,
                  child: box,
                ),
              ),
      );
      return s.wrap?.call(framed) ?? framed;
    }

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ExcludeSemantics(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(inset + 1.5, 0, 1.5, 0),
          child: line(
              tagged
                  ? _fit(
                      ConstrainedBox(
                          constraints: BoxConstraints(minWidth: slot),
                          child: Center(widthFactor: 1, child: head(setHead))),
                      AlignmentDirectional.centerStart)
                  : head(setHead),
              head(weightHead),
              head(repsHead),
              null),
        ),
      ),
      for (final s in sets) row(s),
    ]);
  }
}

/// Width at the end of a row that belongs to [SetEntry.onEnd]. The whole height of the row counts, so the
/// place is easy to hit without making the row higher.
const _endWidth = 48.0;

/// From the set above, down and into the drop.
class _ElbowPainter extends CustomPainter {
  _ElbowPainter(this.color, this.direction);

  final Color color;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final rtl = direction == TextDirection.rtl;
    double x(double v) => rtl ? size.width - v : v;
    final y = size.height / 2;
    canvas.drawPath(
        Path()
          ..moveTo(x(11), -6)
          ..lineTo(x(11), y - 6)
          ..quadraticBezierTo(x(11), y, x(17), y)
          ..lineTo(x(size.width), y),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_ElbowPainter old) => old.color != color || old.direction != direction;
}
