part of 'creative_editor.dart';

// Values are in page units. Keep the document representation backwards
// compatible: even a client that ignores nib options gets a regular stroke.
const _nibs = ['Fountain Pen', 'Ball Pen', 'Brush Pen', 'Pencil', 'Marker'];
const _stamps = [
  'Star',
  'Heart',
  'Check',
  'Sparkle',
  'Flower',
  'Diamond',
  'Dot',
];
const _tapes = ['Solid', 'Stars', 'Hearts', 'Dots', 'Diamonds'];

class _Nib {
  _Nib(this.name);
  final String name;
  late double width = switch (name) {
    'Pencil' => 2,
    'Handwriting' => 2,
    'Ball Pen' => 3,
    'Brush Pen' => 10,
    'Highlighter' => 24,
    'Tape' => 30,
    'Stamps' => 32,
    'Marker' => 9,
    'Eraser' => 26,
    _ => 5,
  };
  double get maxWidth => switch (name) {
    'Stamps' || 'Tape' || 'Eraser' => 96,
    'Highlighter' || 'Brush Pen' || 'Marker' => 64,
    _ => 24,
  };
  String eraseMode = "Partial";
  bool onlyHighlight = false;
  bool darkPaper = false;
  int? _chosen;
  set ink(int value) => _chosen = value;
  int get ink =>
      _chosen ??
      switch (name) {
        'Highlighter' => 0xffffe12c,
        'Tape' => 0xff23637a,
        'Stamps' => 0xffec585f,
        'Laser Pointer' => 0xffff2828,
        'Marker' => 0xff2170cf,
        'Shapes' => 0xffe98c30,
        _ => darkPaper ? 0xfff9f7f4 : 0xff20212a,
      };
  double hardness = .44;
  double sharpness = .52;
  double sensitivity = .68;
  double flatness = .26;
  double opacity = .54;
  double spacing = 1.40;
  bool chisel = false;
  bool snap = true, filled = false;
  bool shapeOutline = true;
  int shapeFill = 0xffe98c30;
  double shapeOpacity = 1;
  int get shapeFillColor => shapeFill;
  late bool straight = name == 'Tape';
  String stamp = _stamps.first;
  String pattern = _tapes.first;
  bool get variable => name == 'Fountain Pen' || name == 'Brush Pen';
  JournalMap style() => {
    'tool': name,
    if (name == 'Eraser') ...{
      'eraseMode': eraseMode,
      'onlyHighlight': onlyHighlight,
    },
    'smooth': true,
    if (name == 'Shapes') ...{
      'shape': 'Auto', 'snap': snap, 'solid': filled,
      'shapeOutline': shapeOutline, 'shapeFillColor': shapeFillColor,
      'shapeFillOpacity': shapeOpacity,
    },
    if (darkPaper && name == 'Highlighter') 'lighten': true,
    'ink': ink,
    'width': width,
    'highlight': name == 'Highlighter',
    if (variable) ...{
      'nibVersion': 2,
      'sharpness': sharpness,
      'sensitivity': sensitivity,
      if (name == 'Fountain Pen') 'flatness': flatness,
    },
    if (name == 'Highlighter') ...{'opacity': opacity, 'chisel': chisel},
    if (name == 'Tape') 'pattern': pattern,
    if (name == 'Stamps') ...{'stamp': stamp, 'spacing': spacing},
    if (name == 'Pencil') ...{
      'grain': true,
      'graphite': 1,
      'hardness': hardness,
      'sensitivity': sensitivity,
    },
  };
}

Offset _sample(List p) =>
    Offset((p.first as num).toDouble(), (p[1] as num).toDouble());

double _distance2(Offset p, Offset a, Offset b) {
  final ab = b - a;
  if (ab.distanceSquared == 0) return (p - a).distanceSquared;
  final ap = p - a;
  final u = ((ap.dx * ab.dx + ap.dy * ab.dy) / ab.distanceSquared).clamp(
    0.0,
    1.0,
  );
  return (ap - ab * u).distanceSquared;
}

// Only the live path changes while a pointer is moving. Mutate the editor
// once per completed gesture, including for an eraser sweep.
class _LiveInk extends ChangeNotifier {
  int? pointer;
  String? pageId;
  bool straight = false;
  JournalMap style = {};
  final points = <Offset>[];
  final pressure = <double>[];
  final times = <int>[];
  final erased = <String>{};
  void clear() {
    if (pointer == null) return;
    pointer = null;
    pageId = null;
    points.clear();
    pressure.clear();
    erased.clear();
    times.clear();
    notifyListeners();
  }

