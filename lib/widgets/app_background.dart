import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/look.dart';
import 'local_image.dart';

class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.pattern, this.photo, this.dim = 0.55});

  final String pattern;
  final String? photo;
  final double dim;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    if (pattern == 'photo') {
      final path = photo;
      if (path == null) return const SizedBox.shrink();
      final media = MediaQuery.of(context);
      final cacheWidth = (media.size.width * media.devicePixelRatio).round();
      return IgnorePointer(
        child: RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image(
                image: ResizeImage.resizeIfNeeded(cacheWidth, null, localImage(path)),
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      gc.bg.withValues(alpha: dim),
                      gc.bg.withValues(alpha: (dim + 0.18).clamp(0.0, 1.0)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: GlowPainter(gc, Directionality.of(context)),
          foregroundPainter:
              pattern == 'dots' || pattern == 'grid' ? _BgPainter(pattern: pattern, color: gc.border) : null,
        ),
      ),
    );
  }
}

/// Page background for a route that is not drawn inside the app shell (a pushed route, a full screen
/// sheet). The shell already draws [AppBackground] behind every page; using both doubles the glow.
class LookPage extends StatelessWidget {
  const LookPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: context.gc.bg,
        child: Stack(fit: StackFit.expand, children: [
          const AppBackground(pattern: 'none'),
          child,
        ]),
      );
}

/// Diagonal carbon stripes, fading out towards the bottom of [area].
void paintCarbon(Canvas canvas, Rect area, Color color, {bool fade = true}) {
  const step = 15.6; // 11 px between stripes, measured across them
  final paint = Paint()..strokeWidth = 5;
  if (fade) {
    paint.shader = ui.Gradient.linear(area.topCenter, area.bottomCenter, [color, color.withValues(alpha: 0)]);
  } else {
    paint.color = color;
  }
  canvas.save();
  canvas.clipRect(area);
  canvas.drawPoints(
    ui.PointMode.lines,
    [
      for (double x = area.left - area.height; x < area.right + step; x += step) ...[
        Offset(x, area.top),
        Offset(x + area.height, area.bottom),
      ],
    ],
    paint,
  );
  canvas.restore();
}

class GlowPainter extends CustomPainter {
  GlowPainter(this.gc, this.direction);

  final GymColors gc;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    const height = 330.0;
    final reach = size.width > 840 ? size.width * 0.5 : 420.0;
    final x = direction == TextDirection.rtl ? size.width * 0.85 : size.width * 0.15;
    final area = Rect.fromLTWH(0, 0, size.width, height);
    canvas.save();
    canvas.clipRect(area);
    canvas.translate(x, -13);
    canvas.scale(reach / height, 1);
    canvas.drawCircle(
      Offset.zero,
      height,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          height,
          [gc.glow, gc.glowMid, gc.bg.withValues(alpha: 0)],
          const [0, 0.48, 1],
        ),
    );
    canvas.restore();
    paintCarbon(canvas, area, gc.carbon);
  }

  @override
  bool shouldRepaint(GlowPainter old) => old.gc != gc || old.direction != direction;
}

class _BgPainter extends CustomPainter {
  _BgPainter({required this.pattern, required this.color});

  final String pattern;
  final Color color;
  static const _gap = 26.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (pattern == 'dots') {
      canvas.drawPoints(
        ui.PointMode.points,
        [
          for (double y = _gap; y < size.height; y += _gap)
            for (double x = _gap; x < size.width; x += _gap) Offset(x, y),
        ],
        Paint()
          ..color = color.withValues(alpha: 0.5)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
    } else {
      canvas.drawPoints(
        ui.PointMode.lines,
        [
          for (double x = _gap; x < size.width; x += _gap) ...[Offset(x, 0), Offset(x, size.height)],
          for (double y = _gap; y < size.height; y += _gap) ...[Offset(0, y), Offset(size.width, y)],
        ],
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_BgPainter old) => old.pattern != pattern || old.color != color;
}
