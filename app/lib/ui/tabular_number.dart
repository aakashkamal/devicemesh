import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'motion.dart';

/// Number that tweens when its value changes; tabular figures.
class TabularNumber extends StatelessWidget {
  const TabularNumber({
    super.key,
    required this.value,
    this.style,
    this.decimals = 0,
    this.prefix = '',
    this.suffix = '',
    this.textAlign,
  });

  final num value;
  final TextStyle? style;
  final int decimals;
  final String prefix, suffix;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final s = T.tabular(style ?? T.display40());
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.toDouble()),
      duration: reduceMotion(context) ? Duration.zero : Dur.count,
      curve: kEase,
      builder: (_, v, _) => Text(
        '$prefix${v.toStringAsFixed(decimals)}$suffix',
        style: s,
        textAlign: textAlign,
        maxLines: 1,
      ),
    );
  }
}
