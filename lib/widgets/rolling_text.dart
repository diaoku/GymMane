import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/calendar.dart';

final _digitCells = <(TextStyle, double), double>{};

double digitCell(TextStyle style, TextScaler scaler) {
  if (_digitCells.length > 48) _digitCells.clear();
  return _digitCells.putIfAbsent((style, scaler.scale(100)), () {
    var widest = 0.0;
    for (var d = 0; d < 10; d++) {
      final p = TextPainter(
        text: TextSpan(text: '$d', style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      if (p.width > widest) widest = p.width;
      p.dispose();
    }
    return widest.ceilToDouble();
  });
}

/// The width of each digit's cell in [text]. Digits normally share the widest one. Persian digits differ so much that
/// a shared width tears a number apart, so there each takes its own, except in a running clock, which must not shake.
double Function(String digit) digitCells(String text, TextStyle style, TextScaler scaler) {
  if (!jalaliCalendar || text.contains(':')) {
    final cell = digitCell(style, scaler);
    return (_) => cell;
  }
  if (_ownCells.length > 480) _ownCells.clear();
  return (digit) => _ownCells.putIfAbsent((digit, style, scaler.scale(100)), () {
        final p = TextPainter(
          text: TextSpan(text: digit, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout();
        final width = p.width;
        p.dispose();
        return width;
      });
}

final _isolates = RegExp('[\u2066-\u2069]');

/// The characters to roll. The row runs left to right anyway, so the direction marks of [amountText] are left out.
List<String> rollingChars(String text) => text.replaceAll(_isolates, '').characters.toList();

/// Persian letters join up and run right to left, so a text with words in it cannot be taken apart into characters.
final _words = RegExp('[\u0621-\u064A\u067E-\u06D3]');

final _ownCells = <(String, TextStyle, double), double>{};

class RollingText extends StatefulWidget {
  const RollingText(
    this.text, {
    super.key,
    required this.style,
    this.duration = const Duration(milliseconds: 420),
    this.countsDown,
    this.textAlign = TextAlign.left,
  });

  final String text;
  final TextStyle style;
  final Duration duration;
  final bool? countsDown;
  final TextAlign textAlign;

  @override
  State<RollingText> createState() => _RollingTextState();
}

class _RollingTextState extends State<RollingText> {
  static const _burst = Duration(milliseconds: 180);

  bool _up = true;
  bool _rapid = false;
  DateTime? _changedAt;

  static double? _numeric(String s) {
    final digits = s.replaceAll(RegExp(r'[,٫]'), '.').replaceAll(RegExp(r'[^0-9.]'), '');
    return digits.isEmpty ? null : double.tryParse(digits);
  }

  @override
  void didUpdateWidget(RollingText old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text) return;
    final now = DateTime.now();
    _rapid = _changedAt != null && now.difference(_changedAt!) < _burst;
    _changedAt = now;
    final forced = widget.countsDown;
    if (forced != null) {
      _up = !forced;
      return;
    }
    final a = _numeric(old.text), b = _numeric(widget.text);
    if (a != null && b != null && a != b) _up = b > a;
  }

  @override
  Widget build(BuildContext context) {
    if (jalaliCalendar && _words.hasMatch(widget.text)) {
      return Text(widget.text, style: widget.style, textAlign: widget.textAlign, textDirection: TextDirection.rtl);
    }
    final chars = rollingChars(widget.text);
    final n = chars.length;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final scaler = MediaQuery.textScalerOf(context);
    final line = scaler.scale(widget.style.fontSize ?? 14) * (widget.style.height ?? 1.2);
    final cell = digitCells(widget.text, widget.style, scaler);
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < n; i++)
          _RollingChar(
            key: ValueKey(n - i),
            char: chars[i],
            style: widget.style,
            up: _up,
            duration: reduce || _rapid ? Duration.zero : widget.duration,
            solo: _rapid,
            line: line,
            width: _isDigit(chars[i]) ? cell(chars[i]) : null,
          ),
      ],
    );
    return Semantics(
      label: widget.text,
      excludeSemantics: true,
      child: AnimatedSize(
        duration: reduce || _rapid ? const Duration(milliseconds: 1) : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: switch (widget.textAlign) {
          TextAlign.right || TextAlign.end => Alignment.centerRight,
          TextAlign.center => Alignment.center,
          _ => Alignment.centerLeft,
        },
        child: Directionality(textDirection: TextDirection.ltr, child: row),
      ),
    );
  }

  static bool _isDigit(String c) => c.length == 1 && c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
}

class _RollingChar extends StatelessWidget {
  const _RollingChar({
    super.key,
    required this.char,
    required this.style,
    required this.up,
    required this.duration,
    required this.line,
    this.solo = false,
    this.width,
  });

  final String char;
  final TextStyle style;
  final bool up;
  final Duration duration;
  final double line;
  final bool solo;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: SizedBox(
        height: line,
        width: width,
        child: AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [if (!solo) ...previous, ?current],
          ),
          transitionBuilder: (child, animation) {
            final incoming = (child.key as ValueKey?)?.value == char;
            final from = incoming ? (up ? 0.72 : -0.72) : (up ? -0.72 : 0.72);
            return AnimatedBuilder(
              animation: animation,
              child: child,
              builder: (_, kid) {
                final t = animation.value;
                final rush = math.sin(t.clamp(0.0, 1.0) * math.pi);
                return Opacity(
                  opacity: (t * t).clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, from * line * (1 - t)),
                    child: Transform.scale(scaleX: 1 - 0.04 * rush, scaleY: 1 + 0.14 * rush, child: kid),
                  ),
                );
              },
            );
          },
          child: Text(char, key: ValueKey(char), style: style, textHeightBehavior: _tight),
        ),
      ),
    );
  }

  static const _tight = TextHeightBehavior(
    applyHeightToFirstAscent: false,
    applyHeightToLastDescent: false,
  );
}
