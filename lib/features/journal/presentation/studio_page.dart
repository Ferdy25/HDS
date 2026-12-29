part of 'creative_editor.dart';

// Device pages have no fixed aspect ratio. The content is measured in page
// units, so resizing adds usable space without stretching photos or handwriting.
Size _deviceSheet(JournalMap page, Size area) {
  if (page['size'] != 'Device' || area.isEmpty) return sheetSize(page);
  double w = 0, h = 0;
  for (final e in _objects(page, 'elements')) {
    w = math.max(w, _number(e, 'x', 0) + _number(e, 'w', 0));
    h = math.max(h, _number(e, 'y', 0) + _number(e, 'h', 0));
  }
  for (final s in _objects(page, 'strokes')) {
    final raw = s['points'];
    if (raw is List) {
      final bounds = _inkBounds(raw).shift(_inkShift(s));
      w = math.max(w, bounds.right);
      h = math.max(h, bounds.bottom);
    }
  }
  final k = math.max(
    math.max(w / area.width, h / area.height),
    math.max(1.0, 480 / area.shortestSide),
  );
  return area * k;
}

class _Guide {
  double angle = 0;
  Offset? center;
  double half = 40;
  double? edge;
  Offset get along => Offset(math.cos(angle), math.sin(angle));
  Offset get normal => Offset(-along.dy, along.dx);
  Offset project(Offset p, bool first) {
    final delta = p - center!;
    final d = delta.dx * normal.dx + delta.dy * normal.dy;
    if (first) {
      edge = (d.abs() - half).abs() < half * .72
          ? (d < 0 ? -half : half)
          : null;
    }
    return edge == null ? p : p + normal * (edge! - d);
  }
}

class _RulerFace extends CustomPainter {
  const _RulerFace();
  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.width / 2, h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0x99dadfe2),
    );
    final tick = Paint()
      ..color = const Color(0xff29333b)
      ..strokeWidth = 1.3;
    for (var i = -(mid / 10).floor(); i <= mid / 10; i++) {
      final x = mid + 10 * i;
      final length = i == 0
          ? h * .11
          : i % 10 == 0
          ? 17.0
          : i % 5 == 0
          ? 12.0
          : 7.0;
      canvas.drawLine(Offset(x, 0), Offset(x, length), tick);
      canvas.drawLine(Offset(x, h), Offset(x, h - length), tick);
      if (i % 10 == 0) {
        final t = TextPainter(
          text: TextSpan(
            text: '${i.abs() ~/ 2}',
            style: const TextStyle(
              color: Color(0xff1e252d),
              fontWeight: FontWeight.w600,
              fontFamily: 'Roboto',
              fontSize: 15,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        t.paint(
          canvas,
          Offset(
            x - t.width / 2,
            i == 0 ? math.max(1.0, h * .12) : (h - t.height) / 2,
          ),
        );
        t.dispose();
      }
    }
    for (final y in [0.0, h]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), tick);
    }
  }

  @override
  bool shouldRepaint(_RulerFace old) => false;
}

extension _RulerTools on _CreativeEditorScreenState {
  Widget _straightedge() => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      final k = 1 / _pageScale;
      final length = size.longestSide * 3;
      final g = _guide;
      g.half = 42 * k;
      Offset bounded(Offset p) =>
          Offset(p.dx.clamp(0, size.width), p.dy.clamp(0, size.height));
      final center = g.center = bounded(g.center ?? size.center(Offset.zero));
      Offset local(Offset global) =>
          (_pageKey.currentContext!.findRenderObject() as RenderBox)
              .globalToLocal(global);
      return Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            left: center.dx - length / 2,
            top: center.dy - g.half,
            width: length,
            height: g.half * 2,
            child: Transform.rotate(
              angle: g.angle,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    child: CustomPaint(painter: const _RulerFace()),
                  ),
                  Positioned.fill(
                    top: 14 * k,
                    bottom: 14 * k,
                    child: GestureDetector(
                      key: const ValueKey('move-ruler'),
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) => _refreshTools(
                        () => g.center = bounded(
                          g.center! +
                              g.along * d.delta.dx +
                              g.normal * d.delta.dy,
                        ),
                      ),
                      onDoubleTap: () =>
                          _refreshTools(() => g.angle += math.pi / 2),
                    ),
                  ),
                  Center(
                    child: Transform.rotate(
                      angle: -g.angle,
                      child: Transform.scale(
                        scale: k,
                        child: Material(
                          color: homeGlass,
                          borderRadius: BorderRadius.circular(22),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GestureDetector(
                                key: const ValueKey('rotate-ruler'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () =>
                                    _refreshTools(() => g.angle += math.pi / 2),
                                onPanUpdate: (d) => _refreshTools(() {
                                  final a =
                                      (local(d.globalPosition) - center)
                                          .direction +
                                      math.pi;
                                  final nearest =
                                      (a / (math.pi / 4)).round() * math.pi / 4;
                                  g.angle = (nearest - a).abs() < .055
                                      ? nearest
                                      : a;
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 9,
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.rotate_right,
                                        color: homeHighlight,
                                        size: 19,
                                      ),
                                      Text(
                                        ' ${(g.angle * 180 / math.pi).round() % 360}°',
                                        style: const TextStyle(
                                          color: hdsInk,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Hide ruler',
                                onPressed: () =>
                                    _refreshTools(() => _ruler = false),
                                icon: const Icon(
                                  Icons.close,
                                  color: hdsInk,
                                  size: 19,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

StrutStyle? _ruledStrut(JournalMap e) =>
    e['lineGrid'] == null && e['type'] != 'text'
    ? null
    : StrutStyle(
        fontFamily: journalFont(e['font']),
        fontSize: _number(e, 'fontSize', 23),
        height: _number(e, 'lineHeight', 1.25),
        forceStrutHeight: e['lineGrid'] != null,
      );

TextStyle _gridStyle(JournalMap e) => TextStyle(
  fontFamily: journalFont(e['font']),
  fontSize: _number(e, 'fontSize', 23),
  height: _number(e, 'lineHeight', 1.25),
  color: _color(e, 'ink', 0xff222222),
  letterSpacing: _number(e, 'spacing', 0),
  fontWeight: e['bold'] == true ? FontWeight.bold : FontWeight.normal,
  fontStyle: e['italic'] == true ? FontStyle.italic : FontStyle.normal,
  decoration: TextDecoration.combine([
    if (e['underline'] == true) TextDecoration.underline,
    if (e['strike'] == true) TextDecoration.lineThrough,
  ]),
);
