part of 'creative_editor.dart';

IconData _toolIcon(String name) => switch (name) {
  'Fountain Pen' => Icons.draw_outlined,
  'Ball Pen' => Icons.edit_rounded,
  'Brush Pen' => Icons.brush_outlined,
  'Pencil' => Icons.create_outlined,
  'Marker' => Icons.border_color_outlined,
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
    } else if (name == 'Marker' || name == 'Highlighter') {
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

Widget _slider(
  String label,
  double value,
  ValueChanged<double> change, {
  double min = 0,
  double max = 1,
  String? suffix,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Padding(
      padding: const EdgeInsets.fromLTRB(5, 10, 5, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: hdsInk,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Text(
            suffix ?? '${(value * 100).round()}%',
            style: const TextStyle(
              color: homeHighlight,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
    Slider(
      key: ValueKey('adjust-$label'),
      value: value.clamp(min, max),
      min: min,
      max: max,
      activeColor: homeHighlight,
      inactiveColor: const Color(0xff6e6d72),
      onChanged: change,
    ),
  ],
);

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
      _drawInk(
        c,
        [Offset(w * .5 - 32, h * .5 - 32), Offset(w * .5 + 32, h * .5 + 32)],
        [],
        style,
      );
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
                          tooltip: _mode == 'Draw'
                              ? '$name settings'
                              : 'Active tool · $name',
                          style: IconButton.styleFrom(
                            backgroundColor: homeHighlight,
                            minimumSize: const Size.square(46),
                          ),
                          onPressed: _mode == 'Draw' ? _openNib : _toggleCanvas,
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
    int ink = initial;
    String tab = 'Presets';
    var hsv = HSVColor.fromColor(Color(ink));
    final result = await _studioSheet<int>(
      _toolContext,
      (context) => StatefulBuilder(
        builder: (c, refresh) {
          void edit(HSVColor h) => refresh(() {
            hsv = h;
            ink = h.toColor().toARGB32();
          });
          return _ToolSheet(title, [
            Row(
              children: [
                for (final option in ['Presets', 'Custom', 'History'])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: _choice(
                        option,
                        tab == option,
                        () => refresh(() => tab = option),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (tab == 'Custom') ...[
              Container(
                height: 44,
                decoration: BoxDecoration(
                  color: Color(ink),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: hdsMuted),
                ),
                alignment: Alignment.center,
                child: Text(
                  '#${ink.toRadixString(16).substring(2).toUpperCase()}',
                  style: TextStyle(
                    color: Color(ink).computeLuminance() > .18
                        ? Colors.black
                        : Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _slider(
                'Hue',
                hsv.hue,
                (v) => edit(hsv.withHue(v)),
                max: 360,
                suffix: '${hsv.hue.round()}°',
              ),
              _slider(
                'Saturation',
                hsv.saturation,
                (v) => edit(hsv.withSaturation(v)),
              ),
              _slider('Brightness', hsv.value, (v) => edit(hsv.withValue(v))),
              FilledButton(
                onPressed: () => Navigator.pop(c, ink),
                style: FilledButton.styleFrom(
                  backgroundColor: homeHighlight,
                  foregroundColor: homeBackground,
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('Apply color'),
              ),
            ] else if (tab == 'History' && _recentInks.isEmpty)
              const Padding(
                padding: EdgeInsets.all(18),
                child: Text(
                  'Colors you use here will appear in History.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: hdsInk),
                ),
              )
            else
              Wrap(
                alignment: WrapAlignment.center,
                runSpacing: 6,
                spacing: 4,
                children: [
                  for (final value
                      in tab == 'History' ? _recentInks : _inkPalette)
                    IconButton(
                      tooltip: 'Ink #${value.toRadixString(16).substring(2)}',
                      onPressed: () => Navigator.pop(c, value),
                      padding: const EdgeInsets.all(5),
                      icon: _swatch(value, size: 37, selected: ink == value),
                    ),
                ],
              ),
            if (clear)
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: homeHighlight,
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: () => Navigator.pop(c, 0),
                icon: const Icon(Icons.format_color_reset),
                label: const Text('Clear highlight'),
              ),
          ]);
        },
      ),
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
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final v in [
                    'Rectangle',
                    'Circle',
                    'Triangle',
                    'Star',
                    'Arrow',
                    'Line',
                  ])
                    _choice(
                      v,
                      b.shape == v,
                      () => edit(() => b.shape = v),
                      width: 87,
                      icon: SizedBox(
                        width: 30,
                        height: 30,
                        child: CustomPaint(
                          painter: _ShapePainter(
                            v,
                            b.shape == v ? homeBackground : hdsInk,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (b.shape != 'Line')
                toggle('Fill shape', b.filled, (v) => edit(() => b.filled = v)),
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
            if (name == 'Eraser')
              const Text(
                'Swipe across ink, stamps or tape to erase whole strokes.',
                style: TextStyle(color: hdsInk),
              ),
            if (name != 'Eraser')
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                title: const Text('Color', style: TextStyle(color: hdsInk)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _swatch(b.ink),
                    const Icon(Icons.chevron_right, color: hdsInk),
                  ],
                ),
                onTap: () async {
                  final next = await _studioInkColor('$name color', b.ink);
                  if (next != null) edit(() => b.ink = next);
                },
              ),
            _slider(
              name == 'Stamps' ? 'Size' : 'Thickness',
              b.width,
              (v) => edit(() => b.width = v),
              min: name == 'Stamps' ? 8 : .5,
              max: b.maxWidth,
              suffix: b.width.toStringAsFixed(1),
            ),
            if (b.variable) ...[
              _slider(
                'Tip sharpness',
                b.sharpness,
                (v) => edit(() => b.sharpness = v),
              ),
              _slider(
                'Pressure sensitivity',
                b.sensitivity,
                (v) => edit(() => b.sensitivity = v),
              ),
              if (name == 'Fountain Pen')
                _slider(
                  'Tip flatness',
                  b.flatness,
                  (v) => edit(() => b.flatness = v),
                  suffix: b.flatness < .02 ? 'Round' : null,
                ),
            ],
            if (name == 'Stamps')
              _slider(
                'Spacing',
                b.spacing,
                (v) => edit(() => b.spacing = v),
                min: .65,
                max: 4,
                suffix: '${b.spacing.toStringAsFixed(1)}×',
              ),
            if (name == 'Highlighter') ...[
              _slider(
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
            _slider(
              'Thickness',
              b.width,
              change,
              min: b.name == 'Stamps' ? 8 : .5,
              max: b.maxWidth,
              suffix: b.width.toStringAsFixed(1),
            ),
          ]);
        },
      ),
    );
  }

  Widget _drawingBar() {
    final b = _nib;
    final current = Color(b.ink);
    final family = _nibs.contains(_pen);
    return Material(
      key: const ValueKey('journal-toolbar'),
      color: homeGlass,
      child: LayoutBuilder(
        builder: (c, box) {
          final roomy = box.maxWidth >= 540;
          final available = box.maxWidth;
          final choices = [
            if (!family) _lastNib,
            if (_pen != 'Highlighter') 'Highlighter',
            if (_pen != 'Stamps') 'Stamps',
            if (_pen != 'Tape') 'Tape',
            if (_pen != 'Eraser') 'Eraser',
            if (_pen != 'Shapes') 'Shapes',
            for (final name in _nibs)
              if (_pen != name && (family || _lastNib != name)) name,
          ];
          return SizedBox(
            height: 56,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (available >= 350)
                  IconButton(
                    tooltip: 'Object',
                    icon: const Icon(Icons.highlight_alt, color: hdsInk),
                    onPressed: () => _switchTool('Object'),
                  ),
                if (roomy)
                  IconButton(
                    tooltip: 'Type',
                    icon: const Icon(Icons.text_fields, color: hdsInk),
                    onPressed: () => _switchTool('Type'),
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
                                _nibIcon(_pen, current, active: true, size: 29),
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
                if (available >= 460)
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
                const SizedBox(
                  height: 26,
                  child: VerticalDivider(color: hdsLine, width: 8),
                ),
                Flexible(
                  child: _StudioStrip(
                    key: ValueKey('nibs-$_pen'),
                    cellWidth: 48,
                    controls: [
                      for (final name in choices)
                        IconButton(
                          tooltip: name,
                          icon: _nibIcon(name, Color(_nibFor(name).ink)),
                          onPressed: () => _switchTool(name),
                        ),
                      if (!roomy)
                        IconButton(
                          tooltip: 'Type',
                          icon: const Icon(Icons.text_fields, color: hdsInk),
                          onPressed: () => _switchTool('Type'),
                        ),
                      if (available < 350)
                        IconButton(
                          tooltip: 'Object',
                          icon: const Icon(Icons.highlight_alt, color: hdsInk),
                          onPressed: () => _switchTool('Object'),
                        ),
                      IconButton(
                        tooltip: 'Zoom / Pan',
                        icon: const Icon(
                          Icons.pan_tool_outlined,
                          color: hdsInk,
                        ),
                        onPressed: () => _switchTool('Pan'),
                      ),
                      if (available >= 680 && _pen != 'Eraser')
                        for (final value in _inkPalette.take(6))
                          IconButton(
                            tooltip:
                                'Ink #${value.toRadixString(16).substring(2)}',
                            icon: _swatch(
                              value,
                              size: 22,
                              selected: b.ink == value,
                            ),
                            onPressed: () => _refreshTools(() => b.ink = value),
                          ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Tools',
                  onPressed: _moreTools,
                  icon: Icon(
                    _ruler
                        ? Icons.straighten
                        : Icons.expand_circle_down_outlined,
                    color: _ruler ? homeHighlight : hdsInk,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
