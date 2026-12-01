import 'package:flutter/animation.dart';

/// Colour tokens (docs/design.md).
abstract final class C {
  static const bgTop = Color(0xFFEDECE9);
  static const bgBottom = Color(0xFFD8D7D3);
  static const ink = Color(0xFF141414);
  static const ink2 = Color(0xFF5E5E5A);
  static const ink3 = Color(0xFF9A9994);
  /// Roast — data marks only: packets, arcs, bars (on light glass).
  static const accent = Color(0xFF8B5E3C);
  /// Light roast — accent marks on dark surfaces.
  static const accentLight = Color(0xFFD6B896);
  /// Latte — fill for the one active tile / primary button.
  static const accentFill = Color(0xFFE8D5BE);
  /// Espresso — text/icons on [accentFill] (~12:1).
  static const accentInk = Color(0xFF2B1A10);
  static const ok = Color(0xFF4F9D69);
  static const warn = Color(0xFFD9A23B);
  static const bad = Color(0xFFD2553F);

  /// White @ 52%.
  static const glass = Color(0x85FFFFFF);
  static const glassBorderHi = Color(0xBFFFFFFF);
  static const glassBorderLo = Color(0x26FFFFFF);
}

/// Spacing on the 4pt grid.
abstract final class Sp {
  static const s4 = 4.0;
  static const s8 = 8.0;
  static const s12 = 12.0;
  static const s16 = 16.0;
  static const s20 = 20.0;
  static const s24 = 24.0;
  static const s32 = 32.0;
  static const screen = 20.0;
}

/// Corner radii.
abstract final class R {
  static const tile = 28.0;
  static const sheet = 32.0;
  static const small = 16.0;
  static const pill = 999.0;
}

/// Durations.
abstract final class Dur {
  static const entrance = Duration(milliseconds: 460);
  static const stagger = Duration(milliseconds: 45);
  static const page = Duration(milliseconds: 320);
  static const count = Duration(milliseconds: 300);
  static const packet = Duration(milliseconds: 550);
}

/// Springs.
const kPressSpring = SpringDescription(mass: 1, stiffness: 420, damping: 28);
const kToggleSpring = SpringDescription(mass: 1, stiffness: 520, damping: 30);

const kEase = Curves.easeOutCubic;
