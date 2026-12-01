import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'glass_surface.dart';
import 'pressable.dart';

/// 32px glass pill with optional leading widget and chevron.
class PillChip extends StatelessWidget {
  const PillChip({
    super.key,
    required this.label,
    this.leading,
    this.trailingIcon,
    this.onTap,
    this.dim = false,
    this.semanticLabel,
  });

  final String label;
  final Widget? leading;
  final IconData? trailingIcon;
  final VoidCallback? onTap;
  final bool dim;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final color = dim ? C.ink2 : C.ink;
    final pill = GlassSurface(
      radius: R.pill,
      height: 32,
      shadow: false,
      child: Padding(
        padding: EdgeInsets.only(left: leading != null ? 10 : 14, right: 14),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Flexible(
            child: Text(label,
                style: T.chip(color),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
          if (trailingIcon != null) ...[
            const SizedBox(width: 6),
            Icon(trailingIcon, size: 14, color: C.ink2),
          ],
        ]),
      ),
    );
    if (onTap == null) return Semantics(label: semanticLabel, child: pill);
    return Pressable(
      onTap: onTap,
      semanticLabel: semanticLabel ?? label,
      minSize: const Size(44, 44),
      child: Center(widthFactor: 1, heightFactor: 1, child: pill),
    );
  }
}

/// Chevron-right glyph used on rows.
const kChevron = Icon(LucideIcons.chevronRight, size: 18, color: C.ink2);
