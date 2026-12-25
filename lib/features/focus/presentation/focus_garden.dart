import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/presentation/widgets/hds_dark_theme.dart';

part 'focus_art.dart';
part 'focus_scenes.dart';

final timerGardenProvider = Provider((ref) => GardenProgress());
final habitGardenProvider = Provider((ref) => GardenProgress());

/// Purely visual. Time is sampled from the existing focus clock, including
/// across background pauses. A scheduled break freezes that clock.
class GardenProgress {
  String? _key;
  FocusLook look = FocusLook.timer;
  bool _present = true;
  double level = 0, _last = 0;
  void bind(
    String id,
    double progress, {
    FocusLook selected = FocusLook.timer,
  }) {
    if (_key == id) return;
    _key = id;
    look = selected;
    _last = level = progress;
    _present = true;
  }

  void update(double progress, {required bool present}) {
    final step = math.max(0.0, progress - _last);
    level = (_present ? level + step : level - step).clamp(0.0, 1.0);
    _last = progress;
    _present = present;
  }

  void leave() {
    _present = false;
  }

  double get lost => math.max(0, _last - level);
}
