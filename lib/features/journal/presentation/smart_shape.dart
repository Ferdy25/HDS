import 'dart:math' as math;
import 'dart:ui';

class JournalShape {
  const JournalShape(this.name, this.rect, this.rotation, {
    this.topRatio = .62, this.apexRatio = .5, this.points = const [],
  });
  final String name;
  final Rect rect;
  final double rotation;
  final double topRatio;
  final double apexRatio;
  /// Normalized points for a closed custom outline, independent of page size.
  final List<Offset> points;
}

double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;
double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;
double _distance(Offset p, Offset a, Offset b) {
  final v = b - a;
  if (v.distanceSquared == 0) return (p - a).distance;
  final t = (_dot(p - a, v) / v.distanceSquared).clamp(0.0, 1.0);
  return (p - a - v * t).distance;
}

double _angle(Offset a, Offset b) {
  if (a.distance < .001 || b.distance < .001) return 0;
  return math.acos((_dot(a, b) / (a.distance * b.distance)).clamp(-1.0, 1.0));
}

Rect _bounds(List<Offset> points) {
  var rect = Rect.fromPoints(points.first, points.first);
  for (final p in points.skip(1)) {
    rect = rect.expandToInclude(Rect.fromPoints(p, p));
  }
  return rect;
}

Offset _rotate(Offset p, double angle) => Offset(
  p.dx * math.cos(angle) - p.dy * math.sin(angle),
  p.dx * math.sin(angle) + p.dy * math.cos(angle),
);

double _snap(double angle, bool snap) {
  final nearest = (angle / (math.pi / 4)).round() * math.pi / 4;
  final result = snap && (angle - nearest).abs() < .14 ? nearest : angle;
  return math.atan2(math.sin(result), math.cos(result));
}

Rect _orientedBounds(List<Offset> points, double angle, {bool square = false}) {
  final box = _bounds([for (final p in points) _rotate(p, -angle)]);
  var w = box.width, h = box.height;
  if (square && (w - h).abs() < math.max(w, h) * .15) {
    w = h = (w + h) / 2;
  }
  return Rect.fromCenter(center: _rotate(box.center, angle), width: w, height: h);
}

List<Offset> _simplify(List<Offset> points, double tolerance) {
  if (points.length < 3) return points;
  var distance = 0.0, index = 0;
  for (var i = 1; i < points.length - 1; i++) {
    final d = _distance(points[i], points.first, points.last);
    if (d > distance) {
      distance = d;
      index = i;
    }
  }
  if (distance <= tolerance) return [points.first, points.last];
  final first = _simplify(points.sublist(0, index + 1), tolerance);
  return [
    ...first.take(first.length - 1),
    ..._simplify(points.sublist(index), tolerance),
  ];
}

List<Offset> _corners(List<Offset> ring, double tolerance) {
  var far = 1;
  for (var i = 2; i < ring.length - 1; i++) {
    if ((ring[i] - ring.first).distanceSquared >
        (ring[far] - ring.first).distanceSquared) {
      far = i;
    }
  }
  final a = _simplify(ring.sublist(0, far + 1), tolerance);
  final b = _simplify(ring.sublist(far), tolerance);
  final corners = [...a.take(a.length - 1), ...b.take(b.length - 1)];
  // A gesture can start or stop halfway along an edge rather than on a corner.
  var changed = true;
  while (changed && corners.length > 3) {
    changed = false;
    for (var i = 0; i < corners.length; i++) {
      final previous = corners[(i - 1 + corners.length) % corners.length];
      final next = corners[(i + 1) % corners.length];
      if (_distance(corners[i], previous, next) < tolerance * .85) {
        corners.removeAt(i);
        changed = true;
        break;
      }
    }
  }
  return corners;
}

bool _polygonFits(List<Offset> points, List<Offset> corners, double extent) {
  var squared = 0.0;
  for (final p in points) {
    var error = double.infinity;
    for (var i = 0; i < corners.length; i++) {
      error = math.min(error, _distance(p, corners[i], corners[(i + 1) % corners.length]));
    }
    if (error > extent * .135) return false;
    squared += error * error;
  }
  return math.sqrt(squared / points.length) < extent * .065;
}

bool _convex(List<Offset> corners, double extent) {
  var sign = 0.0;
  for (var i = 0; i < corners.length; i++) {
    final a = corners[(i + 1) % corners.length] - corners[i];
    final b = corners[(i + 2) % corners.length] - corners[(i + 1) % corners.length];
    final cross = _cross(a, b);
    if (a.distance < extent * .13 || cross.abs() < extent * extent * .025) {
      return false;
    }
    if (sign != 0 && sign * cross < 0) return false;
    sign = cross;
  }
  return true;
}

