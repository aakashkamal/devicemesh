import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';
import 'motion.dart';

/// Custom 52x30 spring toggle.
class MeshToggle extends StatefulWidget {
  const MeshToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
    this.onAccent = false,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? label;

  /// Off-state tuned for accent backgrounds.
  final bool onAccent;

  @override
  State<MeshToggle> createState() => _MeshToggleState();
}

class _MeshToggleState extends State<MeshToggle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
      vsync: this, value: widget.value ? 1 : 0);

  @override
  void didUpdateWidget(MeshToggle old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      final to = widget.value ? 1.0 : 0.0;
      if (reduceMotion(context)) {
        _c.value = to;
      } else {
        _c.animateWith(SpringSimulation(kToggleSpring, _c.value, to, _c.velocity));
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: widget.value,
      label: widget.label,
      enabled: widget.onChanged != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onChanged == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onChanged!(!widget.value);
              },
        child: SizedBox(
          width: 52,
          height: 44,
          child: Center(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) => CustomPaint(
                size: const Size(52, 30),
                painter: _TogglePainter(_c.value, widget.onAccent),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TogglePainter extends CustomPainter {
  _TogglePainter(this.t, this.onAccent);
  final double t;
  final bool onAccent;

  @override
  void paint(Canvas canvas, Size size) {
    final tt = t.clamp(0.0, 1.0);
    final track = RRect.fromRectAndRadius(
        Offset.zero & size, Radius.circular(size.height / 2));
    final offFill = Colors.white.withValues(alpha: onAccent ? 0.7 : 0.8);
    canvas.drawRRect(track, Paint()..color = Color.lerp(offFill, C.ink, tt)!);
    canvas.drawRRect(
        track.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Color.lerp(
              Colors.white.withValues(alpha: 0.9), C.ink, tt)!);
    const pad = 3.0;
    final r = size.height / 2 - pad;
    final x = pad + r + (size.width - 2 * (pad + r)) * t;
    final c = Offset(x, size.height / 2);
    canvas.drawCircle(c + const Offset(0, 1), r,
        Paint()..color = const Color(0x1A141414)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5));
    canvas.drawCircle(c, r, Paint()..color = Color.lerp(C.ink3, Colors.white, tt)!);
  }

  @override
  bool shouldRepaint(_TogglePainter o) => o.t != t || o.onAccent != onAccent;
}
