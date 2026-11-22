
import 'package:flutter/material.dart';
import 'features/navigation/presentation/main_navigation_screen.dart';

class HDSApp extends StatelessWidget {
  const HDSApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: const MainNavigationScreen(),
    );
  }
}
