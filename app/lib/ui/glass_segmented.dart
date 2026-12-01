import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'glass_surface.dart';
import 'pressable.dart';

/// Custom glass segmented control.
class GlassSegmented<V> extends StatelessWidget {
  const GlassSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.labelOf,
    this.enabled = true,
  });

  final List<V> options;
  final V value;
  final ValueChanged<V> onChanged;
  final String Function(V)? labelOf;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final sel = options.indexOf(value);
    return GlassSurface(
      radius: R.pill,
      height: 48,
      shadow: false,
      padding: const EdgeInsets.all(4),
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth / options.length;
        return Stack(children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 260),
            curve: kEase,
            left: w * sel,
            top: 0,
            bottom: 0,
            width: w,
            child: Container(
                decoration: BoxDecoration(
                    color: C.ink, borderRadius: BorderRadius.circular(R.pill))),
          ),
          Row(children: [
            for (final o in options)
              Expanded(
                child: Pressable(
                  scale: 0.98,
                  semanticLabel: labelOf?.call(o) ?? '$o',
                  onTap: enabled ? () => onChanged(o) : null,
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: T.label15(o == value ? Colors.white : C.ink),
                      child: Text(labelOf?.call(o) ?? '$o'),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}
