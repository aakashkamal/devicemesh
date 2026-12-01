
import 'package:flutter/painting.dart';

import 'tokens.dart';

const _tab = [FontFeature.tabularFigures()];

/// Type styles (docs/design.md). Fonts are bundled, never fetched.
abstract final class T {
  static TextStyle _display(double s, [Color c = C.ink]) => TextStyle(
      fontFamily: 'InterTight',
      fontWeight: FontWeight.w800,
      fontSize: s,
      height: 1.0,
      letterSpacing: -0.04 * s,
      color: c,
      fontFeatures: _tab);

  static TextStyle display56([Color c = C.ink]) => _display(56, c);
  static TextStyle display40([Color c = C.ink]) => _display(40, c);
  static TextStyle display32([Color c = C.ink]) => _display(32, c);
  static TextStyle displaySize(double s, [Color c = C.ink]) => _display(s, c);

  static TextStyle title22([Color c = C.ink]) => TextStyle(
      fontFamily: 'InterTight',
      fontWeight: FontWeight.w600,
      fontSize: 22,
      height: 1.15,
      letterSpacing: -0.22,
      color: c);

  static TextStyle title18([Color c = C.ink]) => TextStyle(
      fontFamily: 'InterTight',
      fontWeight: FontWeight.w600,
      fontSize: 18,
      height: 1.15,
      letterSpacing: -0.18,
      color: c);

  static TextStyle body15([Color c = C.ink]) => TextStyle(
      fontFamily: 'Inter',
      fontWeight: FontWeight.w400,
      fontSize: 15,
      height: 1.35,
      color: c);

  static TextStyle body14([Color c = C.ink]) => TextStyle(
      fontFamily: 'Inter',
      fontWeight: FontWeight.w400,
      fontSize: 14,
      height: 1.35,
      color: c);

  static TextStyle caption([Color c = C.ink2]) => TextStyle(
      fontFamily: 'Inter',
      fontWeight: FontWeight.w500,
      fontSize: 12,
      height: 1.3,
      color: c);

  static TextStyle chip([Color c = C.ink]) => TextStyle(
      fontFamily: 'Inter',
      fontWeight: FontWeight.w500,
      fontSize: 13,
      height: 1.2,
      color: c,
      fontFeatures: _tab);

  static TextStyle label15([Color c = C.ink]) => TextStyle(
      fontFamily: 'Inter',
      fontWeight: FontWeight.w600,
      fontSize: 15,
      height: 1.2,
      color: c,
      fontFeatures: _tab);

  static TextStyle tabular(TextStyle s) => s.copyWith(fontFeatures: _tab);
}
