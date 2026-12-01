import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'glass_surface.dart';
import 'pressable.dart';

/// Circular icon button (44 glass by default, ink when [active]).
class IconCircleButton extends StatelessWidget {
  const IconCircleButton({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.size = 44,
    this.active = false,
    this.shadow = false,
    this.badge,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size;
  final bool active;
  final bool shadow;

  /// Small count shown top-right.
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final fg = active ? Colors.white : C.ink;
    Widget core = active
        ? Container(
            width: size,
            height: size,
            decoration: const BoxDecoration(color: C.ink, shape: BoxShape.circle),
            child: Icon(icon, size: size * 0.42, color: fg),
          )
        : GlassSurface(
            radius: size / 2,
            width: size,
            height: size,
            shadow: shadow,
            child: Center(child: Icon(icon, size: size * 0.42, color: fg)),
          );
    if (badge != null && badge! > 0) {
      core = Stack(clipBehavior: Clip.none, children: [
        core,
        Positioned(
          right: -2,
          top: -2,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
            decoration: BoxDecoration(
                color: C.accentInk, borderRadius: BorderRadius.circular(9)),
            alignment: Alignment.center,
            child: Text('$badge', style: T.caption(C.accentFill)),
          ),
        ),
      ]);
    }
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      haptic: true,
      minSize: const Size(44, 44),
      child: core,
    );
  }
}