  void add(
    Offset point,
    PointerEvent e,
    List<JournalMap> strokes,
    bool hideTape,
  ) {
    if (points.isNotEmpty && (points.last - point).distanceSquared < .12) {
      return;
    }
    if (style['tool'] == 'Eraser') {
      final previous = points.lastOrNull ?? point;
      if (style['eraseMode'] != 'Object') {
        final radius = _number(style, 'width', 26) / 2;
        for (final stroke in strokes) {
          if ((style['onlyHighlight'] == true &&
                  stroke['tool'] != 'Highlighter' &&
                  stroke['highlight'] != true) ||
              (hideTape && stroke['tool'] == 'Tape') ||
              erased.contains(stroke['id'])) {
            continue;
          }
          if (_inkHit(stroke, previous, point, radius)) {
            erased.add(stroke['id'] as String);
          }
        }
      }
      if (points.length >= 2 &&
          _distance2(previous, points[points.length - 2], point) < .025) {
        points.removeLast();
      }
    }
    if (straight && points.length == 2) {
      points.removeLast();
      if (pressure.isNotEmpty) pressure.removeLast();
    }
    if (style['tool'] == 'Handwriting') times.add(e.timeStamp.inMilliseconds);
    points.add(point);
    if (style.containsKey('sensitivity') &&
        e.kind == PointerDeviceKind.stylus &&
        e.pressureMax > e.pressureMin) {
      final value =
          ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin))
              .clamp(0.0, 1.0);
      pressure.add((value * 255).round() / 255);
    }
    notifyListeners();
  }

  JournalMap finish() => {
    ...style,
    'id': journalId(),
    'points': [
      for (final (i, p) in points.indexed)
        [p.dx, p.dy, if (i < pressure.length) (pressure[i] * 255).round()],
    ],
  };
}

Path _inkPath(List<Offset> points) {
  final p = Path()..moveTo(points.first.dx, points.first.dy);
  for (int i = 1; i < points.length - 1; i++) {
    final a = points[i], b = (a + points[i + 1]) / 2;
    p.quadraticBezierTo(a.dx, a.dy, b.dx, b.dy);
  }
  return p..lineTo(points.last.dx, points.last.dy);
}

// Sweep a variable-width nib along both edges of one continuous ribbon.
// Finger and mouse input use distance between samples as a speed estimate.
void _ribbon(
  Canvas c,
  List<Offset> pts,
  List<double> pressure,
  JournalMap s,
  Paint paint,
) {
  final sharp = _number(s, 'sharpness', .52);
  final sensitivity = _number(s, 'sensitivity', .68);
  final flatness = _number(s, 'flatness', 0);
  final brush = s['tool'] == 'Brush Pen';
  final modern = s['nibVersion'] == 2;
  if (modern && pts.length == 2) {
    pts = [
      for (int i = 0; i <= 12; i++) Offset.lerp(pts.first, pts.last, i / 12)!,
    ];
    if (pressure.length == 2) {
      pressure = [
        for (int i = 0; i <= 12; i++)
          pressure.first + (pressure.last - pressure.first) * i / 12,
      ];
    }
  }
  final left = <Offset>[], right = <Offset>[];
  final w = paint.strokeWidth * .5;
  double last = w;
  for (int i = 0; i < pts.length; i++) {
    final t = pts[math.min(i + 1, pts.length - 1)] - pts[math.max(i - 1, 0)];
    final length = t.distance;
    if (length < .0001) continue;
    final normal = Offset(-t.dy, t.dx) / length;
    final force = i < pressure.length
        ? pressure[i]
        : (1 - length / 52).clamp(.18, .94);
    final taper = (math.min(i, pts.length - 1 - i) / (brush ? 5 : 3)).clamp(
      0.0,
      1.0,
    );
    final edge = 1 - sharp * (1 - taper) * (brush ? 1 : .8);
    final angle =
        1 - flatness * .86 * (1 - (normal.dx * .76 + normal.dy * .65).abs());
    final radius =
        w * (1 + sensitivity * (force - .5) * (brush ? 1.8 : 1.45)) * angle;
    last = i == 0 ? radius : last * .46 + radius * .54;
    var half = last * edge;
    if (modern) {
      final u = i / (pts.length - 1);
      if (brush) {
        final belly = math.pow(math.sin(math.pi * u).abs(), .64).toDouble();
        final load = .90 + sensitivity * (force - .46);
        half =
            (w + .34) *
            (.08 + 1.46 * belly) *
            load.clamp(.28, 1.4) *
            (1.12 - .32 * u);
        half *= 1 - sharp * .8 * (1 - belly);
      } else {
        final slant = (normal.dx * .84 - normal.dy * .54).abs();
        half =
            (w + .14) *
            (.31 + .94 * slant) *
            (1 + sensitivity * (force - .5)) *
            (1 - .8 * flatness * (1 - slant)) *
            (1 - sharp * .38 * (1 - taper));
      }
    }
    final delta = normal * math.max(.09, half);
    left.add(pts[i] + delta);
    right.add(pts[i] - delta);
  }
  paint.style = PaintingStyle.fill;
  if (left.isEmpty) {
    c.drawCircle(pts.first, w, paint);
    return;
  }
  final ribbon = _inkPath(left);
  final reverse = right.reversed.toList();
  ribbon.lineTo(reverse.first.dx, reverse.first.dy);
  for (var i = 1; i < reverse.length - 1; i++) {
    final a = reverse[i], b = (a + reverse[i + 1]) / 2;
    ribbon.quadraticBezierTo(a.dx, a.dy, b.dx, b.dy);
  }
  ribbon.lineTo(reverse.last.dx, reverse.last.dy);
  c.drawPath(ribbon..close(), paint);
  if (modern && brush && left.length > 2) {
    final hairs = Paint()
      ..color = paint.color.withValues(alpha: .52)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (w * .14).clamp(.24, 1.2);
    for (final side in [-1, 1]) {
      final strand = <Offset>[];
      for (var i = 1; i < left.length - 1; i++) {
        final u = i / (left.length - 1);
        final off = (left[i] - right[i]) * .5;
        strand.add(
          (left[i] + right[i]) * .5 +
              off * side.toDouble() * (1.12 + .12 * math.sin(u * 8 + side)),
        );
      }
      c.drawPath(_inkPath(strand), hairs);
    }
    return;
  }
  for (final i in [0, left.length - 1]) {
    c.drawCircle(
      (left[i] + right[i]) * .5,
      (left[i] - right[i]).distance * .5,
      paint,
    );
  }
}

