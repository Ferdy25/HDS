part of 'creative_editor.dart';

// Positions and eraser masks share a stroke-local coordinate system. Moving a
// block changes two numbers per stroke, keeping undo independent of point count.
Offset _inkShift(JournalMap stroke) => Offset(
  _number(stroke, 'inkX', 0),
  _number(stroke, 'inkY', 0),
);

int _inkLevel(JournalMap stroke) => (stroke['inkZ'] as int?) ?? 0;

List<JournalMap> _orderedInk(JournalMap page, {bool hideTape = false}) {
  final strokes = _objects(page, 'strokes');
  if (!hideTape && !strokes.any((s) => _inkLevel(s) != 0)) return strokes;
  final levels = <int, List<JournalMap>>{};
  for (final s in strokes) {
    if (hideTape && s['tool'] == 'Tape') continue;
    (levels[_inkLevel(s)] ??= []).add(s);
  }
  final ordered = levels.keys.toList()..sort();
  return [for (final z in ordered) ...levels[z]!];
}

Rect _inkRect(JournalMap s) =>
    _inkBounds(s['points'] as List).inflate(_footprint(s)).shift(_inkShift(s));

bool _crossesInk(JournalMap s, Rect box) {
  final bounds = _inkRect(s);
  if (!bounds.overlaps(box)) return false;
  if (box.left <= bounds.left && box.top <= bounds.top &&
      box.right >= bounds.right && box.bottom >= bounds.bottom) {
    return true;
  }
  return _inkHit(s, box.topLeft, box.topRight, 0) ||
      _inkHit(s, box.topRight, box.bottomRight, 0) ||
      _inkHit(s, box.bottomRight, box.bottomLeft, 0) ||
      _inkHit(s, box.bottomLeft, box.topLeft, 0);
}

class _InkSelection extends ChangeNotifier {
  final ids = <String>{};
  Rect? bounds;
  String? page;
  bool marquee = false;
  Offset start = Offset.zero, delta = Offset.zero;
  bool moving = false;

  void cancel() {
    marquee = false;
    moving = false;
    delta = Offset.zero;
    notifyListeners();
  }

  void clear() {
    ids.clear();
    page = null;
    bounds = null;
    cancel();
  }

  void select(String pageId, List<JournalMap> strokes, Iterable<JournalMap> hit) {
    final chosen = hit.toList();
    final groups = chosen.map((s) => s['inkGroup']).whereType<String>().toSet();
    ids
      ..clear()
      ..addAll(chosen.map((s) => s['id']).whereType<String>());
    page = pageId;
    bounds = null;
    for (final s in strokes) {
      if (groups.contains(s['inkGroup']) && s['id'] is String) {
        ids.add(s['id'] as String);
      }
      if (!ids.contains(s['id'])) continue;
      final box = _inkRect(s);
      bounds = bounds?.expandToInclude(box) ?? box;
    }
    cancel();
  }

  void update(Offset value) {
    delta = value;
    notifyListeners();
  }
}

class _InkFrame extends CustomPainter {
  _InkFrame(this.selection, this.origin, this.unit) : super(repaint: selection);
  final _InkSelection selection;
  final Offset origin;
  final double unit;
  @override
  void paint(Canvas canvas, Size size) {
    final marquee = selection.marquee;
    final area = marquee
        ? Rect.fromPoints(selection.start, selection.start + selection.delta)
        : selection.bounds?.shift(selection.delta).inflate(6 * unit);
    if (area == null) return;
    final frame = RRect.fromRectAndRadius(area.shift(origin), Radius.circular(5 * unit));
    if (marquee) {
      canvas.drawRRect(frame, Paint()..color = const Color(0x24ff8700));
    }
    final outline = Paint()..style = PaintingStyle.stroke;
    canvas.drawRRect(frame, outline..color = Colors.white..strokeWidth = 3 * unit);
    canvas.drawRRect(frame, outline..color = _selectionAccent..strokeWidth = 1.6 * unit);
  }

  @override
  bool shouldRepaint(_InkFrame old) =>
      selection != old.selection || origin != old.origin || unit != old.unit;
}

