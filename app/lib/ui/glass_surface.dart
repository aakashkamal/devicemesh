import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Frosted glass: blur, 1px gradient border highlight and soft shadow.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    this.child,
    this.radius = R.tile,
    this.padding,
    this.accent = false,
    this.shadow = true,
    this.blur = 24,
    this.opacity = 0.52,
    this.topOnly = false,
    this.width,
    this.height,
  });

  final Widget? child;
  final double radius;
  final EdgeInsetsGeometry? padding;

  /// Lime fill instead of glass.
  final bool accent;
  final bool shadow;
  final double blur;
  final double opacity;

  /// Rounds only the top corners (sheets).
  final bool topOnly;
  final double? width, height;

  BorderRadius get _br => topOnly
      ? BorderRadius.vertical(top: Radius.circular(radius))
      : BorderRadius.circular(radius);

  @override
  Widget build(BuildContext context) {
    final br = _br;
    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        color: accent ? C.accentFill : Colors.white.withValues(alpha: opacity),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    if (!accent && blur > 0) {
      body = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: body,
      );
    }
    body = ClipRRect(borderRadius: br, child: body);
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: shadow ? _ShadowPainter(br) : null,
        foregroundPainter: _BorderPainter(br),
        child: body,
      ),
    );
  }
}

class _ShadowPainter extends CustomPainter {
  _ShadowPainter(this.br);
  final BorderRadius br;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = br.toRRect(Offset.zero & size);
    canvas.save();
    // Only paint outside the glass so the translucent fill stays clean.
    canvas.clipPath(Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(-80, -80, size.width + 160, size.height + 200))
      ..addRRect(rrect));
    final p1 = Paint()
      ..color = const Color(0x14141414)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 34 / 2);
    canvas.drawRRect(rrect.shift(const Offset(0, 14)), p1);
    final p2 = Paint()
      ..color = const Color(0x0A141414)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6 / 2);
    canvas.drawRRect(rrect.shift(const Offset(0, 2)), p2);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShadowPainter o) => o.br != br;
}

class _BorderPainter extends CustomPainter {
  _BorderPainter(this.br);
  final BorderRadius br;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = br.toRRect(rect).deflate(0.5);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [C.glassBorderHi, C.glassBorderLo],
      ).createShader(rect);
    canvas.drawRRect(rrect, p);
  }

  @override
  bool shouldRepaint(_BorderPainter o) => o.br != br;
}
