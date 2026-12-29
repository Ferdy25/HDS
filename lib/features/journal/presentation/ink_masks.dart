part of 'creative_editor.dart';

// One bounding box per immutable list. Weak keys keep closed books collectible.
final _bounds = Expando<Rect>();
Offset? _validSample(dynamic raw) {
  if (raw is! List || raw.length < 2 || raw[0] is! num || raw[1] is! num) {
    return null;
  }
  final p = _sample(raw);
  return p.isFinite && p.dx.abs() < 1e8 && p.dy.abs() < 1e8 ? p : null;
}

Rect _inkBounds(List raw) {
  final known = _bounds[raw];
  if (known != null) return known;
  var l = double.infinity, t = l, r = -l, b = r;
  for (final pair in raw) {
    final p = _validSample(pair);
    if (p == null) continue;
    l = math.min(l, p.dx);
    r = math.max(r, p.dx);
    t = math.min(t, p.dy);
    b = math.max(b, p.dy);
  }
  return _bounds[raw] = l.isFinite ? Rect.fromLTRB(l, t, r, b) : Rect.zero;
}

double _footprint(JournalMap s) {
  final w = _number(s, 'width', 4).clamp(.25, 256.0);
  return w *
      (s['nibVersion'] == 2 && s['tool'] == 'Brush Pen'
          ? 1.45
          : s['tool'] == 'Fountain Pen' || s['tool'] == 'Brush Pen'
          ? .95
          : .55);
}

bool _hitSegment(Offset a, Offset b, Offset p, Offset q, double r) {
  if (_distance2(a, p, q) <= r * r ||
      _distance2(b, p, q) <= r * r ||
      _distance2(p, a, b) <= r * r ||
      _distance2(q, a, b) <= r * r) {
    return true;
  }
  double side(Offset u, Offset v, Offset w) =>
      (v.dx - u.dx) * (w.dy - u.dy) - (v.dy - u.dy) * (w.dx - u.dx);
  return side(a, b, p) * side(a, b, q) < 0 && side(p, q, a) * side(p, q, b) < 0;
}

bool _inkHit(JournalMap s, Offset a, Offset b, double r) {
  final raw = s['points'];
  if (raw is! List || raw.isEmpty) return false;
  final shift = _inkShift(s);
  a -= shift;
  b -= shift;
  final width = r + _footprint(s);
  if (!_inkBounds(raw)
      .inflate(width)
      .overlaps(Rect.fromPoints(a, b).inflate(.01))) {
    return false;
  }
  Offset? previous;
  for (final pair in raw) {
    final p = _validSample(pair);
    if (p == null) continue;
    if (_hitSegment(a, b, previous ?? p, p, width)) return true;
    previous = p;
  }
  return false;
}

// Keep only the portions of the gesture near this stroke. Restart on each
// re-entry to avoid cutting a phantom diagonal between two separate passes.
List<JournalMap> _nearbyCuts(
  JournalMap stroke,
  List<Offset> points,
  double radius,
) {
  final shift = _inkShift(stroke);
  final box = _inkBounds(stroke['points'])
      .inflate(_footprint(stroke) + radius + 1);
  final cuts = <JournalMap>[];
  List<List<double>>? path;
  for (int i = 0; i < points.length; i++) {
    final p = points[i] - shift, a = points[math.max(0, i - 1)] - shift;
    if (!box.overlaps(Rect.fromPoints(a, p).inflate(.01))) {
      path = null;
      continue;
    }
    if (path == null) {
      path = [
        [a.dx, a.dy],
      ];
      cuts.add({'points': path, 'r': radius});
    }
    if (p != a) path.add([p.dx, p.dy]);
  }
  return cuts;
}