// Only intercept visible ink. The rest of the surface still belongs to
// page turning, object handles, typing and canvas navigation.
JournalMap? _strokeAt(Iterable<JournalMap> topFirst, Offset at, double slop) {
  for (final stroke in topFirst) {
    if (!_inkHit(stroke, at, at, slop)) continue;
    final masks = stroke['cuts'];
    if (masks is List) {
      final local = at - _inkShift(stroke);
      final erased = masks.whereType<JournalMap>().any((cut) {
        final radius = _number(cut, 'r', 0);
        final points = cut['points'];
        if (points is! List || radius <= 0) return false;
        Offset? last;
        for (final pair in points) {
          final p = _validSample(pair);
          if (p == null) continue;
          if (_distance2(local, last ?? p, p) <= radius * radius) return true;
          last = p;
        }
        return false;
      });
      if (erased) continue;
    }
    return stroke;
  }
  return null;
}

class _InkTarget extends CustomPainter {
  const _InkTarget(this.accepts);
  final bool Function(Offset) accepts;

  @override
  bool hitTest(Offset position) => accepts(position);

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool shouldRepaint(_InkTarget old) => false;
}

extension _InkBlockTools on _CreativeEditorScreenState {
  List<JournalMap> get _visibleInk =>
      _orderedInk(_doc.pages[_pageIndex], hideTape: _seeTape);

  void _selectStrokes(List<JournalMap> strokes, Iterable<JournalMap> hit) {
    _refreshTools(() {
      _selected = _typing = null;
      _inkBlock.select(_doc.pages[_pageIndex]['id'] as String, strokes, hit);
    });
  }

  void _moveBlock(Offset delta) {
    if (delta == Offset.zero || _inkBlock.ids.isEmpty) return;
    _editPage((page) {
      for (final s in _objects(page, 'strokes')) {
        if (!_inkBlock.ids.contains(s['id'])) continue;
        final shift = _inkShift(s) + delta;
        s['inkX'] = shift.dx;
        s['inkY'] = shift.dy;
      }
    });
    _inkBlock.bounds = _inkBlock.bounds?.shift(delta);
  }

  void _layerInk(bool front) {
    if (_inkBlock.ids.isEmpty) return;
    _editPage((page) {
      final strokes = _objects(page, 'strokes');
      var limit = 0;
      for (final s in strokes) {
        if (_inkBlock.ids.contains(s['id'])) continue;
        final z = _inkLevel(s);
        limit = front ? math.max(limit, z) : math.min(limit, z);
      }
      final selected = _orderedInk(page)
          .where((s) => _inkBlock.ids.contains(s['id'])).toList();
      // Preserve the existing order within the block without creating
      // one new layer per sample or stroke.
      final levels = selected.map(_inkLevel).toSet().toList();
      final first = front ? limit + 1 : limit - levels.length;
      final target = {for (final (i, z) in levels.indexed) z: first + i};
      for (final s in selected) {
        s['inkZ'] = target[_inkLevel(s)]!;
      }
    });
  }

  void _groupInk(bool ungroup) {
    final group = journalId();
    _editPage((page) {
      for (final s in _objects(page, 'strokes')) {
        if (!_inkBlock.ids.contains(s['id'])) continue;
        if (ungroup) {
          s.remove('inkGroup');
        } else {
          s['inkGroup'] = group;
        }
      }
    });
  }

  List<Widget> _inkActions() {
    final strokes = _visibleInk;
    final selected = strokes.where((s) => _inkBlock.ids.contains(s['id'])).toList();
    final grouped = selected.isNotEmpty && selected.first['inkGroup'] != null &&
        selected.every((s) => s['inkGroup'] == selected.first['inkGroup']);
    return [
      _tool('Front', Icons.flip_to_front, () => _layerInk(true)),
      _tool('Back', Icons.flip_to_back, () => _layerInk(false)),
      if (grouped || selected.length > 1)
        _tool(grouped ? 'Ungroup' : 'Group',
            grouped ? Icons.link_off : Icons.link, () => _groupInk(grouped)),
      _tool('Select all', Icons.select_all, () => _selectStrokes(strokes, strokes)),
      _tool('Draw', Icons.draw_outlined, () => _switchTool('Draw')),
    ];
  }

