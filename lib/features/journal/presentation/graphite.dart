part of 'creative_editor.dart';

// The grain is regenerated in paper coordinates. Only pressure and the
// chosen lead are persisted, never a bitmap or the individual grains.
void _graphite(
  Canvas canvas,
  List<Offset> points,
  List<double> pressure,
  JournalMap stroke,
  double width,
  Color color,
) {
  final hard = _number(stroke, 'hardness', .44).clamp(0.0, 1.0);
  final response = _number(stroke, 'sensitivity', .75).clamp(0.0, 1.0);
  final seed = (points.first.dx * 131 + points.first.dy * 297).round();
  final random = math.Random(seed);
  final nib = width * (1.0 - .32 * hard);
  final paint = Paint()
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final dust = List.generate(5, (_) => <Offset>[]);
  final cores = List.generate(5, (_) => Path());
  var last = points.first;
  var load = pressure.isEmpty ? .65 : pressure.first;
  var carry = 0.0;
  var budget = 14000;
  final step = (.28 + nib * .1).clamp(.3, 1.0);
  final specks = (nib * 1.1).ceil().clamp(2, 10);

  void segment(Offset p, double force) {
    final delta = p - last;
    final length = delta.distance;
    load += (force - load) * .56;
    final pressureLevel = (.56 + (load - .56) * response).clamp(0.0, 1.0);
    final band = (pressureLevel * 4).round();
    final coverage = nib * (.24 + .76 * pressureLevel);
    if (length > .001) {
      cores[band]
        ..moveTo(last.dx, last.dy)
        ..lineTo(p.dx, p.dy);
      if (budget > 0) {
        final normal = Offset(-delta.dy, delta.dx) / length;
        while (carry < length && budget > 0) {
          final center = last + delta * (carry / length);
          for (var j = 0; j < specks && budget > 0; j++) {
            final scatter = (random.nextDouble() + random.nextDouble() - 1);
            final grain = center + normal * (coverage * .51 * scatter);
            final shade = (band + random.nextInt(3) - 1).clamp(0, 4);
            dust[shade].add(grain);
            budget--;
          }
          carry += step;
        }
        carry -= length;
      }
    } else if (points.length == 1) {
      canvas.drawCircle(
        p,
        coverage * .48,
        paint..color = color.withValues(alpha: .18 + .65 * pressureLevel),
      );
    }
    last = p;
  }

  if (points.length == 1) segment(last, load);
  var start = points.first;
  for (var i = 1; i < points.length; i++) {
    final ctrl = points[i];
    final end = i + 1 == points.length ? ctrl : (ctrl + points[i + 1]) / 2;
    final length = (ctrl - start).distance + (end - ctrl).distance;
    final force = i < pressure.length
        ? pressure[i]
        : (.85 - length / 60).clamp(.32, .83);
    final count = (length / 5).ceil().clamp(1, 12);
    final previous = load;
    for (var j = 1; j <= count; j++) {
      final t = j / count;
      segment(
        start * ((1 - t) * (1 - t)) + ctrl * (2 * t * (1 - t)) + end * (t * t),
        previous + (force - previous) * t,
      );
    }
    start = end;
  }
  for (int i = 0; i < cores.length; i++) {
    final weight = i * .25;
    canvas.drawPath(
      cores[i],
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(.23, nib * (.18 + weight * .53))
        ..color = color.withValues(
          alpha: (.12 + .38 * weight) * (1 - .45 * hard),
        ),
    );
    if (dust[i].isEmpty) continue;
    canvas.drawPoints(
      PointMode.points,
      dust[i],
      paint
        ..strokeWidth = (.29 + nib * .12 + weight * .17).clamp(.32, 2.8)
        ..color = color.withValues(
          alpha: (.16 + .59 * weight) * (1 - .33 * hard),
        ),
    );
  }
}