JournalShape _line(String name, Offset start, Offset end, bool snap) {
  final delta = end - start;
  final rotation = _snap(delta.direction, snap);
  final length = delta.distance;
  return JournalShape(name, Rect.fromCenter(
    center: start + Offset.fromDirection(rotation, length / 2),
    width: length, height: name == 'Arrow' ? math.max(24.0, length * .32) : 32.0,
  ), rotation);
}

JournalShape _triangle(List<Offset> corners, bool snap) {
  // Select a plausible base; orient the apex above it in local coordinates.
  var base = 0;
  double score(int i) {
    final edge = corners[(i + 1) % 3] - corners[i];
    return edge.distance * (.6 + .4 * math.cos(edge.direction).abs());
  }
  for (var i = 1; i < 3; i++) {
    if (score(i) > score(base)) base = i;
  }
  final a = corners[base], b = corners[(base + 1) % 3];
  final apex = corners[(base + 2) % 3];
  var angle = (b - a).direction;
  if (_rotate(apex - (a + b) / 2, -angle).dy > 0) angle += math.pi;
  angle = _snap(angle, snap);
  final local = _bounds([for (final p in corners) _rotate(p, -angle)]);
  final apexRatio = ((_rotate(apex, -angle).dx - local.left) / local.width)
      .clamp(0.0, 1.0).toDouble();
  return JournalShape('Triangle', _orientedBounds(corners, angle), angle,
    apexRatio: apexRatio);
}

JournalShape? _quad(List<Offset> corners, bool snap) {
  final edges = [for (var i = 0; i < 4; i++) corners[(i + 1) % 4] - corners[i]];
  final lengths = edges.map((p) => p.distance).toList();
  double ratio(int i) => math.min(lengths[i], lengths[(i + 2) % 4]) /
      math.max(lengths[i], lengths[(i + 2) % 4]);
  double parallel(int i) => (_cross(edges[i], edges[(i + 2) % 4]) /
      (lengths[i] * lengths[(i + 2) % 4])).abs();

  // Recognize a trapezoid before a rectangle when a pair of roughly parallel
  // edges has a meaningfully shorter base. Keep its taper and orientation.
  var bases = -1;
  for (var i = 0; i < 2; i++) {
    if (parallel(i) < .34 && ratio(i) < .76 &&
        (bases < 0 || parallel(i) < parallel(bases))) {
      bases = i;
    }
  }
  if (bases >= 0) {
    final bottom = lengths[bases] >= lengths[bases + 2] ? bases : bases + 2;
    final top = (bottom + 2) % 4;
    final bottomMid = (corners[bottom] + corners[(bottom + 1) % 4]) / 2;
    final topMid = (corners[top] + corners[(top + 1) % 4]) / 2;
    var angle = edges[bottom].direction;
    if (_rotate(topMid - bottomMid, -angle).dy > 0) angle += math.pi;
    angle = _snap(angle, snap);
    return JournalShape('Trapezoid', _orientedBounds(corners, angle), angle,
      topRatio: ratio(bases).clamp(.15, .90).toDouble());
  }

  final rightAngles = List.generate(4, (i) =>
    (_angle(edges[i], edges[(i + 1) % 4]) - math.pi / 2).abs());
  if (rightAngles.every((a) => a < .58) &&
      ratio(0) > .64 && ratio(1) > .64 &&
      parallel(0) < .49 && parallel(1) < .49) {
    // Average the undirected edge orientations modulo 90 degrees, so a shaky
    // first edge does not determine the orientation of the entire rectangle.
    var x = 0.0, y = 0.0;
    for (final e in edges) {
      x += math.cos(e.direction * 4);
      y += math.sin(e.direction * 4);
    }
    final angle = _snap(math.atan2(y, x) / 4, snap);
    return JournalShape('Rectangle',
      _orientedBounds(corners, angle, square: snap), angle);
  }
  return null;
}

