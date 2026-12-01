import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'motion.dart';

/// Shimmering glass placeholder.
class SkeletonGlass extends StatefulWidget {
  const SkeletonGlass(
      {super.key, this.width, this.height = 16, this.radius = 8});
  final double? width;
  final double height, radius;

  @override
  State<SkeletonGlass> createState() => _SkeletonGlassState();
}

class _SkeletonGlassState extends State<SkeletonGlass>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.value = 0.4;
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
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
      label: 'Loading',
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = _c.value;
          return Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              gradient: LinearGradient(
                begin: Alignment(-1.5 + 3 * t, 0),
                end: Alignment(-0.5 + 3 * t, 0),
                colors: [
                  Colors.white.withValues(alpha: 0.35),
                  Colors.white.withValues(alpha: 0.75),
                  Colors.white.withValues(alpha: 0.35),
                ],
              ),
              border: Border.all(color: C.glassBorderHi.withValues(alpha: 0.4)),
            ),
          );
        },
      ),
    );
  }
}