Path _stampPath(String name) {
  final path = Path();
  switch (name) {
    case 'Check':
      path.addPolygon(const [
        Offset(-.48, 0),
        Offset(-.34, -.14),
        Offset(-.12, .09),
        Offset(.34, -.41),
        Offset(.49, -.27),
        Offset(-.11, .41),
      ], true);
    case 'Heart':
      path.moveTo(0, .45);
      path.cubicTo(-1, -.21, -.25, -.7, 0, -.29);
      path.cubicTo(.25, -.7, 1, -.21, 0, .45);
      path.close();
    case 'Flower':
      for (var i = 0; i < 6; i++) {
        final a = i * math.pi / 3;
        path.addOval(
          Rect.fromCircle(center: Offset.fromDirection(a, .27), radius: .20),
        );
      }
      path.addOval(Rect.fromCircle(center: Offset.zero, radius: .12));
      path.fillType = PathFillType.evenOdd;
    case 'Dot':
      path.addOval(const Rect.fromLTWH(-.46, -.46, .92, .92));
    default:
      final count = name == 'Star' ? 5 : 4;
      final inner = switch (name) {
        'Diamond' => .35,
        'Sparkle' => .14,
        _ => .24,
      };
      path.addPolygon([
        for (int i = 0; i < count * 2; i++)
          Offset.fromDirection(
            -math.pi / 2 + i * math.pi / count,
            i.isEven ? .50 : inner,
          ),
      ], true);
  }
  return path;
}

void _stamp(
  Canvas canvas,
  Path shape,
  Offset center,
  double size,
  Color color, [
  double angle = 0,
]) {
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(angle);
  canvas.scale(size);
  canvas.drawPath(shape, Paint()..color = color);
  canvas.restore();
}