// Avoid polygon booleans with thousands of self intersections. All clearing
// happens inside a tightly clipped stroke layer. Paper and objects stay intact.
void _clearTrace(Canvas c, Iterable<Offset> samples, double radius) {
  if (!radius.isFinite || radius <= 0) return;
  final r = radius.clamp(.125, 128.0);
  final pen = Paint()
    ..blendMode = BlendMode.clear
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2 * r
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  var path = Path(), count = 0;
  Offset? last;
  for (final p in samples) {
    if (last == p) continue;
    if (last == null) {
      path.moveTo(p.dx, p.dy);
    } else {
      path.lineTo(p.dx, p.dy);
    }
    last = p;
    if (++count >= 256) {
      c.drawPath(path, pen);
      path = Path()..moveTo(p.dx, p.dy);
      count = 1;
    }
  }
  if (count > 1) {
    c.drawPath(path, pen);
  } else if (last != null) {
    c.drawCircle(last, r, pen..style = PaintingStyle.fill);
  }
}

void _paintStroke(Canvas c, JournalMap s, _LiveInk? eraser, Rect viewport) {
  final raw = s['points'];
  if (raw is! List || raw.isEmpty) return;
  final bounds = _inkBounds(raw).inflate(_footprint(s) + 2);
  if (!viewport.overlaps(bounds)) return;
  final live = eraser?.erased.contains(s['id']) == true;
  if (live && eraser!.style['eraseMode'] != 'Partial') return;
  final masks = s['cuts'];
  final masked = live || (masks is List && masks.isNotEmpty);
  final pts = <Offset>[], pressure = <double>[];
  for (final sample in raw) {
    final p = _validSample(sample);
    if (p == null) continue;
    pts.add(p);
    if (sample.length >= 3 && sample[2] is num) {
      pressure.add((sample[2] as num) / 255);
    }
  }
  if (!masked) {
    _drawInk(c, pts, pressure, s);
    return;
  }
  final blend =
      (s['tool'] == 'Highlighter' || s['highlight'] == true) &&
      s['opacity'] != null;
  Rect? affected;
  void include(Rect box) {
    if (box.overlaps(bounds)) affected = affected?.expandToInclude(box) ?? box;
  }

  if (masks is List) {
    for (final mask in masks) {
      if (mask is! Map || mask['points'] is! List || mask['r'] is! num) {
        continue;
      }
      final r = (mask['r'] as num).toDouble();
      if (r.isFinite && r > 0) {
        include(_inkBounds(mask['points']).inflate(r + 2));
      }
    }
  }
  if (live && eraser!.points.isNotEmpty) {
    var extent = Rect.fromPoints(eraser.points.first, eraser.points.first);
    for (final p in eraser.points) {
      extent = extent.expandToInclude(Rect.fromPoints(p, p));
    }
    include(extent.shift(-_inkShift(s)).inflate(_number(eraser.style, 'width', 26) / 2 + 2));
  }
  if (affected == null || !affected!.overlaps(viewport)) {
    _drawInk(c, pts, pressure, s);
    return;
  }
  final region = bounds.intersect(viewport).intersect(affected!);
  if (region.isEmpty) {
    _drawInk(c, pts, pressure, s);
    return;
  }
  c.save();
  c.clipRect(region, clipOp: ClipOp.difference, doAntiAlias: false);
  _drawInk(c, pts, pressure, s);
  c.restore();
  c.save();
  c.clipRect(region, doAntiAlias: false);
  c.saveLayer(
    region,
    Paint()
      ..blendMode = blend
          ? (s['lighten'] == true ? BlendMode.screen : BlendMode.multiply)
          : BlendMode.srcOver,
  );
  try {
    _drawInk(c, pts, pressure, s, isolated: true);
    if (masks is List) {
      for (final mask in masks) {
        if (mask is! Map || mask['points'] is! List || mask['r'] is! num) {
          continue;
        }
        final path = mask['points'] as List;
        final r = (mask['r'] as num).toDouble();
        if (!r.isFinite || !_inkBounds(path).inflate(r + 1).overlaps(region)) {
          continue;
        }
        _clearTrace(c, path.map(_validSample).whereType<Offset>(), r);
      }
    }
    if (live) {
      final shift = _inkShift(s);
      _clearTrace(c, eraser!.points.map((p) => p - shift), _number(eraser.style, 'width', 26) / 2);
    }
  } finally {
    c.restore();
    c.restore();
  }
}
