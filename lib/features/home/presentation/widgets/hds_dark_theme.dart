import 'package:flutter/material.dart';

import 'liquid_fill_container.dart';

export 'liquid_fill_container.dart'
    show
        homeBackground,
        homeGlass,
        homeOrange,
        homeHighlight,
        homeReducedMotion;

const hdsInk = Color(0xFFF4F2F2);
const hdsMuted = Color(0xFFB9BBC0);
const hdsField = Color(0xFF363639);
const hdsLine = Color(0xFF505052);
const hdsSelected = Color(0xFF493526);

ThemeData hdsDarkTheme(BuildContext context) {
  final base = Theme.of(context);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: homeOrange,
        brightness: Brightness.dark,
      ).copyWith(
        primary: homeOrange,
        onPrimary: homeBackground,
        secondary: homeHighlight,
        onSecondary: homeBackground,
        surface: homeGlass,
        onSurface: hdsInk,
        onSurfaceVariant: hdsMuted,
        outline: hdsLine,
        error: const Color(0xFFFFB4AB),
        surfaceTint: Colors.transparent,
      );
  return ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: homeBackground,
    fontFamily: base.textTheme.bodyMedium?.fontFamily,
    appBarTheme: const AppBarTheme(
      backgroundColor: homeBackground,
      foregroundColor: hdsInk,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    dividerColor: hdsLine,
    inputDecorationTheme: const InputDecorationTheme(
      hintStyle: TextStyle(color: hdsMuted),
      filled: true,
      fillColor: hdsField,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: homeOrange,
        foregroundColor: homeBackground,
        elevation: 0,
        minimumSize: const Size(0, 48),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(elevation: 0),
    ),
  );
}
