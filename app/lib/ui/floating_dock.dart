import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'glass_surface.dart';
import 'pressable.dart';

class DockItem {
  const DockItem(this.icon, this.label);
  final IconData icon;
  final String label;
}

/// Bottom padding a scrolling page needs so its last item can scroll clear
/// of the floating dock: [base] (dock offset 20 + dock 68 + a gap) plus the
/// system navigation bar inset, which the dock sits above and which differs
/// per phone (gesture vs 3-button navigation).
double dockClearance(BuildContext context, [double base = 140]) =>
    base + MediaQuery.paddingOf(context).bottom;

/// Floating pill of circular buttons.
class FloatingDock extends StatelessWidget {
  const FloatingDock(
      {super.key, required this.items, required this.index, required this.onChanged});
  final List<DockItem> items;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      radius: R.pill,
      padding: const EdgeInsets.all(8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Pressable(
              semanticLabel: items[i].label,
              haptic: true,
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: kEase,
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == index
                      ? C.ink
                      : Colors.white.withValues(alpha: 0.6),
                  border: Border.all(
                      color: Colors.white
                          .withValues(alpha: i == index ? 0 : 0.85)),
                ),
                child: Icon(items[i].icon,
                    size: 22, color: i == index ? Colors.white : C.ink),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
