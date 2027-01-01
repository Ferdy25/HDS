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
    dialogTheme: const DialogThemeData(
      backgroundColor: homeGlass,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: hdsInk,
        fontSize: 21,
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: TextStyle(color: hdsInk, fontSize: 14),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: homeGlass,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: homeGlass,
      textStyle: TextStyle(color: hdsInk),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: homeHighlight),
    ),
    textTheme: ThemeData.dark().textTheme.apply(
      bodyColor: hdsInk,
      displayColor: hdsInk,
    ),
    iconTheme: const IconThemeData(color: hdsInk),
    inputDecorationTheme: const InputDecorationTheme(
      hintStyle: TextStyle(color: hdsMuted),
      labelStyle: TextStyle(color: hdsMuted),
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

/// Dialog styling for the existing break actions only.
ThemeData homeBreakTheme(BuildContext context) {
  final base = hdsDarkTheme(context);
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: 'Poppins'),
    dialogTheme: base.dialogTheme.copyWith(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: base.dialogTheme.titleTextStyle?.copyWith(
        fontFamily: 'Poppins',
      ),
      contentTextStyle: base.dialogTheme.contentTextStyle?.copyWith(
        fontFamily: 'Poppins',
      ),
    ),
  );
}

/// Reflow the same sections without changing the fields or save actions.
class AdaptiveSections extends StatelessWidget {
  const AdaptiveSections({
    super.key,
    required this.first,
    required this.second,
    this.breakpoint = 840,
  });
  final List<Widget> first, second;
  final double breakpoint;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide =
          box.maxWidth >= breakpoint &&
          MediaQuery.textScalerOf(context).scale(14) <= 19;
      Widget group(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
      return wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: group(first)),
                const SizedBox(width: 22),
                Expanded(child: group(second)),
              ],
            )
          : group([...first, const SizedBox(height: 12), ...second]);
    },
  );
}
