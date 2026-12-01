import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'glass_surface.dart';
import 'pressable.dart';

/// Tile per the reference: badge top-left, control top-right, title+caption.
class MeshTile extends StatelessWidget {
  const MeshTile({
    super.key,
    required this.icon,
    required this.title,
    this.caption,
    this.control,
    this.onTap,
    this.accent = false,
    this.index,
    this.minHeight = 148,
    this.dim = false,
    this.semanticLabel,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? caption;

  /// Toggle or chevron.
  final Widget? control;
  final VoidCallback? onTap;
  final bool accent;

  /// Stagger index for the entrance; null = no entrance.
  final int? index;
  final double minHeight;
  final bool dim;
  final String? semanticLabel;

  /// Control sits under the title (narrow tiles).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fg = accent ? C.accentInk : C.ink;
    final sub = accent ? C.accentInk.withValues(alpha: 0.72) : C.ink2;
    Widget tile = GlassSurface(
      accent: accent,
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight - 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent ? C.accentInk : Colors.white.withValues(alpha: 0.8),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: accent ? 0.0 : 0.9)),
                  ),
                  child: Icon(icon,
                      size: 20,
                      color: accent
                          ? C.accentFill
                          : (dim ? C.ink3 : C.ink)),
                ),
                if (!compact) ?control,
              ],
            ),
            SizedBox(height: compact ? 12 : 20),
            compact
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(title, style: T.title18(fg)))
                : Text(title,
                    style: T.title18(fg),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
            if (caption != null) ...[
              const SizedBox(height: 2),
              Text(caption!,
                  style: T.caption(sub),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ],
            if (compact && control != null) ...[
              const SizedBox(height: 4),
              control!,
            ],
          ],
        ),
      ),
    );
    if (onTap != null) {
      tile = Pressable(
          onTap: onTap, semanticLabel: semanticLabel ?? title, child: tile);
    }
    if (index != null) tile = Entrance(index: index!, child: tile);
    return tile;
  }
}