JournalShape? _oval(List<Offset> points, Rect bounds, bool snap) {
  if (points.length < 8) return null;
  // Try horizontal/vertical axes and the principal direction for tilted ovals.
  var mean = Offset.zero;
  for (final p in points) {
    mean += p;
  }
  mean /= points.length.toDouble();
  var xx = 0.0, yy = 0.0, xy = 0.0;
  for (final p in points) {
    final d = p - mean;
    xx += d.dx * d.dx;
    yy += d.dy * d.dy;
    xy += d.dx * d.dy;
  }
  final angles = [0.0, math.atan2(2 * xy, xx - yy) / 2];
  JournalShape? best;
  var bestError = double.infinity;
  for (final angle in angles) {
    final local = [for (final p in points) _rotate(p, -angle)];
    final box = _bounds(local);
    if (box.width < 10 || box.height < 10) continue;
    var error = 0.0, maxError = 0.0, travel = 0.0, turn = 0.0;
    double? previous;
    for (final p in local) {
      final x = (p.dx - box.center.dx) / (box.width / 2);
      final y = (p.dy - box.center.dy) / (box.height / 2);
      final d = (math.sqrt(x * x + y * y) - 1).abs();
      error += d;
      maxError = math.max(maxError, d);
      final t = math.atan2(y, x);
      if (previous != null) {
        var step = t - previous;
        if (step > math.pi) step -= 2 * math.pi;
        if (step < -math.pi) step += 2 * math.pi;
        turn += step;
        travel += step.abs();
      }
      previous = t;
    }
    // A single, nearly complete loop; reject scribbles or repeated loops.
    final average = error / points.length;
    if (average > .15 || maxError > .36 ||
        turn.abs() < 4.75 || turn.abs() > 7.6 ||
        travel > turn.abs() * 1.22 || average >= bestError) {
      continue;
    }
    final circle = (box.width - box.height).abs() < math.max(box.width, box.height) * .15;
    final center = _rotate(box.center, angle);
    final side = (box.width + box.height) / 2;
    bestError = average;
    best = circle
        ? JournalShape('Circle', Rect.fromCenter(center: bounds.center,
            width: snap ? side : bounds.width, height: snap ? side : bounds.height), 0)
        : JournalShape('Ellipse', Rect.fromCenter(center: center,
            width: box.width, height: box.height), angle);
  }
  return best;
}

// Called once on pointer-up in Shapes mode; normal ink never enters here.
// Bounded recognition work, original freehand stroke if no confident match.
JournalShape? recognizeJournalShape(List<Offset> input, {bool snap = true}) {
  if (input.length < 2 || input.any((p) => !p.isFinite)) return null;
  final points = input.length <= 160 ? input : [
    for (var i = 0; i < 160; i++) input[(i * (input.length - 1) / 159).round()],
  ];
  final bounds = _bounds(points);
  final extent = math.max(bounds.width, bounds.height);
  if (!extent.isFinite || extent < 12) return null;
  var pathLength = 0.0;
  for (var i = 1; i < points.length; i++) {
    pathLength += (points[i] - points[i - 1]).distance;
  }
  final gap = (points.last - points.first).distance;
  if (gap > 12 && pathLength < gap * 1.22 &&
      points.every((p) => _distance(p, points.first, points.last) < extent * .075)) {
    return _line('Line', points.first, points.last, snap);
  }
  // Open arrows: shaft -> tip -> wing -> tip -> other wing.
  final vertices = _simplify(points, math.max(1.5, extent * .045));
  if (vertices.length == 5 &&
      (vertices[1] - vertices[3]).distance < extent * .14) {
    final tip = (vertices[1] + vertices[3]) / 2;
    final shaft = tip - vertices.first;
    final left = vertices[2] - tip, right = vertices[4] - tip;
    final a = _angle(-shaft, left), b = _angle(-shaft, right);
    if (shaft.distance > extent * .56 && a > .12 && a < 1.35 &&
        b > .12 && b < 1.35 && _cross(shaft, left) * _cross(shaft, right) < 0 &&
        left.distance < shaft.distance * .68 && right.distance < shaft.distance * .68) {
      return _line('Arrow', vertices.first, tip, snap);
    }
  }
  // Allow an imperfect closure, including a start/stop in the middle of an edge.
  if (gap > extent * .66 || gap > pathLength * .24 ||
      bounds.width < 10 || bounds.height < 10 || pathLength < extent * 1.8 ||
      points.length < 4) {
    return null;
  }
  final ring = [...points];
  if (ring.last != ring.first) ring.add(ring.first);
  final inferred = _completeCorner(points, extent);
  // A missing corner often makes an otherwise rectangular gesture look
  // pentagonal. Extend the two bordering edges to their intersection first.
  if (inferred != null) {
    for (final scale in [.035, .055, .075]) {
      final corners = _corners(inferred, math.max(1.5, extent * scale));
      if ((corners.length != 3 && corners.length != 4) ||
          !_convex(corners, extent) || !_polygonFits(points, corners, extent)) {
        continue;
      }
      if (corners.length == 3) return _triangle(corners, snap);
      final quad = _quad(corners, snap);
      if (quad != null) return quad;
    }
  }
  JournalShape? star;
  for (final scale in [.025, .035, .055, .075, .095]) {
    final corners = _corners(ring, math.max(1.5, extent * scale));
    if (corners.length == 3 || corners.length == 4) {
      if (!_convex(corners, extent) || !_polygonFits(points, corners, extent)) continue;
      if (corners.length == 3) return _triangle(corners, snap);
      final quad = _quad(corners, snap);
      if (quad != null) return quad;
    }
    if (corners.length >= 8 && corners.length <= 12 && _polygonFits(points, corners, extent)) {
      final radii = corners.map((p) => (p - bounds.center).distance).toList();
      final average = radii.reduce((a, b) => a + b) / radii.length;
      var alternations = 0;
      for (var i = 0; i < radii.length; i++) {
        if ((radii[i] - average) * (radii[(i + 1) % radii.length] - average) < 0) {
          alternations++;
        }
      }
      final turns = [
        for (var i = 0; i < corners.length; i++)
          _cross(
            corners[i] - corners[(i - 1 + corners.length) % corners.length],
            corners[(i + 1) % corners.length] - corners[i],
          ) / ((corners[i] - corners[(i - 1 + corners.length) % corners.length]).distance *
              (corners[(i + 1) % corners.length] - corners[i]).distance),
      ];
      var sharpAlternations = 0;
      for (var i = 0; i < turns.length; i++) {
        if (turns[i] * turns[(i + 1) % turns.length] < -.12) {
          sharpAlternations++;
        }
      }
      if (alternations >= 8 && sharpAlternations >= 8 &&
          radii.reduce((a, b) => math.min(a, b)) < radii.reduce((a, b) => math.max(a, b)) * .73) {
        star = JournalShape('Star', bounds, 0);
      }
    }
  }
  return star ?? _oval(points, bounds, snap);
}

