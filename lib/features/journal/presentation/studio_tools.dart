part of 'creative_editor.dart';

IconData _toolIcon(String name) => switch (name) {
  'Fountain Pen' => Icons.draw_outlined,
  'Ball Pen' => Icons.edit_rounded,
  'Brush Pen' => Icons.brush_outlined,
  'Pencil' => Icons.create_outlined,
  'Marker' => Icons.edit_rounded,
  'Handwriting' => Icons.gesture,
  'Highlighter' => Icons.drive_file_rename_outline_rounded,
  'Stamps' => Icons.auto_awesome_rounded,
  'Tape' => Icons.confirmation_number_outlined,
  'Eraser' => Icons.auto_fix_normal,
  'Laser Pointer' => Icons.gesture,
  'Shapes' => Icons.category_outlined,
  'Type' => Icons.text_fields,
  'Pan' => Icons.pan_tool_outlined,
  _ => Icons.highlight_alt,
};

// Distinct nib silhouettes at toolbar and picker scale. The pen's stripe and
// tip sample the chosen ink, while the outline follows the button contrast.
class _NibArt extends CustomPainter {
  const _NibArt(this.name, this.ink, this.line);
  final String name;
  final Color ink, line;
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 32, size.height / 32);
    c.translate(16, 16);
    c.rotate(.68);
    final edge = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final color = Paint()..color = ink;
    if (name == 'Eraser') {
      final outline = RRect.fromRectAndRadius(
        const Rect.fromLTWH(-7, -13, 14, 26),
        const Radius.circular(3),
      );
      c.save();
      c.clipRRect(outline);
      c.drawRect(
        const Rect.fromLTWH(-7, -13, 14, 15),
        Paint()..color = const Color(0xffffa1ae),
      );
      c.restore();
      c.drawRRect(outline, edge);
      c.drawLine(const Offset(-7, 2), const Offset(7, 2), edge);
      return;
    }
    if (name == 'Tape') {
      c.rotate(-.18);
      final roll = Path()..moveTo(-6, -11);
      for (int i = 0; i < 3; i++) {
        roll.lineTo(-4 + i * 4, -13);
        roll.lineTo(-2 + i * 4, -11);
      }
      roll.lineTo(6, 11);
      for (int i = 0; i < 3; i++) {
        roll.lineTo(4 - i * 4, 13);
        roll.lineTo(2 - i * 4, 11);
      }
      roll.close();
      c.drawPath(roll, color);
      c.drawPath(roll, edge);
      for (final y in [-6.0, 0.0, 6.0]) {
        _stamp(
          c,
          _stampPath('Star'),
          Offset(0, y),
          5,
          ink.computeLuminance() > .38 ? homeBackground : Colors.white,
        );
      }
      return;
    }
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(-5, -13, 10, name == 'Fountain Pen' ? 10 : 14),
      const Radius.circular(2),
    );
    c.drawRRect(body, edge);
    c.drawRect(const Rect.fromLTWH(-4, -10, 8, 3.5), color);
    final tip = Path();
    if (name == 'Fountain Pen') {
      tip.moveTo(-4, -3);
      tip.lineTo(-7, 4);
      tip.lineTo(0, 14);
      tip.lineTo(7, 4);
      tip.lineTo(4, -3);
      c.drawLine(const Offset(0, 4), const Offset(0, 13), edge);
      c.drawCircle(const Offset(0, 3), 1.45, edge);
    } else if (name == 'Brush Pen') {
      tip.moveTo(-4, 1);
      tip.cubicTo(-7, 7, -1, 10, -4, 14);
      tip.cubicTo(4, 12, 7, 6, 4, 1);
      c.drawPath(tip, color);
    } else if (name == 'Marker') {
      c.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(-3, 3, 3, 14),
          const Radius.circular(3),
        ),
        color,
      );
      tip
        ..moveTo(-5, 1)
        ..lineTo(-3, 7)
        ..lineTo(3, 7)
        ..lineTo(5, 1);
      c.drawLine(const Offset(-5, -4), const Offset(5, -4), edge);
    } else if (name == 'Highlighter') {
      tip.moveTo(-4, 1);
      tip.lineTo(-6, 5);
      tip.lineTo(-6, 8);
      tip.lineTo(6, 8);
      tip.lineTo(6, 5);
      tip.lineTo(4, 1);
      final nib = Path()
        ..moveTo(-4, 8)
        ..lineTo(-4, 14)
        ..lineTo(4, 11)
        ..lineTo(4, 8)
        ..close();
      c.drawPath(nib, color);
      c.drawPath(nib, edge);
    } else {
      tip.moveTo(-5, 0);
      tip.lineTo(-1, 10);
      tip.lineTo(0, 13);
      tip.lineTo(1, 10);
      tip.lineTo(5, 0);
      if (name == 'Ball Pen') {
        c.drawLine(const Offset(7, -12), const Offset(7, -5), edge);
        c.drawCircle(const Offset(0, 13), 1.1, color);
      } else {
        c.drawLine(const Offset(0, -5), const Offset(0, 1), edge);
      }
    }
    c.drawPath(tip, edge);
  }

  @override
  bool shouldRepaint(_NibArt old) =>
      old.name != name || old.ink != ink || old.line != line;
}

