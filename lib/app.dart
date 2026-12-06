import 'features/focus/presentation/app_lock_monitor.dart';
import 'features/focus/presentation/focus_session_host.dart';

import 'package:flutter/material.dart';

import 'features/navigation/presentation/main_navigation_screen.dart';

class HDSApp extends StatelessWidget {
  const HDSApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: const AppLockMonitor(
        child: FocusSessionHost(child: MainNavigationScreen()),
      ),
    );
  }
}