void _pattern(
  Canvas canvas,
  Path path,
  JournalMap s,
  Offset start,
  Paint paint,
) {
  final tape = s['tool'] == 'Tape';
  final w = paint.strokeWidth;
  final shape = _stampPath(
    tape
        ? switch (s['pattern']) {
            'Hearts' => 'Heart',
            'Diamonds' => 'Diamond',
            'Dots' => 'Dot',
            _ => 'Star',
          }
        : s['stamp'] as String? ?? 'Star',
  );
  final gap = math.max(1.0, w * (tape ? .63 : _number(s, 'spacing', 1.4)));
  final light = paint.color.computeLuminance() < .40;
  if (!tape) _stamp(canvas, shape, start, w, paint.color);
  for (final m in path.computeMetrics()) {
    for (var i = tape ? 0 : 1; i * gap <= m.length; i++) {
      final t = m.getTangentForOffset(i * gap);
      if (t == null) continue;
      if (!tape) {
        _stamp(canvas, shape, t.position, w, paint.color);
      } else {
        final n = Offset(-t.vector.dy, t.vector.dx);
        final a = t.position + n * ((i.isEven ? -.14 : .14) * w);
        final shade = light
            ? (i % 3 == 0 ? const Color(0xffffd75a) : Colors.white)
            : const Color(0xff243450);
        _stamp(
          canvas,
          shape,
          a,
          w * (i.isEven ? .42 : .32),
          shade,
          t.vector.direction,
        );
        canvas.drawCircle(
          t.position - n * ((i.isEven ? -.26 : .26) * w),
          w * .043,
          Paint()..color = shade,
        );
      }
    }
  }
}

({Rect rect, double rotation}) _shapeFrame(List<Offset> pts, JournalMap s) {
  final name = s['shape'];
  final start = pts.first;
  final drag = pts.last - start;
  final single = drag.distance < 4;
  if (name == 'Line' || name == 'Arrow') {
    final length = single ? 100.0 : drag.distance;
    final angle = single ? 0.0 : drag.direction;
    final step = math.pi / 4;
    final nearest = (angle / step).round() * step;
    final rotation = s['snap'] == true && (angle - nearest).abs() < .14
        ? nearest
        : angle;
    return (
      rect: Rect.fromCenter(
        center: start + Offset.fromDirection(rotation, length * .5),
        width: length,
        height: name == 'Arrow' ? math.max(24.0, length * .32) : 32.0,
      ),
      rotation: rotation,
    );
  }
  final width = single ? 85.0 : math.max(12.0, drag.dx.abs());
  var height = single ? 85.0 : math.max(12.0, drag.dy.abs());
  if (s['snap'] == true && (height - width).abs() < width * .15) height = width;
  return (
    rect: Rect.fromLTWH(
      start.dx - (drag.dx < 0 ? width : 0),
      start.dy - (drag.dy < 0 ? height : 0),
      width,
      height,
    ),
    rotation: 0.0,
  );
}