Widget _nibIcon(
  String name,
  Color ink, {
  bool active = false,
  double size = 27,
}) {
  final fg = active ? homeBackground : hdsInk;
  if (_nibs.contains(name) ||
      name == 'Tape' ||
      name == 'Eraser' ||
      name == 'Highlighter') {
    return CustomPaint(
      size: Size.square(size),
      painter: _NibArt(name, ink, fg),
    );
  }
  return Icon(_toolIcon(name), size: size * .88, color: fg);
}

Widget _swatch(int color, {bool selected = false, double size = 28}) =>
    Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Color(color),
        border: Border.all(
          color: selected ? homeHighlight : const Color(0xff98989d),
          width: selected ? 2 : 1,
        ),
      ),
      child: selected
          ? Icon(
              Icons.check_rounded,
              color: Color(color).computeLuminance() > .18
                  ? Colors.black
                  : Colors.white,
              size: size * .62,
            )
          : null,
    );

const _inkPalette = [
  0xff20212a,
  0xfff8f8fb,
  0xff23637a,
  0xff3869dd,
  0xff7650da,
  0xffac3783,
  0xffec585f,
  0xffff9436,
  0xffffe12c,
  0xff57d880,
  0xff22cfd0,
  0xff9bbcff,
  0xffffb1c9,
  0xfffdc89e,
  0xffffec95,
  0xffa4e6bd,
  0xffb5deff,
  0xffd3b6ff,
];

