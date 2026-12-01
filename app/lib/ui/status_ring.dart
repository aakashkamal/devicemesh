import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/providers.dart';
import '../theme/tokens.dart';
import 'glass_surface.dart';
import 'motion.dart';

enum RingMode { idle, working, connecting, bad }

/// ~240px glass disc with a coffee arc that sweeps while working.
class StatusRing extends ConsumerStatefulWidget {
  const StatusRing(
      {super.key, required this.mode, required this.child, this.size = 260});
  final RingMode mode;
  final Widget child;
  final double size;

  @override
  ConsumerState<StatusRing> createState() => _StatusRingState();
}

class _StatusRingState extends ConsumerState<StatusRing>
    with SingleTickerProviderStateMixin {
  final _t = ValueNotifier<int>(0);
  Ticker? _ticker;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fixed = ref.read(topologyClockProvider);
    if (fixed != null || reduceMotion(context)) {
      _ticker?.stop();
      _t.value = fixed ?? 0;
    } else {
      _ticker ??= createTicker((_) => _t.value = MeshClock.nowMs);
      if (!_ticker!.isActive) _ticker!.start();
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s,
      height: s,
      child: Stack(alignment: Alignment.center, children: [
        GlassSurface(radius: s / 2, width: s, height: s),
        CustomPaint(
            size: Size(s, s), painter: _RingPainter(widget.mode, _t)),
        widget.child,
      ]),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.mode, this.t) : super(repaint: t);
  final RingMode mode;
  final ValueNotifier<int> t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 14;
    final rect = Rect.fromCircle(center: c, radius: r);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    switch (mode) {
      case RingMode.idle:
        canvas.drawCircle(c, r, track..color = C.ink3.withValues(alpha: 0.45));
      case RingMode.bad:
        canvas.drawCircle(c, r, track..color = C.bad.withValues(alpha: 0.8));
      case RingMode.working:
        canvas.drawCircle(c, r, track..color = C.ink3.withValues(alpha: 0.22));
        final a = (t.value % 1600) / 1600 * 2 * math.pi - math.pi / 2;
        final arc = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(rect, a, 1.9, false, arc..color = C.accent);
      case RingMode.connecting:
        canvas.drawCircle(c, r, track..color = C.ink3.withValues(alpha: 0.22));
        final a = (t.value % 2200) / 2200 * 2 * math.pi;
        canvas.drawArc(rect, a, 0.9, false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 8
              ..strokeCap = StrokeCap.round
              ..color = C.warn);
    }
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.mode != mode;
}