void _drawInk(
  Canvas c,
  List<Offset> pts,
  List<double> pressure,
  JournalMap s, {
  bool isolated = false,
}) {
  if (pts.isEmpty) return;
  final name = s['tool'];
  final width = _number(s, 'width', 4).clamp(.25, 256.0);
  final color = _color(s, 'ink', 0xff222222);
  if (name == 'Pencil' && s['graphite'] == 1) {
    _graphite(c, pts, pressure, s, width, color);
    return;
  }
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width;
  final path = s['smooth'] == true
      ? _inkPath(pts)
      : (Path()..addPolygon(pts, false));
  if (name == 'Shapes' && s['shape'] != 'Auto') {
    final shape = _shapeFrame(pts, s);
    final rect = shape.rect;
    c.save();
    c.translate(rect.center.dx, rect.center.dy);
    c.rotate(shape.rotation);
    c.translate(-rect.width / 2, -rect.height / 2);
    _ShapePainter(
      s['shape'],
      color,
      solid: s['solid'] == true,
      thickness: width,
    ).paint(c, rect.size);
    c.restore();
    return;
  }
  if (name == 'Eraser') {
    c.drawCircle(
      pts.last,
      width * .5,
      paint
        ..color = homeBackground
        ..strokeWidth = 2,
    );
    c.drawCircle(
      pts.last,
      width * .5,
      paint
        ..color = Colors.white
        ..strokeWidth = 1,
    );
    return;
  }
  if (name == 'Stamps') {
    _pattern(c, path, s, pts.first, paint);
    return;
  }
  if (name == 'Tape' || name == 'Marker' || s['chisel'] == true) {
    paint.strokeCap = StrokeCap.square;
  }
  if (s['highlight'] == true || name == 'Highlighter') {
    // Single pass per stroke. The pigment darkens paper but preserves black
    // letters and previous ink. Separate passes build up like marker ink.
    paint.color = color.withValues(
      alpha: _number(s, 'opacity', .35).clamp(.06, 1.0),
    );
    if (!isolated && s['opacity'] != null) {
      paint.blendMode = s['lighten'] == true
          ? BlendMode.screen
          : BlendMode.multiply;
    }
  } else if (name == 'Pencil') {
    paint.color = color.withValues(alpha: .71);
  }
  if (pts.length == 1) {
    paint.style = PaintingStyle.fill;
    if (paint.strokeCap == StrokeCap.square) {
      c.drawRect(
        Rect.fromCenter(center: pts.first, width: width, height: width),
        paint,
      );
    } else {
      c.drawCircle(pts.first, width * .5, paint);
    }
    if (name == 'Tape' && s['pattern'] != null && s['pattern'] != 'Solid') {
      _stamp(
        c,
        _stampPath(switch (s['pattern']) {
          'Hearts' => 'Heart',
          'Dots' => 'Dot',
          'Diamonds' => 'Diamond',
          _ => 'Star',
        }),
        pts.first,
        width * .5,
        color.computeLuminance() < .4 ? Colors.white : homeBackground,
      );
    }
    return;
  }
  if (name == 'Brush Pen' || name == 'Fountain Pen') {
    _ribbon(c, pts, pressure, s, paint);
    return;
  }
  if (name == 'Brush') {
    // Older notebooks stored the speed-sensitive brush without a nib preset.
    for (var i = 1; i < pts.length; i++) {
      paint.strokeWidth =
          width * (1.3 - (pts[i] - pts[i - 1]).distance / 24).clamp(.28, 1.25);
      c.drawLine(pts[i - 1], pts[i], paint);
    }
    return;
  }
  if (name == 'Pencil' && s['grain'] == true) {
    final rand = math.Random(231);
    paint.color = color.withValues(alpha: .41);
    c.drawPath(path, paint);
    paint.strokeWidth = math.max(.24, width * .16);
    paint.color = color.withValues(alpha: .33);
    for (int j = 0; j < 3; j++) {
      c.drawPath(
        _inkPath([
          for (final p in pts)
            p + Offset(rand.nextDouble() - .5, rand.nextDouble() - .5) * width,
        ]),
        paint,
      );
    }
    return;
  }
  c.drawPath(path, paint);
  if (name == 'Tape' && s['pattern'] != null && s['pattern'] != 'Solid') {
    _pattern(c, path, s, pts.first, paint);
  }
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.strokes, {this.origin = Offset.zero, this.eraser, this.selection})
    : super(repaint: selection ?? eraser);
  final _InkSelection? selection;
  final List<JournalMap> strokes;
  final Offset origin;
  final _LiveInk? eraser;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    final viewport = canvas.getLocalClipBounds();
    for (final stroke in strokes) {
      final block = selection;
      var shift = _inkShift(stroke);
      if (block != null && block.resizing && block.ids.contains(stroke['id'])) {
        canvas.save();
        canvas.translate(block.pivot.dx, block.pivot.dy);
        canvas.scale(block.scale);
        canvas.translate(shift.dx - block.pivot.dx, shift.dy - block.pivot.dy);
        _paintStroke(canvas, stroke, null, canvas.getLocalClipBounds());
        canvas.restore();
        continue;
      }
      if (block != null && block.moving && block.ids.contains(stroke['id'])) {
        shift += block.delta;
      }
      if (shift == Offset.zero) {
        _paintStroke(canvas, stroke, eraser, viewport);
      } else {
        canvas.save();
        canvas.translate(shift.dx, shift.dy);
        _paintStroke(canvas, stroke, eraser, viewport.shift(-shift));
        canvas.restore();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StrokePainter old) =>
      old.strokes != strokes || old.origin != origin ||
      old.eraser != eraser || old.selection != selection;
}

class _LivePainter extends CustomPainter {
  _LivePainter(this.live, this.origin) : super(repaint: live);
  final _LiveInk live;
  final Offset origin;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    _drawInk(canvas, live.points, live.pressure, live.style);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LivePainter old) =>
      live != old.live || old.origin != origin;
}

bool _touchesObject(JournalMap obj, List<Offset> points, double r) {
  if (obj['locked'] == true) return false;
  final rect = Rect.fromLTWH(
    _number(obj, 'x', 0),
    _number(obj, 'y', 0),
    _number(obj, 'w', 100),
    _number(obj, 'h', 100),
  );
  final angle = -_number(obj, 'rotation', 0);
  final c = math.cos(angle), s = math.sin(angle);
  Offset? last;
  for (final value in points) {
    final v = value - rect.center;
    final p = rect.center + Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
    final n = last == null ? 1 : math.max(1, ((last - p).distance / r).ceil());
    for (var i = 1; i <= n; i++) {
      if (rect.inflate(r).contains(Offset.lerp(last ?? p, p, i / n)!)) {
        return true;
      }
    }
    last = p;
  }
  return false;
}