// Find a missing junction only when both bordering strokes support it. Do
// not extrapolate long edges or convert an arbitrary open curve to a polygon.
List<Offset>? _completeCorner(List<Offset> points, double extent) {
  final gap = (points.first - points.last).distance;
  if (gap < extent * .05) return null;
  final v = _simplify(points, math.max(1.0, extent * .022));
  if (v.length < 4) return null;
  final a = v.first, b = v.last;
  final u = a - v[1], w = b - v[v.length - 2];
  if (u.distance < extent * .10 || w.distance < extent * .10) return null;
  final d = _cross(u, w);
  if (d.abs() < u.distance * w.distance * .35) return null;
  final t = _cross(b - a, w) / d;
  final q = _cross(b - a, u) / d;
  if (t < 0 || q < 0) return null;
  final corner = a + u * t;
  if ((corner - a).distance > extent * .40 ||
      (corner - b).distance > extent * .40) {
    return null;
  }
  return [corner, ...points, corner];
}

bool _crossing(Offset a, Offset b, Offset c, Offset d) {
  final ab = b - a, cd = d - c;
  // Proper crossings are not a single closed outline.
  final p = _cross(ab, c - a), q = _cross(ab, d - a);
  final r = _cross(cd, a - c), s = _cross(cd, b - c);
  return p * q < 0 && r * s < 0;
}

/// Fallback for intentional non-geometric outlines, only in Shapes mode.
/// The original contour is simplified at a small tolerance; the final edge
/// closes any modest gap. Open strokes and crossing scribbles stay ink.
JournalShape? recognizeCustomJournalShape(List<Offset> input) {
  if (input.length < 4 || input.any((p) => !p.isFinite)) return null;
  final points = input.length <= 160 ? input : [
    for (var i = 0; i < 160; i++) input[(i * (input.length - 1) / 159).round()],
  ];
  final bounds = _bounds(points);
  final extent = math.max(bounds.width, bounds.height);
  if (bounds.width < 10 || bounds.height < 10 || !extent.isFinite) return null;
  final gap = (points.first - points.last).distance;
  var length = 0.0;
  for (var i = 1; i < points.length; i++) {
    length += (points[i] - points[i - 1]).distance;
  }
  if (gap > extent * .45 || gap > length * .18 || length < extent * 1.8) {
    return null;
  }
  final ring = [...points];
  if (ring.last != ring.first) ring.add(ring.first);
  final corners = _corners(ring, math.max(.8, extent * .009));
  if (corners.length < 3) return null;
  var area = 0.0;
  for (var i = 0; i < corners.length; i++) {
    final next = (i + 1) % corners.length;
    area += _cross(corners[i], corners[next]);
    for (var j = i + 2; j < corners.length; j++) {
      if (i == 0 && j == corners.length - 1) continue;
      if (_crossing(corners[i], corners[next],
          corners[j], corners[(j + 1) % corners.length])) {
        return null;
      }
    }
  }
  if (area.abs() < bounds.width * bounds.height * .20) return null;
  return JournalShape('Custom', bounds, 0, points: [
    for (final p in corners)
      Offset(((p.dx - bounds.left) / bounds.width).clamp(0.0, 1.0).toDouble(),
          ((p.dy - bounds.top) / bounds.height).clamp(0.0, 1.0).toDouble()),
  ]);
}
