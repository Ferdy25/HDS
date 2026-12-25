import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/presentation/widgets/hds_dark_theme.dart';

final timerGardenProvider = Provider((ref) => GardenProgress());
final habitGardenProvider = Provider((ref) => GardenProgress());

/// Purely visual. Time is sampled from the existing focus clock, including
/// across background pauses. A scheduled break freezes that clock.
class GardenProgress {
  String? _key;
  bool flowers = false, _present = true;
  double level = 0, _last = 0;
  void bind(String id, double progress, {bool selected = false}) {
    if (_key == id) return;
    _key = id;
    flowers = selected;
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

class GardenChoice extends StatelessWidget {
  const GardenChoice({
    super.key,
    required this.selected,
    required this.onChanged,
  });
  final bool selected;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Center(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: homeGlass,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Wrap(
          alignment: WrapAlignment.center,
          children: [
            for (final f in [false, true])
              TextButton.icon(
                onPressed: () => onChanged(f),
                style: TextButton.styleFrom(
                  backgroundColor: selected == f ? homeHighlight : homeGlass,
                  foregroundColor: selected == f ? homeBackground : hdsInk,
                  minimumSize: const Size(96, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  f ? Icons.local_florist_outlined : Icons.timer_outlined,
                  size: 19,
                ),
                label: Text(
                  f ? 'Flowers' : 'Timer',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class FocusGarden extends StatelessWidget {
  const FocusGarden({super.key, required this.progress, required this.lost});
  final double progress, lost;
  @override
  Widget build(BuildContext context) {
    final reduced = homeReducedMotion(context);
    return RepaintBoundary(
      child: Semantics(
        label: 'Focus garden',
        value: '${(progress * 12).ceil()} flowers',
        child: AspectRatio(
          aspectRatio: 1.75,
          child: TweenAnimationBuilder<double>(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 900),
            tween: Tween(
              begin: (progress + lost * .45).clamp(0.0, 1.0),
              end: progress,
            ),
            curve: Curves.easeInOut,
            builder: (c, value, _) =>
                CustomPaint(painter: _MeadowPainter(value, lost)),
          ),
        ),
      ),
    );
  }
}

class _MeadowPainter extends CustomPainter {
  const _MeadowPainter(this.level, this.lost);
  final double level, lost;
  static const _buds = [
    (161, 101, 1.18),
    (103, 122, 1.0),
    (217, 125, 1.03),
    (139, 139, .72),
    (259, 139, .76),
    (58, 150, .79),
    (186, 149, .78),
    (76, 91, .68),
    (242, 88, .71),
    (127, 74, .8),
    (195, 79, .68),
    (155, 158, .76),
  ];
  static const _petals = [
    0xffffa147,
    0xffff8495,
    0xfff8e6ad,
    0xffb5a2ff,
    0xffffc654,
    0xffef7998,
  ];
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 320, size.height / 183);
    final brush = Paint()..isAntiAlias = true;
    void oval(double x, double y, double w, double h, int color) =>
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: w, height: h),
          brush..color = Color(color),
        );
    const ground = Rect.fromLTWH(12, 138, 296, 42);
    final gradient = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xff37755a), Color(0xff173d36)],
    );
    canvas.drawOval(ground, Paint()..shader = gradient.createShader(ground));
    oval(163, 165, 215, 19, 0xff214b3c);
    for (int i = 0; i < 23; i++) {
      final x = 30 + i * 11.6, y = 157 + math.sin(i * 7) * 5;
      final blade = Path()
        ..moveTo(x, y)
        ..quadraticBezierTo(x - 10, y - 7, x - 6, y - 14 - (i % 5) * 3)
        ..quadraticBezierTo(x + 4, y - 6, x, y);
      canvas.drawPath(
        blade,
        brush..color = Color(i.isEven ? 0xff56a876 : 0xff80c480),
      );
    }
    for (final (i, bud) in _buds.indexed) {
      final growth = (level * 12 - i + .6).clamp(0.0, 1.0);
      if (growth == 0) continue;
      final bloom = Curves.easeOutCubic.transform(growth);
      final x = bud.$1.toDouble(), foot = 160.0 + (i % 4) * 2;
      final stem = (foot - bud.$2 + 32) * bloom;
      final drift = math.sin(level * 18 + i * 1.8) * 5;
      final y = foot - stem;
      final stroke = Paint()
        ..color = Color(i.isOdd ? 0xff86ca86 : 0xff5eb583)
        ..strokeWidth = 3.1
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(
        Path()
          ..moveTo(x, foot)
          ..quadraticBezierTo(x + drift * 2, foot - stem * .5, x + drift, y),
        stroke,
      );
      for (final dir in [-1, 1]) {
        canvas.save();
        canvas.translate(x + drift, foot - stem * (dir == 1 ? .38 : .55));
        canvas.scale(bloom * dir, bloom);
        final leaf = Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(2, -17, 21, -16)
          ..quadraticBezierTo(16, 1, 0, 0);
        canvas.drawPath(
          leaf,
          brush..color = Color(dir == 1 ? 0xff92d896 : 0xff4fa276),
        );
        canvas.restore();
      }
      canvas.save();
      canvas.translate(x + drift, y);
      canvas.rotate(drift * .04);
      final scale = bud.$3 * bloom;
      canvas.scale(scale, scale);
      final count = i % 2 == 0 ? 8 : 6;
      final base = Color(_petals[i % _petals.length]);
      final color = Color.lerp(const Color(0xff91b27d), base, growth)!;
      for (int j = 0; j < count; j++) {
        canvas.rotate(2 * math.pi / count);
        oval(0, -11, 12.8, 20, color.toARGB32());
        oval(-1, -15, 5, 7, Color.lerp(color, Colors.white, .21)!.toARGB32());
      }
      oval(0, 0, 17, 17, 0xff984723);
      oval(0, -1, 13, 13, 0xffffcb4d);
      oval(-2, -3, 4, 4, 0xffffed99);
      canvas.restore();
    }
    final fallen = math.min(26, (lost * 45).ceil());
    for (var i = 0; i < fallen; i++) {
      final f = ((level * 6 + i * .31) % 1);
      canvas.save();
      canvas.translate(
        42 + (i * 73) % 233 + 8 * math.sin(f * 5 + i),
        158 - 80 * (1 - f) * (i % 3 == 0 ? 1 : 0),
      );
      canvas.rotate(i + f * 3);
      oval(0, 0, 6, 11, _petals[i % _petals.length]);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MeadowPainter old) =>
      level != old.level || lost != old.lost;
}
