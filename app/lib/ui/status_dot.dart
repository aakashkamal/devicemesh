import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'motion.dart';

/// Small status dot, optionally pulsing.
class StatusDot extends StatefulWidget {
  const StatusDot({super.key, this.color = C.ok, this.size = 8, this.pulse = false});
  final Color color;
  final double size;
  final bool pulse;

  @override
  State<StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<StatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.pulse && !reduceMotion(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s * 2.2,
      height: s * 2.2,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => CustomPaint(
            painter: _DotPainter(widget.color, s, widget.pulse ? _c.value : -1)),
      ),
    );
  }
}

class _DotPainter extends CustomPainter {
  _DotPainter(this.color, this.d, this.t);
  final Color color;
  final double d, t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    if (t >= 0) {
      canvas.drawCircle(
          c,
          d / 2 + d * 0.6 * t,
          Paint()..color = color.withValues(alpha: 0.35 * (1 - t)));
    }
    canvas.drawCircle(c, d / 2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_DotPainter o) =>
      o.t != t || o.color != color || o.d != d;
}
