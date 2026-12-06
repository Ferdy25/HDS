import 'package:flutter/material.dart';

abstract final class HabitPalette {
  static const surface = Color(0xFFFFFFFF);
  static const ink = Color(0xFF1F1F1F);
  static const muted = Color(0xFF515151);
  static const accent = Color(0xFFC44F00);
  static const line = Color(0xFFDEDEDE);
  static const completed = Color(0xFFD4D7DA);
  static const failed = Color(0xFFFFB8B8);
  static const failedInk = Color(0xFF9F2029);
  static const green = Color(0xFF187C3A);

  static Color fill(String category) => switch (category) {
    'Health' => const Color(0xFFFFB5D5),
    'Work' => const Color(0xFFA9DFFF),
    'Personal Growth' => const Color(0xFFA7EAB6),
    'Learning' => const Color(0xFFD0B9FF),
    'Productivity' => const Color(0xFFFFD28A),
    _ => const Color(0xFFA9E9E3),
  };
  static Color foreground(String category) => switch (category) {
    'Health' => const Color(0xFF9C2160),
    'Work' => const Color(0xFF175A91),
    'Personal Growth' => const Color(0xFF166837),
    'Learning' => const Color(0xFF5630A1),
    'Productivity' => const Color(0xFF814400),
    _ => const Color(0xFF116A62),
  };
}