  // A tap on an existing line finishes Draw without recording a dot or
  // creating an undo step. Crossing the same line while drawing stays Draw.
  bool _pickDrawnLine() {
    if (_ruler || (!_nibs.contains(_pen) && _pen != 'Highlighter')) return false;
    final at = _liveInk.points.first;
    final unit = 1.0 / math.max(.01, _pageScale);
    if (_liveInk.points.any((p) => (p - at).distance > 3 * unit)) return false;
    final strokes = _visibleInk;
    final hit = _strokeAt(strokes.reversed, at, 5 * unit);
    if (hit == null) return false;
    _switchTool('Object');
    _selectStrokes(strokes, [hit]);
    return true;
  }

  void _startBox(Offset at) {
    if (_pinching) return;
    _refreshTools(() {
      _selected = null;
      _inkBlock.clear();
      _inkBlock.page = _doc.pages[_pageIndex]['id'] as String;
      _inkBlock.start = at;
      _inkBlock.marquee = true;
      _inkBlock.update(Offset.zero);
    });
  }

  void _finishBox(Offset at) {
    if (!_inkBlock.marquee || _pinching ||
        _inkBlock.page != _doc.pages[_pageIndex]['id']) {
      return;
    }
    final box = Rect.fromPoints(_inkBlock.start, at).inflate(1 / _pageScale);
    final strokes = _visibleInk;
    _selectStrokes(strokes, strokes.where((s) => _crossesInk(s, box)));
  }

  Widget _inkTouches(JournalMap page, Offset origin, List<JournalMap> strokes,
      int split, {required bool behind}) {
    final unit = 1.0 / math.max(.01, _pageScale);
    final block = _inkBlock;
    final topFirst = behind
        ? strokes.reversed.skip(strokes.length - split)
        : strokes.reversed.take(strokes.length - split);
    JournalMap? hit(Offset at) => _strokeAt(topFirst, at, 7 * unit);
    bool inside(Offset at) => !behind &&
        (block.bounds?.inflate(6 * unit).contains(at) ?? false);
    bool valid() => !_pinching && _mode == 'Object' && _typing == null &&
        _doc.pages[_pageIndex]['id'] == page['id'];
    void pick(Offset at, {bool add = false}) {
      if (!valid()) return;
      final item = hit(at);
      if (item == null) {
        if (!add && inside(at)) _refreshTools(block.clear);
        return;
      }
      if (block.ids.contains(item['id'])) return;
      _selectStrokes(strokes, [
        if (add) ...strokes.where((s) => block.ids.contains(s['id'])),
        item,
      ]);
    }

    final canMove = !behind && block.ids.isNotEmpty;
    void begin(Offset at) {
      if (!valid() || !inside(at) || block.page != page['id']) return;
      block.start = at;
      block.moving = true;
      block.update(Offset.zero);
    }

    void move(Offset at) {
      final bounds = block.bounds;
      if (!valid() || !block.moving || bounds == null) return;
      var delta = at - block.start;
      if (!_infinite) {
        final size = _sizeOf(page);
        delta = Offset(
          delta.dx.clamp(math.min(0.0, -bounds.left), math.max(0.0, size.width - bounds.right)),
          delta.dy.clamp(math.min(0.0, -bounds.top), math.max(0.0, size.height - bounds.bottom)),
        );
      }
      block.update(delta);
    }

    void finish() {
      if (valid() && block.moving && block.page == page['id']) {
        _moveBlock(block.delta);
      }
      block.cancel();
    }

    return GestureDetector(
      key: ValueKey(behind ? 'ink-behind' : 'ink-front'),
      behavior: HitTestBehavior.deferToChild,
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onTapUp: (d) => pick(d.localPosition - origin),
      onLongPressStart: (d) {
        final at = d.localPosition - origin;
        final item = hit(at);
        if (canMove && inside(at) &&
            (item == null || block.ids.contains(item['id']))) {
          begin(at);
        } else {
          pick(at, add: true);
        }
      },
      onLongPressMoveUpdate: (d) => move(d.localPosition - origin),
      onLongPressEnd: (_) => finish(),
      onPanStart: !canMove ? null : (d) => begin(d.localPosition - origin),
      onPanUpdate: !canMove ? null : (d) => move(d.localPosition - origin),
      onPanCancel: !canMove ? null : block.cancel,
      onPanEnd: !canMove ? null : (_) => finish(),
      child: CustomPaint(
        painter: _InkTarget((p) => inside(p - origin) || hit(p - origin) != null),
      ),
    );
  }
}
