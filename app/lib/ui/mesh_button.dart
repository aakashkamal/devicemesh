import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'glass_surface.dart';
import 'pressable.dart';

enum ButtonKind { accent, ink, glass, danger }

/// Pill button. Lime is the one hero action per screen.
class MeshButton extends StatelessWidget {
  const MeshButton({
    super.key,
    required this.label,
    this.onTap,
    this.kind = ButtonKind.ink,
    this.icon,
    this.expand = false,
    this.height = 52,
  });

  final String label;
  final VoidCallback? onTap;
  final ButtonKind kind;
  final IconData? icon;
  final bool expand;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final (Color? fill, Color fg) = switch (kind) {
      ButtonKind.accent => (C.accentFill, C.accentInk),
      ButtonKind.ink => (C.ink, Colors.white),
      ButtonKind.glass => (null, C.ink),
      ButtonKind.danger => (null, C.bad),
    };
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 8)
        ],
        Flexible(
          child: Text(label,
              style: T.label15(fg),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ),
      ],
    );
    Widget body;
    if (fill != null) {
      body = AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: enabled ? 1 : 0.55,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(R.pill),
            border: Border.all(
                color: Colors.white.withValues(
                    alpha: kind == ButtonKind.accent ? 0.55 : 0.0)),
          ),
          alignment: Alignment.center,
          child: content,
        ),
      );
    } else {
      body = Opacity(
        opacity: enabled ? 1 : 0.55,
        child: GlassSurface(
          radius: R.pill,
          height: height,
          shadow: false,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Center(child: content),
        ),
      );
    }
    return Pressable(
        onTap: onTap, semanticLabel: label, haptic: true, child: body);
  }
}
