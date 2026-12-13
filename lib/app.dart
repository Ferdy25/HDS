import 'features/focus/presentation/app_lock_monitor.dart';
import 'features/focus/presentation/focus_session_host.dart';

import 'package:flutter/material.dart';

import 'features/navigation/presentation/main_navigation_screen.dart';
import 'features/auth/presentation/startup_identity_gate.dart';

class HDSApp extends StatelessWidget {
  const HDSApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: Colors.white,
        colorScheme:
            ColorScheme.fromSeed(
              seedColor: const Color(0xFFFF9F1C),
              brightness: Brightness.light,
            ).copyWith(
              primary: const Color(0xFFC44F00),
              onPrimary: Colors.white,
              secondary: const Color(0xFF5630A1),
              onSecondary: Colors.white,
              tertiary: const Color(0xFF9C2160),
              surface: Colors.white,
              onSurface: const Color(0xFF1F1F1F),
              surfaceTint: Colors.white,
              outline: const Color(0xFFD2D2D2),
            ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF1F1F1F),
          surfaceTintColor: Colors.white,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: Color(0xFFFF9F1C),
          foregroundColor: Color(0xFF1F1F1F),
          elevation: 0,
          focusElevation: 0,
          hoverElevation: 0,
          highlightElevation: 0,
          disabledElevation: 0,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            elevation: 0,
            shadowColor: Colors.transparent,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(elevation: 0),
        ),
        dividerColor: const Color(0xFFE2E2E2),
      ),
      debugShowCheckedModeBanner: false,
      home: const StartupIdentityGate(
        child: AppLockMonitor(
          child: FocusSessionHost(child: MainNavigationScreen()),
        ),
      ),
    );
  }
}
