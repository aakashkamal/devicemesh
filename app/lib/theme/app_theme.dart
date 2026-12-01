import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// Overlay style: transparent bars, dark icons.
const kSystemOverlay = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarContrastEnforced: false,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarIconBrightness: Brightness.dark,
);

ThemeData buildAppTheme() {
  const base = TextStyle(fontFamily: 'Inter', color: C.ink);
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.accent,
      brightness: Brightness.light,
    ).copyWith(primary: C.ink, onPrimary: Colors.white, surface: C.bgTop),
    textTheme: TextTheme(
      bodyLarge: base,
      bodyMedium: base,
      bodySmall: base,
      titleMedium: base,
    ),
    textSelectionTheme: const TextSelectionThemeData(
        cursorColor: C.ink, selectionColor: Color(0x55E4F88A)),
    pageTransitionsTheme: const PageTransitionsTheme(),
  );
}