class _ToolSheet extends StatelessWidget {
  const _ToolSheet(this.title, this.children);
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Theme(
    data: hdsDarkTheme(context),
    child: Material(
      color: homeGlass,
      child: SafeArea(
        top: false,
        child: DefaultTextStyle(
          style: const TextStyle(
            color: hdsInk,
            fontSize: 15,
            fontFamily: 'HdsSans',
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                decoration: BoxDecoration(
                  color: const Color(0xff959599),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 6),
                child: Row(
                  children: [
                    const SizedBox(width: 40),
                    Expanded(
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: hdsInk,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close settings',
                      icon: const Icon(Icons.close_rounded, color: hdsInk),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    2,
                    16,
                    18 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: children,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<T?> _studioSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      backgroundColor: homeGlass,
      useSafeArea: true,
      isScrollControlled: true,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      constraints: BoxConstraints(
        maxWidth: 580,
        maxHeight: MediaQuery.sizeOf(context).height * .90,
      ),
      builder: builder,
    );

Widget _choice(
  String label,
  bool selected,
  VoidCallback tap, {
  Widget? icon,
  double? width,
}) => Semantics(
  button: true,
  selected: selected,
  child: Material(
    color: selected ? homeHighlight : hdsField,
    borderRadius: BorderRadius.circular(15),
    child: InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: tap,
      child: Container(
        width: width,
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
        alignment: width == null ? null : Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[icon, const SizedBox(height: 4)],
            Text(
              label,
              style: TextStyle(
                color: selected ? homeBackground : hdsInk,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  ),
);

// All numeric tool values use the same compact typed/preset control.
Widget _numericSetting(
  String label, double value, ValueChanged<double> change, {
  double min = 0, double max = 1, bool percentage = true,
  String? unit, List<double>? presets,
}) {
  final scale = percentage ? 100.0 : 1.0;
  final options = <double>{min, max,
    ...(presets ?? [
      for (var i = 1; i < 4; i++) min + (max - min) * i / 4,
    ]),
  }.where((n) => n >= min && n <= max).map((n) => n * scale).toList()..sort();
  return _DecimalOption(label, value * scale, options, (n) => change(n / scale),
    unit: percentage ? '%' : unit);
}

List<Widget> _shapeControls(
  BuildContext context,
  JournalMap style,
  ValueChanged<JournalMap> change, {
  bool line = false,
  double maxWidth = 24,
}) {
  final fill = style['solid'] == true;
  final outline = line || style['shapeOutline'] != false;
  final opacity = _number(style, 'shapeFillOpacity', 1).clamp(0.0, 1.0).toDouble();
  // Never allow both layers to become invisible.
  void update(JournalMap patch) {
    final next = {...style, ...patch};
    if (line) {
      next['shapeOutline'] = true;
    } else if (next['shapeOutline'] == false &&
        (next['solid'] != true || _number(next, 'shapeFillOpacity', 1) <= 0)) {
      if (patch['shapeOutline'] == false) {
        next['solid'] = true;
        next['shapeFillOpacity'] = 1.0;
      } else {
        next['shapeOutline'] = true;
      }
    }
    change(next);
  }

  Widget color(String title, String field, int initial) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
    title: Text(title),
    trailing: Container(
      width: 29, height: 29,
      decoration: BoxDecoration(
        shape: BoxShape.circle, color: Color(initial),
        border: Border.all(color: hdsMuted),
      ),
    ),
    onTap: () async {
      final next = await quickJournalColor(context, initial, title: title);
      if (context.mounted && next != null) update({field: next});
    },
  );

  return [
    if (!line) ...[
      SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 6),
        title: const Text('Full Fill'),
        value: fill,
        onChanged: (v) => update({'solid': v}),
      ),
      if (fill) ...[
        color('Fill color', 'fill', _color(style, 'fill', 0xffe98c30).toARGB32()),
        _numericSetting('Fill opacity', opacity,
          (v) => update({'shapeFillOpacity': v}),
          presets: const [0, .10, .25, .50, .75, 1]),
      ],
    ],
    SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      title: const Text('Outline'),
      value: outline,
      onChanged: line ? null : (v) => update({'shapeOutline': v}),
    ),
    if (outline) ...[
      color('Outline color', 'shapeOutlineColor',
        _color(style, 'shapeOutlineColor', 0xffe98c30).toARGB32()),
      _numericSetting('Outline thickness', _number(style, 'strokeWidth', 5),
        (v) => update({'strokeWidth': v}),
        min: .25, max: maxWidth, percentage: false,
        presets: const [.5, 1, 1.5, 2, 3, 5, 8, 12, 24]),
    ],
  ];
}

class _InkExample extends CustomPainter {
  _InkExample(this.style);
  final JournalMap style;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final guide = Paint()..color = const Color(0x356c778a);
    for (double y = h / 2 + 12; y < h; y += 22) {
      c.drawLine(Offset(0, y), Offset(w, y), guide);
    }
    if (style['tool'] == 'Shapes') {
      final width = math.min(w * .54, 100.0);
      final height = math.min(h * .60, 64.0);
      c.save();
      c.translate((w - width) / 2, (h - height) / 2);
      _ShapePainter(
        'Custom', _color(style, 'shapeFillColor', 0xffe98c30),
        solid: style['solid'] == true,
        outline: style['shapeOutline'] != false,
        outlineColor: _color(style, 'ink', 0xffe98c30),
        fillOpacity: _number(style, 'shapeFillOpacity', 1),
        thickness: _number(style, 'width', 5),
        points: const [
          Offset(.05, .12), Offset(.55, 0), Offset(1, .32),
          Offset(.72, .55), Offset(.92, .98), Offset(.12, .90),
          Offset(.28, .50), Offset(0, .37),
        ],
      ).paint(c, Size(width, height));
      c.restore();
      return;
    }
    if (style['tool'] == 'Highlighter') {
      final painter = TextPainter(
        text: TextSpan(
          text: 'Daily Journal',
          style: TextStyle(
            fontFamily: 'HdsSans',
            color: style['lighten'] == true
                ? Colors.white
                : const Color(0xff21212a),
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w);
      painter.paint(
        c,
        Offset((w - painter.width) / 2, (h - painter.height) / 2),
      );
      painter.dispose();
    }
    final width = math.min(_number(style, 'width', 4), h * .68);
    final inset = math.min(w * .25, math.max(20.0, width * .55));
    final straight =
        style['tool'] == 'Highlighter' ||
        style['tool'] == 'Tape' ||
        style['tool'] == 'Stamps';
    _drawInk(
      c,
      [
        for (int i = 0; i <= 90; i++)
          Offset(
            inset + (w - 2 * inset) * i / 90,
            h * .5 +
                (straight
                    ? 0
                    : math.sin(i / 90 * math.pi * 3.6 + .7) * h * .265),
          ),
      ],
      [
        for (int i = 0; i <= 90; i++)
          (.54 + .4 * math.sin(i / 90 * math.pi * 3.6)),
      ],
      {...style, 'width': width},
    );
  }

  @override
  bool shouldRepaint(_InkExample old) => true;
}

extension _JournalTools on _CreativeEditorScreenState {
  void _toggleCanvas() {
    _refreshTools(() {
      _liveInk.clear();
      _fullCanvas = !_fullCanvas;
    });
  }

  Widget _compactTools() {
    final name = _typing != null
        ? 'Type'
        : _mode == 'Draw'
        ? _pen
        : _mode;
    return LayoutBuilder(
      builder: (c, box) {
        return Align(
          alignment: _compactAnchor,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: TextFieldTapRegion(
              child: GestureDetector(
                onPanUpdate: (d) {
                  final dx = d.delta.dx * 2 / math.max(1.0, box.maxWidth - 116);
                  final dy = d.delta.dy * 2 / math.max(1.0, box.maxHeight - 68);
                  _refreshTools(
                    () => _compactAnchor = Alignment(
                      (_compactAnchor.x + dx).clamp(-1.0, 1.0),
                      (_compactAnchor.y + dy).clamp(-1.0, 1.0),
                    ),
                  );
                },
                child: Material(
                  key: const ValueKey('compact-tools'),
                  color: homeGlass,
                  elevation: 5,
                  borderRadius: BorderRadius.circular(25),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        selected: true,
                        button: true,
                        child: IconButton(
                          tooltip: _mode == 'Draw' && _pen != 'Handwriting'
                              ? '$name settings'
                              : 'Active tool · $name',
                          style: IconButton.styleFrom(
                            backgroundColor: homeHighlight,
                            minimumSize: const Size.square(46),
                          ),
                          onPressed: _mode == 'Draw' && _pen != 'Handwriting'
                              ? _openNib
                              : _toggleCanvas,
                          icon: _nibIcon(name, Color(_nib.ink), active: true),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Show toolbar',
                        onPressed: _toggleCanvas,
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 28,
                          color: hdsInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<int?> _studioInkColor(
    String title,
    int initial, {
    bool clear = false,
  }) async {
    final result = await quickJournalColor(
      _toolContext, initial, title: title, history: _recentInks, clear: clear,
    );
    if (result != null && result != 0) {
      _recentInks.remove(result);
      _recentInks.insert(0, result);
      if (_recentInks.length > 18) _recentInks.removeLast();
    }
    return result;
  }

  Future<void> _inkPicker() async {
    final nib = _nib;
    final color = await _studioInkColor('${nib.name} color', nib.ink);
    if (mounted && color != null) _refreshTools(() => nib.ink = color);
  }

  Future<void> _editShapeStyle(String id, JournalMap element) async {
    var draft = copyJournalMap(element);
    final line = draft['text'] == 'Line';
    draft['solid'] = draft['solid'] != false;
    draft['shapeOutline'] = line || (draft['shapeOutline'] as bool? ?? (draft['solid'] != true || draft['border'] == true));
    draft['shapeOutlineColor'] ??= draft['border'] == true
        ? (draft['ink'] ?? 0xff252525) : (draft['fill'] ?? 0xffe98c30);
    draft['shapeFillOpacity'] ??= 1.0;
    final form = GlobalKey<FormState>();
    final result = await _studioSheet<JournalMap>(
      context,
      (_) => StatefulBuilder(builder: (c, refresh) => _ToolSheet('Shape style', [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(
            color: const Color(0xfffffbf2),
            child: SizedBox(
              height: 116,
              child: Center(
                child: SizedBox(
                  width: 100, height: 70,
                  child: elementFace(_doc.id, draft),
                ),
              ),
            ),
          ),
        ),
        Form(key: form, child: Column(children: [
          ..._shapeControls(c, draft, (v) => refresh(() => draft = v),
            line: line, maxWidth: 256),
          if (!line)
            ExpansionTile(
              title: const Text('Corners'),
              children: [
                for (final k in ['radius', 'tl', 'tr', 'bl', 'br'])
                  _numericSetting({
                    'radius': 'All', 'tl': 'Top left', 'tr': 'Top right',
                    'bl': 'Bottom left', 'br': 'Bottom right',
                  }[k]!, _number(draft, k, _number(draft, 'radius', 0)),
                    (v) => refresh(() {
                      draft[k] = v;
                      if (k == 'radius') {
                        for (final key in ['tl', 'tr', 'bl', 'br']) {
                          draft.remove(key);
                        }
                      }
                    }), min: 0, max: 180, percentage: false,
                    presets: const [0, 4, 8, 12, 20, 32, 60, 120, 180]),
              ],
            ),
        ])),
        const SizedBox(height: 12),
        FilledButton(onPressed: () {
          if (form.currentState?.validate() ?? false) Navigator.pop(c, draft);
        }, child: const Text('Apply')),
      ])),
    );
    if (mounted && result != null && _selected == id && _element(id) != null) {
      _editElement(id, (e) {
        for (final key in ['tl', 'tr', 'bl', 'br']) {
          if (!result.containsKey(key)) e.remove(key);
        }
        e.addAll(result);
      });
    }
  }

  Future<void> _openNib() async {
    await _studioSheet<void>(
      _toolContext,
      (context) => StatefulBuilder(
        builder: (c, refresh) {
          final b = _nib;
          final name = b.name;
          final ink = Color(b.ink);
          void edit(VoidCallback f) {
            if (!mounted || !c.mounted) return;
            _refreshTools(f);
            refresh(() {});
          }

          Widget toggle(
            String title,
            bool value,
            ValueChanged<bool> onChange,
          ) => SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            title: Text(title, style: const TextStyle(color: hdsInk)),
            value: value,
            activeThumbColor: homeHighlight,
            activeTrackColor: const Color(0xff80501c),
            onChanged: onChange,
          );
          Widget grid(
            List<String> names,
            String selected,
            ValueChanged<String> select, {
            bool pens = false,
          }) => LayoutBuilder(
            builder: (c, box) {
              final count = math.max(
                1,
                math.min(3, (box.maxWidth / 88).floor()),
              );
              return Wrap(
                runSpacing: 8,
                spacing: 8,
                children: [
                  for (final v in names)
                    _choice(
                      v,
                      selected == v,
                      () => select(v),
                      width: (box.maxWidth - 8 * (count - 1)) / count - .01,
                      icon: pens
                          ? _nibIcon(
                              v,
                              Color(_nibFor(v).ink),
                              active: selected == v,
                              size: 34,
                            )
                          : SizedBox(
                              height: 32,
                              width: 68,
                              child: CustomPaint(
                                painter: _InkExample({
                                  ...b.style(),
                                  'width': 17.0,
                                  if (name == 'Stamps')
                                    'stamp': v
                                  else
                                    'pattern': v,
                                }),
                              ),
                            ),
                    ),
                ],
              );
            },
          );
          final dark = name == 'Highlighter'
              ? b.darkPaper
              : ink.computeLuminance() > .70;
          return _ToolSheet(name, [
            if (name != 'Eraser') ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: ColoredBox(
                  color: dark ? homeBackground : const Color(0xfffffbf2),
                  child: SizedBox(
                    height: 96,
                    child: CustomPaint(
                      key: const ValueKey('nib-preview'),
                      painter: _InkExample(b.style()),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (name == 'Shapes') ...[
              const Text(
                'Draw a shape in one stroke. HDS tidies the closest outline automatically.',
                style: TextStyle(color: hdsMuted),
              ),
              const SizedBox(height: 8),
              ..._shapeControls(c, {
                'solid': b.filled,
                'shapeOutline': b.shapeOutline,
                'fill': b.shapeFillColor,
                'shapeOutlineColor': b.ink,
                'shapeFillOpacity': b.shapeOpacity,
                'strokeWidth': b.width,
              }, (v) => edit(() {
                b.filled = v['solid'] == true;
                b.shapeOutline = v['shapeOutline'] != false;
                b.shapeFill = v['fill'] as int;
                b.ink = v['shapeOutlineColor'] as int;
                b.shapeOpacity = _number(v, 'shapeFillOpacity', 1);
                b.width = _number(v, 'strokeWidth', 5);
              })),
              toggle(
                'Snap to angles and equal sides',
                b.snap,
                (v) => edit(() => b.snap = v),
              ),
            ],
            if (_nibs.contains(name))
              grid(
                _nibs,
                name,
                (v) => edit(() {
                  _pen = v;
                  _lastNib = v;
                  _liveInk.clear();
                }),
                pens: true,
              ),
            if (name == 'Tape')
              grid(_tapes, b.pattern, (v) => edit(() => b.pattern = v)),
            if (name == 'Stamps')
              grid(_stamps, b.stamp, (v) => edit(() => b.stamp = v)),
            if (name == 'Highlighter')
              Row(
                children: [
                  for (final v in ['Round', 'Chisel'])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _choice(
                          v,
                          b.chisel == (v == 'Chisel'),
                          () => edit(() => b.chisel = v == 'Chisel'),
                          icon: Container(
                            width: 45,
                            height: 14,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                v == 'Chisel' ? 1 : 10,
                              ),
                              color: ink,
                              border: Border.all(color: homeBackground),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            if (name == 'Eraser') ...[
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final mode in ['Partial', 'Stroke', 'Object'])
                    ChoiceChip(
                      label: Text(mode),
                      selected: b.eraseMode == mode,
                      onSelected: (_) => edit(() => b.eraseMode = mode),
                    ),
                ],
              ),
              if (b.eraseMode != 'Object')
                toggle(
                  'Highlighter only',
                  b.onlyHighlight,
                  (v) => edit(() => b.onlyHighlight = v),
                ),
              Center(
                child: Container(
                  height: b.width,
                  width: b.width,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: homeHighlight, width: 2),
                  ),
                ),
              ),
            ],
            if (_fullCanvas && name != 'Shapes')
              Row(children: [
                if (name != 'Eraser')
                  Expanded(child: TextButton.icon(
                    onPressed: () async {
                      final next = await _studioInkColor('$name color', b.ink);
                      if (next != null) edit(() => b.ink = next);
                    },
                    icon: _swatch(b.ink, size: 23),
                    label: const Text('Ink'),
                  )),
                Expanded(child: TextButton.icon(
                  onPressed: () async {
                    await _quickWidths(b);
                    if (c.mounted) refresh(() {});
                  },
                  icon: const Icon(Icons.line_weight),
                  label: const Text('Thickness'),
                )),
              ]),
            if (name == 'Pencil') ...[
              _numericSetting(
                'Lead hardness',
                b.hardness,
                (v) => edit(() => b.hardness = v),
                presets: const [0, .25, .5, .75, 1],
              ),
              _numericSetting(
                'Pencil pressure',
                b.sensitivity,
                (v) => edit(() => b.sensitivity = v),
              ),
            ],
            if (b.variable) ...[
              _numericSetting(
                'Tip sharpness',
                b.sharpness,
                (v) => edit(() => b.sharpness = v),
              ),
              _numericSetting(
                'Pressure sensitivity',
                b.sensitivity,
                (v) => edit(() => b.sensitivity = v),
              ),
              if (name == 'Fountain Pen')
                _numericSetting(
                  'Tip flatness',
                  b.flatness,
                  (v) => edit(() => b.flatness = v),
                  presets: const [0, .25, .5, .75, 1],
                ),
            ],
            if (name == 'Stamps')
              _numericSetting(
                'Spacing',
                b.spacing,
                (v) => edit(() => b.spacing = v),
                min: .65,
                max: 4,
                percentage: false, unit: '×', presets: const [.65, 1, 1.5, 2, 3, 4],
              ),
            if (name == 'Highlighter') ...[
              _numericSetting(
                'Opacity',
                b.opacity,
                (v) => edit(() => b.opacity = v),
                min: .15,
                max: .9,
              ),
              toggle(
                'Straight highlights',
                b.straight,
                (v) => edit(() => b.straight = v),
              ),
            ],
            if (name == 'Tape') ...[
              toggle(
                'Straight Tape',
                b.straight,
                (v) => edit(() => b.straight = v),
              ),
              toggle(
                'Reveal under tape',
                _seeTape,
                (v) => edit(() => _seeTape = v),
              ),
              TextButton.icon(
                onPressed: () async {
                  final remove = await showDialog<bool>(
                    context: c,
                    builder: (dialog) => AlertDialog(
                      backgroundColor: homeGlass,
                      title: const Text(
                        'Remove all tape on this page?',
                        style: TextStyle(color: hdsInk),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: const Text(
                            'Cancel',
                            style: TextStyle(color: hdsInk),
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(dialog, true),
                          child: const Text(
                            'Remove',
                            style: TextStyle(color: Color(0xffff948f)),
                          ),
                        ),
                      ],
                    ),
                  );
                  if (remove == true && mounted && c.mounted) {
                    _editPage(
                      (p) => _objects(
                        p,
                        'strokes',
                      ).removeWhere((v) => v['tool'] == 'Tape'),
                    );
                    Navigator.pop(c);
                  }
                },
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xffff948f),
                ),
                icon: const Icon(Icons.layers_clear_outlined),
                label: const Text('Remove all tape'),
              ),
            ],
          ]);
        },
      ),
    );
  }

  Future<void> _quickWidths(_Nib b) async {
    final sizes = switch (b.name) {
      'Highlighter' || 'Tape' || 'Stamps' || 'Eraser' => [12.0, 24.0, 42.0],
      'Marker' || 'Brush Pen' => [4.0, 10.0, 18.0],
      _ => [1.5, 3.0, 5.0],
    };
    await _studioSheet<void>(
      _toolContext,
      (c) => StatefulBuilder(
        builder: (ctx, refresh) {
          void change(double width) {
            if (!mounted) return;
            _refreshTools(() => b.width = width);
            refresh(() {});
          }

          return _ToolSheet('Thickness', [
            Row(
              children: [
                for (final (i, width) in sizes.indexed)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _choice(
                        width.toStringAsFixed(1),
                        b.width == width,
                        () => change(width),
                        icon: Container(
                          height: 2.0 + 3 * i,
                          width: 40,
                          decoration: BoxDecoration(
                            color: b.width == width ? homeBackground : hdsInk,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            _numericSetting(
              'Thickness',
              b.width,
              change,
              min: b.name == 'Stamps' ? 8 : .5,
              max: b.maxWidth,
              percentage: false, presets: sizes,
            ),
          ]);
        },
      ),
    );
  }

  Widget _drawingBar() {
    final b = _nib;
    final current = Color(b.ink);
    return Material(
      key: const ValueKey('journal-toolbar'),
      color: homeGlass,
      child: Row(
        children: [
          Expanded(
            child: Center(
              child: _StudioStrip(
                controls: [
                  IconButton(
                    tooltip: 'Object',
                    icon: const Icon(Icons.highlight_alt, color: hdsInk),
                    onPressed: () => _switchTool('Object'),
                  ),
                  Semantics(
                    selected: true,
                    button: true,
                    child: Tooltip(
                      message: '$_pen settings',
                      child: Material(
                        color: homeHighlight,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _openNib,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: SizedBox(
                              height: 46,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _nibIcon(
                                    _pen,
                                    current,
                                    active: true,
                                    size: 29,
                                  ),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 18,
                                    color: homeBackground,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_pen != 'Eraser')
                    IconButton(
                      tooltip: 'Ink',
                      onPressed: _inkPicker,
                      icon: _swatch(b.ink),
                    ),

                  IconButton(
                    tooltip: 'Thickness',
                    onPressed: () => _quickWidths(b),
                    icon: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final w in [1.5, 3.5, 5.5])
                          Container(
                            height: w,
                            width: 20,
                            margin: const EdgeInsets.symmetric(vertical: 2),
                            decoration: BoxDecoration(
                              color: hdsInk,
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_ruler)
                    IconButton(
                      tooltip: 'Turn off ruler',
                      onPressed: () => _refreshTools(() => _ruler = false),
                      icon: const Icon(Icons.straighten, color: homeHighlight),
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Tools',
            onPressed: _moreTools,
            icon: const Icon(Icons.expand_circle_down_outlined, color: hdsInk),
          ),
        ],
      ),
    );
  }
}
