import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/creative_repository.dart';
import 'notebook_setup.dart';
import 'journal_media.dart';
import 'note_canvas.dart';
import '../../home/presentation/widgets/hds_dark_theme.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/creative_document.dart';
import 'creative_view_model.dart';

const _purple = Color(0xFF7650DA);
const _ink = Color(0xFF222222);
const _line = Color(0xFFDDDDDD);

double _number(JournalMap map, String key, double fallback) =>
    (map[key] as num?)?.toDouble() ?? fallback;
Color _color(JournalMap map, String key, int fallback) =>
    Color(map[key] as int? ?? fallback);
List<JournalMap> _objects(JournalMap page, String key) =>
    (page[key] as List).cast<JournalMap>();

Future<String?> journalTextDialog(
  BuildContext context,
  String title,
  String value, {
  bool multiline = false,
}) async {
  var draft = value;
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: value,
        onChanged: (text) => draft = text,
        autofocus: true,
        maxLines: multiline ? 6 : 1,
        maxLength: multiline ? 10000 : 100,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, draft),
          child: const Text('Apply'),
        ),
      ],
    ),
  );
}

Future<int?> journalColorDialog(BuildContext context, int initial) async {
  int color = initial;
  return showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setLocal) {
        final rgb = [(color >> 16) & 255, (color >> 8) & 255, color & 255];
        return AlertDialog(
          title: const Text('Color'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 42,
                  width: double.infinity,
                  color: Color(color),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final value in journalColors)
                      InkWell(
                        onTap: () => setLocal(() => color = value),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: Color(value),
                            border: Border.all(color: _ink),
                          ),
                        ),
                      ),
                  ],
                ),
                for (var i = 0; i < 3; i++)
                  Row(
                    children: [
                      Text(['R', 'G', 'B'][i]),
                      Expanded(
                        child: Slider(
                          min: 0,
                          max: 255,
                          divisions: 255,
                          value: rgb[i].toDouble(),
                          onChanged: (v) {
                            final channels = List<int>.of(rgb)..[i] = v.round();
                            setLocal(
                              () => color =
                                  0xFF000000 |
                                  (channels[0] << 16) |
                                  (channels[1] << 8) |
                                  channels[2],
                            );
                          },
                        ),
                      ),
                      Text('${rgb[i]}'),
                    ],
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, color),
              child: const Text('Apply'),
            ),
          ],
        );
      },
    ),
  );
}

class CreativeEditorScreen extends ConsumerStatefulWidget {
  const CreativeEditorScreen({
    super.key,
    required this.document,
    this.initialPage = 0,
  });
  final CreativeDocument document;
  final int initialPage;
  @override
  ConsumerState<CreativeEditorScreen> createState() =>
      _CreativeEditorScreenState();
}

class _CreativeEditorScreenState extends ConsumerState<CreativeEditorScreen>
    with WidgetsBindingObserver {
  final _pageKey = GlobalKey();
  final _viewport = TransformationController();
  late int _page = widget.initialPage;
  String? _selected;
  String _mode = 'Object';
  String _pen = 'Pen';
  int _inkColor = 0xFF222222;
  double _penWidth = 4;
  List<Offset> _pending = [];
  bool _allowPop = false;
  bool _closing = false;
  JournalMap? _start;
  Offset? _focal;
  late final TextEditingController _title;
  late final StyledNoteController _body;

  CreativeEditorViewModel get _vm =>
      ref.read(creativeEditorProvider(widget.document).notifier);
  CreativeDocument get _doc =>
      ref.read(creativeEditorProvider(widget.document)).document;
  int get _pageIndex =>
      _page.clamp(0, math.max(0, _doc.pages.length - 1)).toInt();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _title = TextEditingController(text: widget.document.title);
    _body = StyledNoteController(widget.document.body, widget.document.data);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _title.dispose();
    _body.dispose();
    _reader.dispose();
    _viewport.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_closing) {
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_vm.flush());
    }
  }

  Future<void> _close() async {
    if (_closing) {
      return;
    }
    setState(() => _closing = true);
    final ok = await _vm.flush();
    if (!mounted) {
      return;
    }
    if (!ok) {
      setState(() => _closing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save. Your changes are still open; retry.'),
        ),
      );
      return;
    }
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Navigator.of(context).pop();
      }
    });
  }

  void _syncNoteControllers() {
    _title.text = _doc.title;
    _body.load(_doc.data);
    _body.text = _doc.body;
  }

  void _editPage(void Function(JournalMap) edit, {bool preview = false}) {
    final index = _pageIndex;
    void apply(JournalMap data) {
      final page = (data['pages'] as List).cast<JournalMap>()[index];
      edit(page);
    }

    if (preview) {
      _vm.preview(apply);
    } else {
      _vm.change(apply);
    }
  }

  JournalMap? _element(String? id) {
    if (id == null || _doc.pages.isEmpty) {
      return null;
    }
    for (final e in _objects(_doc.pages[_pageIndex], 'elements')) {
      if (e['id'] == id) {
        return e;
      }
    }
    return null;
  }

  void _editElement(
    String id,
    void Function(JournalMap) edit, {
    bool preview = false,
  }) {
    _editPage((page) {
      for (final element in _objects(page, 'elements')) {
        if (element['id'] == id) {
          edit(element);
          break;
        }
      }
    }, preview: preview);
  }

  void _newElement(
    String type, {
    String content = '',
    Offset? at,
    JournalMap extra = const {},
  }) {
    final id = journalId();
    _editPage(
      (page) => _objects(page, 'elements').add({
        'id': id,
        'type': type,
        'text': content,
        'x': (at ?? _drop).dx,
        'y': (at ?? _drop).dy,
        'w': type == 'sticker' ? 90.0 : 230.0,
        'h': type == 'text'
            ? 100.0
            : type == 'sticky'
            ? 170.0
            : 100.0,
        'rotation': 0.0,
        'fontSize': type == 'sticker' ? 54.0 : 23.0,
        'font': 'Sans',
        'bold': false,
        'italic': false,
        'underline': false,
        'align': 'Left',
        'ink': 0xFF222222,
        'fill': type == 'sticky' ? 0xFFFFE070 : 0xFF8B5CF6,
        'locked': false,
        if (type == 'code') ...{
          'ink': 0xfffafafa,
          'font': 'Mono',
          'fontSize': 16.0,
          'w': 350.0,
          'h': 210.0,
          'radius': 12.0,
          'fill': 0xff20242d,
        },
        if (type == 'text' &&
            _color(
                  _doc.pages[_pageIndex],
                  'tint',
                  _doc.pages[_pageIndex]['cover'] == true
                      ? _doc.color
                      : 0xffffffff,
                ).computeLuminance() <
                .28)
          'ink': 0xffffffff,
        ...extra,
      }),
    );
    setState(() {
      _selected = id;
      _mode = 'Object';
    });
  }

  Future<void> _addText(String type) async {
    final value = await journalTextDialog(
      context,
      type == 'code'
          ? 'Code snippet'
          : type == 'sticky'
          ? 'Sticky note'
          : 'Text box',
      '',
      multiline: true,
    );
    if (mounted && value != null && value.trim().isNotEmpty) {
      _newElement(type, content: value);
    }
  }

  Future<void> _editText(String id) async {
    final element = _element(id);
    if (element == null ||
        element['locked'] == true ||
        !['text', 'sticky', 'widget', 'code'].contains(element['type'])) {
      return;
    }
    final value = await journalTextDialog(
      context,
      'Edit text',
      element['text'] as String? ?? '',
      multiline: true,
    );
    if (mounted && value != null) {
      _editElement(id, (e) => e['text'] = value);
    }
  }

  Future<void> _chooseObject(bool sticker) async {
    final values = sticker
        ? [
            '⭐',
            '💗',
            '🌈',
            '🌻',
            '☀️',
            '🎯',
            '🌱',
            '📚',
            '✨',
            '🎉',
            '🔥',
            '✅',
            '🦋',
            '🍀',
            '🎵',
            '📝',
          ]
        : ['Rectangle', 'Circle', 'Triangle', 'Star', 'Arrow', 'Line'];
    final result = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final value in values)
                OutlinedButton(
                  onPressed: () => Navigator.pop(context, value),
                  child: Text(
                    value,
                    style: TextStyle(fontSize: sticker ? 30 : 16),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && result != null) {
      _newElement(sticker ? 'sticker' : 'shape', content: result);
    }
  }

  Future<void> _style() async {
    final id = _selected;
    final element = _element(id);
    if (id == null || element == null || element['locked'] == true) {
      return;
    }
    final draft = copyJournalMap(element);
    final result = await showModalBottomSheet<JournalMap>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Element style',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                if ([
                  'text',
                  'sticky',
                  'sticker',
                  'widget',
                  'code',
                ].contains(draft['type'])) ...[
                  DropdownButton<String>(
                    isExpanded: true,
                    value: draft['font'] as String? ?? 'Sans',
                    items: bookFonts.keys
                        .map(
                          (name) =>
                              DropdownMenuItem(value: name, child: Text(name)),
                        )
                        .toList(),
                    onChanged: (v) => setLocal(() => draft['font'] = v),
                  ),
                  Text('Font size: ${_number(draft, "fontSize", 23).round()}'),
                  Slider(
                    min: 8,
                    max: 160,
                    value: _number(
                      draft,
                      'fontSize',
                      23,
                    ).clamp(8, 160).toDouble(),
                    onChanged: (v) => setLocal(() => draft['fontSize'] = v),
                  ),
                  Text(
                    'Letter spacing: ${_number(draft, "spacing", 0).toStringAsFixed(1)}',
                  ),
                  Slider(
                    min: 0,
                    max: 8,
                    value: _number(draft, 'spacing', 0).clamp(0, 8).toDouble(),
                    onChanged: (v) => setLocal(() => draft['spacing'] = v),
                  ),
                  Text(
                    'Line spacing: ${_number(draft, "lineHeight", 1.25).toStringAsFixed(2)}',
                  ),
                  Slider(
                    min: 1,
                    max: 2.5,
                    value: _number(
                      draft,
                      'lineHeight',
                      1.25,
                    ).clamp(1, 2.5).toDouble(),
                    onChanged: (v) => setLocal(() => draft['lineHeight'] = v),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final key in [
                        'bold',
                        'italic',
                        'underline',
                        'strike',
                        'highlight',
                      ])
                        FilterChip(
                          label: Text(key),
                          selected: draft[key] == true,
                          onSelected: (v) => setLocal(() => draft[key] = v),
                        ),
                    ],
                  ),
                  DropdownButton<String>(
                    value: draft['align'] as String? ?? 'Left',
                    items: const ['Left', 'Center', 'Right']
                        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                        .toList(),
                    onChanged: (v) => setLocal(() => draft['align'] = v),
                  ),
                  ListTile(
                    title: const Text('Text color'),
                    trailing: CircleAvatar(
                      backgroundColor: _color(draft, 'ink', 0xFF222222),
                    ),
                    onTap: () async {
                      final value = await journalColorDialog(
                        context,
                        draft['ink'] as int? ?? 0xFF222222,
                      );
                      if (context.mounted && value != null) {
                        setLocal(() => draft['ink'] = value);
                      }
                    },
                  ),
                ],
                if (draft['type'] == 'image') ...[
                  SwitchListTile(
                    title: const Text('Fit entire image'),
                    value: draft['contain'] == true,
                    onChanged: (v) => setLocal(() => draft['contain'] = v),
                  ),
                  for (final k in ['crop', 'ax', 'ay']) ...[
                    Text(
                      {
                        'crop': 'Crop zoom',
                        'ax': 'Horizontal focus',
                        'ay': 'Vertical focus',
                      }[k]!,
                    ),
                    Slider(
                      min: k == 'crop' ? 1 : -1,
                      max: k == 'crop' ? 5 : 1,
                      value: _number(draft, k, k == 'crop' ? 1 : 0),
                      onChanged: (v) => setLocal(() => draft[k] = v),
                    ),
                  ],
                ],
                SwitchListTile(
                  title: const Text('Outline'),
                  value: draft['border'] == true,
                  onChanged: (v) => setLocal(() => draft['border'] = v),
                ),
                ExpansionTile(
                  title: const Text('Corners'),
                  children: [
                    for (final k in ['radius', 'tl', 'tr', 'bl', 'br'])
                      Row(
                        children: [
                          Text(
                            {
                              'radius': 'All',
                              'tl': 'Top left',
                              'tr': 'Top right',
                              'bl': 'Bottom left',
                              'br': 'Bottom right',
                            }[k]!,
                          ),
                          Expanded(
                            child: Slider(
                              max: 180,
                              value: _number(
                                draft,
                                k,
                                _number(draft, 'radius', 0),
                              ),
                              onChanged: (v) => setLocal(() {
                                draft[k] = v;
                                if (k == 'radius') {
                                  for (final key in ['tl', 'tr', 'bl', 'br']) {
                                    draft.remove(key);
                                  }
                                }
                              }),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                if ([
                  'sticky',
                  'widget',
                  'shape',
                  'code',
                  'text',
                ].contains(draft['type']))
                  ListTile(
                    title: const Text('Fill color'),
                    trailing: CircleAvatar(
                      backgroundColor: _color(draft, 'fill', 0xFFFFE070),
                    ),
                    onTap: () async {
                      final value = await journalColorDialog(
                        context,
                        draft['fill'] as int? ?? 0xFFFFE070,
                      );
                      if (context.mounted && value != null) {
                        setLocal(() => draft['fill'] = value);
                      }
                    },
                  ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, draft),
                  child: const Text('Apply'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted && result != null) {
      _editElement(id, (e) => e.addAll(result));
    }
  }

  Offset _toPage(Offset global) {
    final box = _pageKey.currentContext?.findRenderObject() as RenderBox?;
    return _world(box?.globalToLocal(global) ?? global);
  }

  void _startGesture(String id, Offset global) {
    final element = _element(id);
    if (element == null || element['locked'] == true) {
      return;
    }
    setState(() => _selected = id);
    _start = copyJournalMap(element);
    _focal = _toPage(global);
    _vm.beginGesture();
  }

  void _updateGesture(
    String id,
    Offset global,
    double scale,
    double rotation, {
    bool resize = false,
    bool rotate = false,
  }) {
    final start = _start;
    final focal = _focal;
    if (start == null || focal == null || start['id'] != id) {
      return;
    }
    final delta = _toPage(global) - focal;
    final w = _number(start, 'w', 100);
    final h = _number(start, 'h', 100);
    final x = _number(start, 'x', 0);
    final y = _number(start, 'y', 0);
    final angle = _number(start, 'rotation', 0);
    double factor = scale;
    double turn = rotation;
    Offset move = delta;
    if (resize) {
      final projected = Offset(
        delta.dx * math.cos(angle) + delta.dy * math.sin(angle),
        -delta.dx * math.sin(angle) + delta.dy * math.cos(angle),
      );
      factor = 1 + (projected.dx / w + projected.dy / h) / 2;
      move = Offset.zero;
    } else if (rotate) {
      final center = Offset(x + w / 2, y + h / 2);
      final before = focal - center;
      final after = _toPage(global) - center;
      turn = math.atan2(after.dy, after.dx) - math.atan2(before.dy, before.dx);
      factor = 1;
      move = Offset.zero;
    }
    factor = factor.clamp(.15, 5).toDouble();
    final nw = (w * factor)
        .clamp(32, _infinite ? double.infinity : 1400)
        .toDouble();
    final nh = (h * factor)
        .clamp(32, _infinite ? double.infinity : 1400)
        .toDouble();
    final page = _doc.pages[_pageIndex];
    final pw = sheetSize(page).width;
    final ph = sheetSize(page).height;
    _editElement(id, (e) {
      e['w'] = nw;
      e['h'] = nh;
      final nx = (x + (w - nw) / 2 + move.dx)
          .clamp(-nw + 24, pw - 24)
          .toDouble();
      final ny = (y + (h - nh) / 2 + move.dy)
          .clamp(-nh + 24, ph - 24)
          .toDouble();
      e['x'] = (nx + nw / 2 - pw / 2).abs() < 5 ? pw / 2 - nw / 2 : nx;
      e['y'] = (ny + nh / 2 - ph / 2).abs() < 5 ? ph / 2 - nh / 2 : ny;
      if (_infinite) {
        e['x'] = x + (w - nw) / 2 + move.dx;
        e['y'] = y + (h - nh) / 2 + move.dy;
      }
      final raw = angle + turn;
      final snapped = (raw / (math.pi / 4)).round() * (math.pi / 4);
      e['rotation'] = (raw - snapped).abs() < .035 ? snapped : raw;
      e['fontSize'] = (_number(start, 'fontSize', 23) * factor)
          .clamp(8, 160)
          .toDouble();
    }, preview: true);
  }

  void _endGesture() {
    // A tap may start a scale recognizer; a no-op is harmless and never changes geometry.
    if (_start != null) {
      _vm.endGesture();
    }
    _start = null;
    _focal = null;
  }

  void _layer(bool front) {
    final id = _selected;
    if (id == null) {
      return;
    }
    _editPage((page) {
      final elements = _objects(page, 'elements');
      final index = elements.indexWhere((e) => e['id'] == id);
      if (index < 0) {
        return;
      }
      final element = elements.removeAt(index);
      elements.insert(front ? elements.length : 0, element);
    });
  }

  void _duplicate() {
    final element = _element(_selected);
    if (element == null) {
      return;
    }
    final next = copyJournalMap(element)
      ..['id'] = journalId()
      ..['x'] = _number(element, 'x', 0) + 15
      ..['y'] = _number(element, 'y', 0) + 15
      ..['locked'] = false;
    _editPage((page) => _objects(page, 'elements').add(next));
    setState(() => _selected = next['id'] as String);
  }

  void _deleteElement() {
    final id = _selected;
    _editPage(
      (page) => _objects(page, 'elements').removeWhere((e) => e['id'] == id),
    );
    setState(() => _selected = null);
  }

  late PageController _reader = _controller(
    widget.document,
    widget.initialPage,
  );
  PageController _controller(CreativeDocument doc, int index) => PageController(
    initialPage: index,
    keepPage: false,
    viewportFraction:
        doc.data['layout'] == 'Book' ||
            doc.pages.isEmpty ||
            doc.pages[index]['infinite'] == true
        ? 1
        : doc.pages[index]['landscape'] == true
        ? .62
        : .92,
  );
  void _replaceReader() {
    final previous = _reader;
    _reader = _controller(_doc, _pageIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      previous.dispose();
    });
  }

  Offset _origin = Offset.zero, _anchor = Offset.zero;
  double _zoom = 1, _beforeZoom = 1;
  Size _view = Size.zero;
  bool get _infinite =>
      !_doc.isNote && _doc.pages[_pageIndex]['infinite'] == true;
  bool get _book => _doc.data['layout'] == 'Book';
  Offset _world(Offset local) => _infinite ? local - _origin : local;
  void _resetView() {
    _viewport.value = Matrix4.identity();
    _zoom = 1;
    _origin = Offset.zero;
  }

  void _activate(int i) {
    if (i == _page) {
      return;
    }
    setState(() {
      _page = i;
      _typing = null;
      _pending = [];
      _selected = null;
      _resetView();
    });
  }

  void _switchPage(int index) {
    final target = index.clamp(0, _doc.pages.length - 1);
    if (_reader.hasClients &&
        _reader.position.viewportDimension > 0 &&
        target <=
            (_reader.position.maxScrollExtent /
                    (_reader.position.viewportDimension *
                        _reader.viewportFraction))
                .round()) {
      _reader.animateToPage(
        target,
        duration: Duration(milliseconds: _book ? 430 : 300),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _activate(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _reader.hasClients) {
          _reader.jumpToPage(target);
        }
      });
    }
  }

  Future<void> _newPage() async {
    final config = await Navigator.push<BookSetup>(
      context,
      MaterialPageRoute(
        builder: (c) => Theme(
          data: hdsDarkTheme(c),
          child: const NotebookSetup(pageOnly: true),
        ),
      ),
    );
    if (!mounted || config == null) {
      return;
    }
    _vm.change((d) {
      if (config.layout != 'Infinite') {
        d['layout'] = config.layout;
      }
      (d['pages'] as List).add(config.page());
    });
    setState(() {
      _page = _doc.pages.length - 1;
      _resetView();
      _replaceReader();
      _selected = null;
      _mode = 'Object';
    });
  }

  Future<void> _pages({bool search = false}) async {
    var query = '';
    final pages = _doc.pages;
    final choice = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: SizedBox(
              height: MediaQuery.sizeOf(c).height * .67,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      autofocus: search,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search this journal',
                      ),
                      onChanged: (v) =>
                          update(() => query = v.toLowerCase().trim()),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final (i, page) in pages.indexed)
                          if (pageText(page).toLowerCase().contains(query))
                            ListTile(
                              selected: i == _pageIndex,
                              leading: SizedBox(
                                width: 48,
                                height: 54,
                                child: PagePreview(_doc, page),
                              ),
                              title: Text(
                                page['cover'] == true
                                    ? 'Cover'
                                    : 'Page ${i + 1 - (pages.first['cover'] == true ? 1 : 0)}',
                              ),
                              subtitle: Text(
                                pageText(page)
                                    .split('\n')
                                    .firstWhere(
                                      (s) => s.toLowerCase().contains(query),
                                      orElse: () => '',
                                    ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.pop(c, i),
                            ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted && choice != null) {
      _switchPage(choice);
      if (query.isNotEmpty) {
        final e = _objects(pages[choice], 'elements')
            .where((e) => '${e['text']}'.toLowerCase().contains(query))
            .firstOrNull;
        if (e != null) {
          _focusResult(choice, e);
        }
      }
    }
  }

  Future<void> _focusResult(int index, JournalMap e) async {
    await Future<void>.delayed(const Duration(milliseconds: 480));
    if (!mounted || _pageIndex != index) {
      return;
    }
    setState(() {
      _mode = 'Object';
      _selected = e['id'];
      if (_infinite) {
        _origin =
            _view.center(Offset.zero) -
            Offset(
              _number(e, 'x', 0) + _number(e, 'w', 0) / 2,
              _number(e, 'y', 0) + _number(e, 'h', 0) / 2,
            );
      }
    });
  }

  Widget _readerView(CreativeDocument doc, int index) {
    return PageView.builder(
      controller: _reader,
      pageSnapping: _book,
      scrollDirection: _book ? Axis.horizontal : Axis.vertical,
      physics: _mode == 'Object'
          ? const PageScrollPhysics()
          : const NeverScrollableScrollPhysics(),
      itemCount: doc.pages.length,
      onPageChanged: _activate,
      itemBuilder: (c, i) {
        final p = doc.pages[i];
        final face = Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: i == index
              ? _canvas(p)
              : GestureDetector(
                  onTap: () => _switchPage(i),
                  child: PagePreview(doc, p),
                ),
        );
        if (!_book) {
          return face;
        }
        return AnimatedBuilder(
          animation: _reader,
          child: face,
          builder: (ctx, child) {
            final turn =
                (_reader.hasClients && _reader.position.hasContentDimensions
                        ? (_reader.page ?? index.toDouble()) - i
                        : 0.0)
                    .clamp(-1.0, 1.0);
            return Transform(
              alignment: turn < 0
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              transform: Matrix4.identity()
                ..setEntry(3, 2, .0011)
                ..rotateY(turn * 1.24),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: turn < 0
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    end: turn < 0
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    colors: [
                      Colors.black.withValues(alpha: turn.abs() * .65),
                      Colors.transparent,
                      Colors.black.withValues(alpha: turn.abs() * .16),
                    ],
                    stops: const [0, .22, 1],
                  ),
                ),
                child: child,
              ),
            );
          },
        );
      },
    );
  }

  Widget _canvas(JournalMap page) {
    final size = sheetSize(page);
    return LayoutBuilder(
      builder: (c, box) {
        if (_infinite) {
          final view = Size(box.maxWidth / _zoom, box.maxHeight / _zoom);
          _view = view;
          return ClipRect(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: _mode != 'Pan'
                  ? null
                  : (d) {
                      _beforeZoom = _zoom;
                      _anchor = d.localFocalPoint / _zoom - _origin;
                    },
              onScaleUpdate: _mode != 'Pan'
                  ? null
                  : (d) => setState(() {
                      _zoom = (_beforeZoom * d.scale).clamp(.18, 8.0);
                      _origin = d.localFocalPoint / _zoom - _anchor;
                    }),
              child: FittedBox(
                fit: BoxFit.fill,
                child: SizedBox.fromSize(size: view, child: _scene(page)),
              ),
            ),
          );
        }
        final fit = math.min(
          box.maxWidth / size.width,
          box.maxHeight / size.height,
        );
        final sheet = Center(
          child: SizedBox(
            width: size.width * fit,
            height: size.height * fit,
            child: FittedBox(
              child: SizedBox.fromSize(size: size, child: _scene(page)),
            ),
          ),
        );
        if (_mode != 'Pan') {
          return Transform(transform: _viewport.value, child: sheet);
        }
        return InteractiveViewer(
          transformationController: _viewport,
          minScale: .5,
          maxScale: 6,
          boundaryMargin: const EdgeInsets.all(180),
          child: sheet,
        );
      },
    );
  }

  Widget _scene(JournalMap page) {
    final origin = _infinite ? _origin : Offset.zero;
    return ClipRect(
      key: _pageKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: sheetPaper(_doc, page, origin: origin)),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              if (_mode == 'Type') {
                final size = _infinite ? _view : sheetSize(page);
                final start = Offset(
                  d.localPosition.dx.clamp(
                    0.0,
                    math.max(0.0, size.width - 102),
                  ),
                  d.localPosition.dy.clamp(
                    0.0,
                    math.max(0.0, size.height - 62),
                  ),
                );
                _newElement(
                  'text',
                  at: _world(start),
                  extra: {
                    'w': math.min(284.0, size.width - start.dx),
                    'h': math.min(125.0, size.height - start.dy),
                  },
                );
                setState(() => _typing = _selected);
              } else {
                setState(() => _selected = null);
              }
            },
          ),
          IgnorePointer(
            ignoring: _mode != 'Object',
            child: Stack(
              children: [
                for (final e in _objects(page, 'elements'))
                  if (!_infinite ||
                      Rect.fromLTWH(
                            _number(e, 'x', 0) + origin.dx,
                            _number(e, 'y', 0) + origin.dy,
                            _number(e, 'w', 100),
                            _number(e, 'h', 100),
                          )
                          .inflate(
                            math.max(
                              _number(e, 'w', 100),
                              _number(e, 'h', 100),
                            ),
                          )
                          .overlaps(Offset.zero & _view))
                    _objectWidget(e),
              ],
            ),
          ),
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _StrokePainter(
                  _objects(page, 'strokes'),
                  _pending,
                  _inkColor,
                  _pen == 'Highlighter' ? math.max(14.0, _penWidth) : _penWidth,
                  _pen == 'Highlighter',
                  origin: origin,
                ),
              ),
            ),
          ),
          if (_mode == 'Draw')
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                _point(_world(d.localPosition));
                _finishStroke();
              },
              onPanStart: (d) => _point(_world(d.localPosition)),
              onPanUpdate: (d) => _point(_world(d.localPosition)),
              onPanEnd: (_) => _finishStroke(),
              onPanCancel: () => setState(() => _pending = []),
            ),
        ],
      ),
    );
  }

  void _point(Offset point) {
    if (_pen == 'Eraser') {
      _erase(point);
      return;
    }
    if (_pending.isEmpty || (_pending.last - point).distance > .55) {
      setState(() => _pending.add(point));
    }
  }

  Future<void> _insertMedia() async {
    final repo = ref.read(creativeRepositoryProvider);
    final owner = _doc.id;
    try {
      final files = await ImagePicker().pickMultipleMedia();
      var offset = 0.0;
      for (final file in files) {
        if (!mounted) {
          return;
        }
        final video =
            file.mimeType?.startsWith('video/') == true ||
            RegExp(
              r'\.(mp4|mov|webm|mkv|m4v|3gp)$',
              caseSensitive: false,
            ).hasMatch(file.name);
        final bytes = await file.readAsBytes();
        final id = await repo.putAsset(owner, bytes);
        if (!mounted) {
          return;
        }
        _newElement(
          video ? 'video' : 'image',
          content: file.name,
          at: _drop + Offset(offset, offset),
          extra: {
            'asset': id,
            'mime':
                file.mimeType ??
                (file.name.toLowerCase().endsWith('.webm')
                    ? 'video/webm'
                    : 'video/mp4'),
            'w': 260.0,
            'h': 180.0,
            'radius': 10.0,
            'contain': true,
          },
        );
        offset = (offset + 24) % 144;
      }
    } catch (_) {
      if (mounted) {
        _message('Cannot add this file. Check format and free space.');
      }
    }
  }

  Offset get _drop => _infinite
      ? _view.center(Offset.zero) - _origin - const Offset(105, 58)
      : const Offset(48, 64);
  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _play(JournalMap e) async {
    final repo = ref.read(creativeRepositoryProvider);
    final owner = _doc.id;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            JournalVideo(repo, owner, e['asset'], e['mime'] ?? 'video/mp4'),
      ),
    );
  }

  Future<void> _insertNote() async {
    final notes = (ref.read(creativeLibraryProvider).asData?.value ?? [])
        .where((d) => d.isNote)
        .toList();
    final item = await showModalBottomSheet<CreativeDocument>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            if (notes.isEmpty)
              const ListTile(
                title: Text('Create a Quick Note or Code Note first.'),
              ),
            for (final note in notes)
              ListTile(
                leading: Icon(
                  note.data['code'] == true
                      ? Icons.code
                      : Icons.sticky_note_2_outlined,
                ),
                title: Text(note.title.isEmpty ? 'Untitled' : note.title),
                subtitle: Text(
                  note.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(c, note),
              ),
          ],
        ),
      ),
    );
    if (item == null || !mounted) {
      return;
    }
    final text = [
      item.title,
      item.body,
      for (final t in item.data['tasks'] as List? ?? [])
        '${t['done'] == true ? '☑' : '☐'} ${t['text']}',
    ].where((v) => v.isNotEmpty).join('\n');
    _newElement(
      item.data['code'] == true ? 'code' : 'sticky',
      content: text,
      extra: {
        'fill': item.color,
        'ink': readableNoteInk(item.color, null).toARGB32(),
        'fontSize': 18.0,
        'h': 240.0,
        'w': 310.0,
        'font': item.data['font'] ?? 'Sans',
      },
    );
  }

  Future<void> _widgets() async {
    final now = DateTime.now();
    final values = {
      'Checklist': '☐ Task 1\n☐ Task 2\n☐ Task 3',
      'Habit tracker': 'M  T  W  T  F  S  S\n□  □  □  □  □  □  □',
      'Mood': 'Mood   ◯  ◯  ◯  ◯  ◯',
      'Quote': '“Your words here”',
      'Date': '${now.day} / ${now.month} / ${now.year}',
      'Plan': '09:00   Focus\n10:00   Break',
      'Score': 'Today   ☆ ☆ ☆ ☆ ☆',
    };
    final value = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final entry in values.entries)
              ListTile(
                title: Text(entry.key),
                subtitle: Text(entry.value),
                onTap: () => Navigator.pop(c, entry.value),
              ),
          ],
        ),
      ),
    );
    if (value != null && mounted) {
      _newElement(
        'widget',
        content: value,
        extra: {
          'radius': 20.0,
          'w': 292.0,
          'h': 140.0,
          'fill': 0xffdff4ed,
          'fontSize': 19.0,
        },
      );
    }
  }

  Future<void> _collection() async {
    final items = (_doc.data['collection'] as List? ?? []).cast<JournalMap>();
    final result = await showModalBottomSheet<JournalMap>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Saved in this notebook')),
            if (items.isEmpty)
              const ListTile(
                title: Text('Select an object and tap Collect to reuse it.'),
              ),
            for (final item in items)
              ListTile(
                leading: SizedBox(
                  width: 60,
                  height: 52,
                  child: FittedBox(
                    child: SizedBox(
                      width: 180,
                      height: 132,
                      child: elementFace(_doc.id, item, preview: true),
                    ),
                  ),
                ),
                title: Text(
                  item['text'] ?? item['type'],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(c, item),
              ),
          ],
        ),
      ),
    );
    if (result != null && mounted) {
      _paste(result);
    }
  }

  JournalMap? _clipboard;
  void _paste(JournalMap source) {
    final e = copyJournalMap(source)
      ..addAll({
        'x': _drop.dx,
        'y': _drop.dy,
        'id': journalId(),
        'locked': false,
      });
    _editPage((p) => _objects(p, 'elements').add(e));
    setState(() {
      _selected = e['id'];
      _mode = 'Object';
    });
  }

  Future<void> _details(JournalMap item) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final v in [
              'Comment',
              'Hyperlink',
              'Schedule',
              'Move to page',
            ])
              ListTile(title: Text(v), onTap: () => Navigator.pop(c, v)),
            if (item['link'] != null)
              ListTile(
                title: Text('Open ${item['link']}'),
                onTap: () => Navigator.pop(c, 'Open'),
              ),
            if (item['date'] != null)
              ListTile(
                title: Text('Scheduled ${item['date']}'),
                onTap: () => Navigator.pop(c, 'Remove date'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) {
      return;
    }
    final id = item['id'] as String;
    if (action == 'Open') {
      final uri = Uri.tryParse(item['link']);
      if (uri != null &&
          ['https', 'http'].contains(uri.scheme) &&
          uri.host.isNotEmpty) {
        await launchUrl(uri);
      }
    } else if (action == 'Schedule') {
      final date = await showDatePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200),
      );
      if (date != null && mounted) {
        _editElement(
          id,
          (e) => e['date'] = date.toIso8601String().split('T').first,
        );
      }
    } else if (action == 'Remove date') {
      _editElement(id, (e) => e.remove('date'));
    } else if (action == 'Move to page') {
      final target = await showModalBottomSheet<int>(
        context: context,
        builder: (c) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final (i, p) in _doc.pages.indexed)
                if (i != _pageIndex)
                  ListTile(
                    title: Text(
                      p['cover'] == true ? 'Cover' : 'Sheet ${i + 1}',
                    ),
                    onTap: () => Navigator.pop(c, i),
                  ),
            ],
          ),
        ),
      );
      if (target != null && mounted) {
        final from = _pageIndex;
        _vm.change((data) {
          final pages = (data['pages'] as List).cast<JournalMap>();
          _objects(pages[from], 'elements').removeWhere((e) => e['id'] == id);
          _objects(pages[target], 'elements').add(
            copyJournalMap(item)
              ..addAll({'id': journalId(), 'x': 42.0, 'y': 48.0}),
          );
        });
        _switchPage(target);
      }
    } else {
      final key = action == 'Hyperlink' ? 'link' : 'comment';
      final result = await journalTextDialog(
        context,
        action,
        item[key] ?? '',
        multiline: key == 'comment',
      );
      if (result != null && mounted) {
        _editElement(id, (e) => e[key] = result);
      }
    }
  }

  Widget _stretch(String id, bool horizontal) {
    return Align(
      alignment: horizontal ? Alignment.centerRight : Alignment.bottomCenter,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (d) => _startGesture(id, d.globalPosition),
        onPanEnd: (_) => _endGesture(),
        onPanCancel: _endGesture,
        onPanUpdate: (d) {
          final start = _start;
          if (start == null || _focal == null) {
            return;
          }
          final a = _number(start, 'rotation', 0);
          final delta = _toPage(d.globalPosition) - _focal!;
          final v = horizontal
              ? Offset(math.cos(a), math.sin(a))
              : Offset(-math.sin(a), math.cos(a));
          final key = horizontal ? 'w' : 'h';
          final old = _number(start, key, 100);
          final length = math.max(
            32.0,
            old + delta.dx * v.dx + delta.dy * v.dy,
          );
          final center = v * ((length - old) / 2);
          _editElement(id, (e) {
            e[key] = length;
            e['x'] =
                _number(start, 'x', 0) +
                center.dx -
                (horizontal ? (length - old) / 2 : 0);
            e['y'] =
                _number(start, 'y', 0) +
                center.dy -
                (horizontal ? 0 : (length - old) / 2);
          }, preview: true);
        },
        child: Container(
          width: horizontal ? 22 : 32,
          height: horizontal ? 32 : 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _purple, width: 2),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            horizontal ? Icons.swap_horiz : Icons.swap_vert,
            color: _purple,
            size: 17,
          ),
        ),
      ),
    );
  }

  Future<void> _paper() async {
    final result = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final paper in [
              if (_doc.pages[_pageIndex]['cover'] == true) ...[
                'Marble',
                'Bloom',
              ],
              'Blank',
              'Lined',
              'Dotted',
              'Grid',
              'Vintage',
              'Black paper',
              'Toggle orientation',
              'Background color',
            ])
              ListTile(
                title: Text(paper),
                onTap: () => Navigator.pop(context, paper),
              ),
          ],
        ),
      ),
    );
    if (mounted && result == 'Background color') {
      final page = _doc.pages[_pageIndex];
      final tint = await journalColorDialog(
        context,
        page['cover'] == true ? _doc.color : page['tint'] ?? 0xfffffcf6,
      );
      if (mounted && tint != null) {
        if (page['cover'] == true) {
          _vm.change((d) => d['color'] = tint);
        } else {
          _editPage((p) {
            p['tint'] = tint;
            if (['Vintage', 'Black paper'].contains(p['paper'])) {
              p['paper'] = 'Blank';
            }
          });
        }
      }
      return;
    }
    if (mounted && result != null) {
      _editPage((page) {
        if (result == 'Toggle orientation') {
          page['landscape'] = page['landscape'] != true;
        } else {
          page['paper'] = result;
          if (page['cover'] == true) {
            page['pattern'] = result;
          }
        }
      });
    }
  }

  Future<void> _pageOptions() async {
    final result = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final action in [
              if (_doc.pages[_pageIndex]['cover'] != true) 'Duplicate page',
              if (_doc.pages[_pageIndex]['cover'] != true)
                (_infinite ? 'Use fixed page' : 'Use infinite canvas'),
              'Move page left',
              'Move page right',
              if (_doc.pages[_pageIndex]['cover'] != true) 'Delete page',
            ])
              ListTile(
                title: Text(action),
                onTap: () => Navigator.pop(context, action),
              ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) {
      return;
    }
    final index = _pageIndex;
    if (result == 'Use fixed page' || result == 'Use infinite canvas') {
      _editPage((p) => p['infinite'] = !_infinite);
      setState(() {
        _resetView();
        _replaceReader();
      });
      return;
    }
    if (result == 'Delete page') {
      if (_doc.pages.where((p) => p['cover'] != true).length <= 1) {
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete page?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) {
        return;
      }
    }
    var nextIndex = index;
    _vm.change((data) {
      final pages = (data['pages'] as List).cast<JournalMap>();
      if (result == 'Duplicate page') {
        final copy = copyJournalMap(pages[index])..['id'] = journalId();
        pages.insert(index + 1, copy);
        nextIndex = index + 1;
      } else if (result == 'Delete page' && pages.length > 1) {
        pages.removeAt(index);
        nextIndex = math.min(index, pages.length - 1);
      } else if (result == 'Move page left' && index > 0) {
        pages.insert(index - 1, pages.removeAt(index));
        nextIndex = index - 1;
      } else if (result == 'Move page right' && index < pages.length - 1) {
        pages.insert(index + 1, pages.removeAt(index));
        nextIndex = index + 1;
      }
    });
    _switchPage(nextIndex);
  }

  Future<void> _revisions() async {
    final revisions = _doc.revisions.reversed.toList();
    final result = await showModalBottomSheet<JournalMap>(
      context: context,
      builder: (context) => SafeArea(
        child: revisions.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No saved revisions yet.'),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  const ListTile(
                    title: Text('Revision history'),
                    subtitle: Text('Restore a previous checkpoint'),
                  ),
                  for (final revision in revisions)
                    ListTile(
                      leading: const Icon(Icons.history),
                      title: Text(
                        DateTime.tryParse(revision['at'] as String? ?? '')
                                ?.toLocal()
                                .toString()
                                .split('.')
                                .first ??
                            'Revision',
                      ),
                      onTap: () => Navigator.pop(context, revision['snapshot']),
                    ),
                ],
              ),
      ),
    );
    if (!mounted || result == null) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore this revision?'),
        content: const Text('Your current version remains available in Undo.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      _vm.restore(result);
      _syncNoteControllers();
      setState(() {
        _page = 0;
        _replaceReader();
        _selected = null;
        _resetView();
      });
    }
  }

  void _erase(Offset p) {
    final strokes = _objects(_doc.pages[_pageIndex], 'strokes');
    String? id;
    for (final stroke in strokes.reversed) {
      final points = (stroke['points'] as List).cast<List>();
      if (points.any(
        (point) =>
            (Offset(
                      (point[0] as num).toDouble(),
                      (point[1] as num).toDouble(),
                    ) -
                    p)
                .distance <
            math.max(18, _number(stroke, 'width', 4)),
      )) {
        id = stroke['id'] as String;
        break;
      }
    }
    if (id != null) {
      _editPage(
        (page) => _objects(page, 'strokes').removeWhere((s) => s['id'] == id),
      );
    }
  }

  void _finishStroke() {
    if (_pending.isEmpty) {
      return;
    }
    final points = _pending.map((p) => [p.dx, p.dy]).toList();
    _editPage(
      (page) => _objects(page, 'strokes').add({
        'id': journalId(),
        'points': points,
        'tool': _pen,
        'ink': _inkColor,
        'width': _pen == 'Highlighter' ? math.max(14.0, _penWidth) : _penWidth,
        'highlight': _pen == 'Highlighter',
      }),
    );
    setState(() => _pending = []);
  }

  Widget _tool(
    String label,
    IconData icon,
    VoidCallback? action, {
    bool selected = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: label,
          onPressed: action,
          style: IconButton.styleFrom(
            backgroundColor: selected
                ? const Color(0xffffad52)
                : const Color(0xff303035),
            foregroundColor: selected ? _ink : Colors.white,
          ),
          icon: Icon(icon),
        ),
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.white)),
      ],
    ),
  );

  Widget _strip(List<Widget> children) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: Row(children: children),
  );

  String? _typing;
  Widget _inlineEditor(JournalMap e, String id) {
    final ink = _color(e, 'ink', 0xff222222);
    return ColoredBox(
      color: e['type'] == 'text' && e['highlight'] != true
          ? Colors.transparent
          : _color(e, 'fill', 0xffffe070),
      child: TextFormField(
        key: ValueKey('inline-$id'),
        initialValue: e['text'] ?? '',
        autofocus: true,
        expands: true,
        minLines: null,
        maxLines: null,
        maxLength: 10000,
        textAlignVertical: TextAlignVertical.top,
        textAlign: switch (e['align']) {
          'Center' => TextAlign.center,
          'Right' => TextAlign.right,
          _ => TextAlign.left,
        },
        cursorColor: ink,
        decoration: const InputDecoration(
          filled: false,
          isDense: true,
          counterText: '',
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.all(8),
        ),
        style: TextStyle(
          fontFamily: bookFonts[e['font']],
          fontSize: _number(e, 'fontSize', 23),
          color: ink,
          fontWeight: e['bold'] == true ? FontWeight.bold : FontWeight.normal,
          height: _number(e, 'lineHeight', 1.25),
          letterSpacing: _number(e, 'spacing', 0),
          fontStyle: e['italic'] == true ? FontStyle.italic : FontStyle.normal,
          decoration: e['underline'] == true
              ? TextDecoration.underline
              : TextDecoration.none,
        ),
        onChanged: (v) => _editElement(id, (item) => item['text'] = v),
        onTapOutside: (_) {
          if (mounted) {
            setState(() => _typing = null);
          }
        },
      ),
    );
  }

  Widget _objectWidget(JournalMap e) {
    final id = e['id'] as String;
    final selected = _selected == id && _mode == 'Object';
    final locked = e['locked'] == true;
    final width = _number(e, 'w', 120);
    final height = _number(e, 'h', 90);
    final type = e['type'] as String;
    final typing = selected && _typing == id && !locked;
    final content = elementFace(_doc.id, e);
    final origin = _infinite ? _origin : Offset.zero;
    return Positioned(
      left: _number(e, 'x', 0) + origin.dx,
      top: _number(e, 'y', 0) + origin.dy,
      width: width,
      height: height,
      child: Transform.rotate(
        angle: _number(e, 'rotation', 0),
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            if (typing)
              _inlineEditor(e, id)
            else
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _selected = id;
                  _typing = null;
                }),
                onDoubleTap: () {
                  if (type == 'video') {
                    _play(e);
                  } else if (!locked &&
                      ['text', 'sticky', 'widget'].contains(type)) {
                    setState(() {
                      _selected = id;
                      _typing = id;
                    });
                  } else {
                    _editText(id);
                  }
                },
                onScaleStart: locked
                    ? null
                    : (d) => _startGesture(id, d.focalPoint),
                onScaleUpdate: locked
                    ? null
                    : (d) =>
                          _updateGesture(id, d.focalPoint, d.scale, d.rotation),
                onScaleEnd: locked ? null : (_) => _endGesture(),
                child: content,
              ),
            if (selected)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: _purple, width: 2),
                  ),
                ),
              ),
            if (selected && !locked && !typing) ...[
              _stretch(id, true),
              _stretch(id, false),
              Positioned(
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) => _startGesture(id, d.globalPosition),
                  onPanUpdate: (d) =>
                      _updateGesture(id, d.globalPosition, 1, 0, resize: true),
                  onPanEnd: (_) => _endGesture(),
                  onPanCancel: _endGesture,
                  child: Container(
                    width: 29,
                    height: 29,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: _purple, width: 2),
                    ),
                    child: const Icon(
                      Icons.open_in_full,
                      size: 16,
                      color: _purple,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) => _startGesture(id, d.globalPosition),
                  onPanUpdate: (d) =>
                      _updateGesture(id, d.globalPosition, 1, 0, rotate: true),
                  onPanEnd: (_) => _endGesture(),
                  onPanCancel: _endGesture,
                  child: Container(
                    width: 29,
                    height: 29,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: _purple, width: 2),
                    ),
                    child: const Icon(
                      Icons.rotate_right,
                      size: 18,
                      color: _purple,
                    ),
                  ),
                ),
              ),
            ],
            if (selected && locked)
              const Positioned(
                top: 2,
                right: 2,
                child: Icon(Icons.lock, size: 20, color: _purple),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteNote() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete note?'),
        content: const Text('The note and its revisions will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true || _closing) {
      return;
    }
    setState(() => _closing = true);
    final ok = await _vm.deleteNote();
    if (!mounted) {
      return;
    }
    if (!ok) {
      setState(() => _closing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Delete failed. Your note is still open.'),
        ),
      );
      return;
    }
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Navigator.pop(context);
      }
    });
  }

  void _list(String mode) {
    final text = _body.text;
    final selection = _body.selection;
    final start = selection.isValid ? selection.start : 0;
    final end = selection.isValid ? selection.end : text.length;
    final first = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
    final last = text.indexOf(
      '\n',
      end > start && text[end - 1] == '\n' ? end - 1 : end,
    );
    final stop = last < 0 ? text.length : last;
    final block = formatNoteLines(text.substring(first, stop), mode);
    final updated = text.replaceRange(first, stop, block);
    if (updated.characters.length > 10000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Note limit is 10,000 characters.')),
      );
      return;
    }
    _body.value = TextEditingValue(
      text: updated,
      selection: TextSelection(
        baseOffset: selection.isValid && selection.isCollapsed
            ? first + block.length
            : first,
        extentOffset: first + block.length,
      ),
    );
    if (updated != text) {
      _saveBody(updated);
    }
  }

  Future<void> _pickInk(CreativeDocument doc, Color current) async {
    final color = await quickJournalColor(
      context,
      current.toARGB32(),
      title: 'Font color',
      paper: doc.color,
    );
    if (mounted && color != null) {
      _vm.change((d) => d['fontColor'] = color);
    }
  }

  int _toolPage = 0;
  bool _checkedOpen = true;
  String? _focusTask;

  void _saveBody(String value) {
    _body.changed(_doc.body);
    _vm.change((d) {
      d['body'] = value;
      d['paragraphs'] = List<int>.of(_body.formats);
    });
  }

  void _task([String? after]) {
    final id = journalId();
    _focusTask = id;
    _vm.change((d) {
      final items = (d['tasks'] as List? ?? []).cast<JournalMap>();
      final index = items.indexWhere((e) => e['id'] == after);
      items.insert(index < 0 ? items.length : index + 1, {
        'id': id,
        'text': '',
        'done': false,
      });
      d['tasks'] = items;
    });
  }

  Future<void> _paperChoice(CreativeDocument doc) async {
    final selected = await showModalBottomSheet<(int, int)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Color(doc.color),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final background in [false, true]) ...[
                Text(
                  background ? 'Background' : 'Color',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: readableNoteInk(doc.color, null),
                  ),
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (
                        var i = 0;
                        i <
                            (background
                                ? paperNames.length
                                : notePapers.length);
                        i++
                      )
                        Builder(
                          builder: (_) {
                            final shade = background
                                ? [
                                    doc.color,
                                    0xFFF7D6C9,
                                    0xFFF3EDD6,
                                    0xFFFFE3D0,
                                    0xFFDBE6F1,
                                  ][i]
                                : notePapers[i];
                            final picked = background
                                ? (doc.data['paperArt'] ?? 0) == i
                                : doc.color == shade;
                            return Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: Tooltip(
                                message: background
                                    ? paperNames[i]
                                    : 'Color ${i + 1}',
                                child: GestureDetector(
                                  onTap: () => Navigator.pop(c, (
                                    shade,
                                    background
                                        ? i
                                        : doc.data['paperArt'] as int? ?? 0,
                                  )),
                                  child: Container(
                                    width: background ? 72 : 50,
                                    height: background ? 72 : 50,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(shade),
                                      border: Border.all(
                                        width: picked ? 3 : 1,
                                        color: picked
                                            ? const Color(0xFF805A0E)
                                            : const Color(0xFF86776C),
                                      ),
                                    ),
                                    child: CustomPaint(
                                      painter: NotePaper(background ? i : 0),
                                      child: picked
                                          ? Icon(
                                              Icons.check,
                                              color: readableNoteInk(
                                                shade,
                                                null,
                                              ),
                                            )
                                          : background && i == 0
                                          ? Icon(
                                              Icons.hide_image_outlined,
                                              color: readableNoteInk(
                                                shade,
                                                null,
                                              ),
                                            )
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
              ],
              TextButton(
                onPressed: () async {
                  final custom = await journalColorDialog(c, doc.color);
                  if (c.mounted && custom != null) {
                    Navigator.pop(c, (
                      custom,
                      doc.data['paperArt'] as int? ?? 0,
                    ));
                  }
                },
                child: Text(
                  'Custom color',
                  style: TextStyle(color: readableNoteInk(doc.color, null)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || selected == null) {
      return;
    }
    _vm.change((d) {
      d['color'] = selected.$1;
      d['paperArt'] = selected.$2;
    });
  }

  Widget _note(CreativeDocument doc, CreativeEditorState editor) {
    final tasks = (doc.data['tasks'] as List? ?? const []).cast<JournalMap>();
    final checked = tasks.where((t) => t['done'] == true).toList();
    final ink = readableNoteInk(doc.color, doc.data['fontColor'] as int?);
    final base = Color(doc.color);
    final bg = Color.lerp(
      base,
      base.computeLuminance() > .28 ? Colors.white : const Color(0xff737783),
      .44,
    )!;
    _body.darkCode = base.computeLuminance() < .28;
    _body.codeMode = doc.data['code'] == true;
    final family = bookFonts[doc.data['font']];
    final fg = readableNoteInk(bg.toARGB32(), null);
    final alignment = switch (doc.data['alignment']) {
      'center' => TextAlign.center,
      'right' => TextAlign.right,
      _ => TextAlign.left,
    };
    final size = (doc.data['textSize'] as num? ?? 17).toDouble();
    final art = doc.data['paperArt'] as int? ?? 0;
    InputDecoration field(String label) => InputDecoration(
      hintText: label,
      hintStyle: TextStyle(color: Color.lerp(ink, base, .35)),
      filled: false,
      border: InputBorder.none,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
    );
    Widget icon(IconData glyph, String title, VoidCallback? action) =>
        IconButton.filled(
          tooltip: title,
          style: IconButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: fg,
            disabledBackgroundColor: bg,
            disabledForegroundColor: Color.lerp(fg, bg, .68),
          ),
          onPressed: action,
          icon: Icon(glyph, size: 21),
        );
    Widget styleButton(String label, int flag) {
      final on = flag < 4
          ? (_body.styleCode & 3) == flag
          : (_body.styleCode & flag) != 0;
      return TextButton(
        style: TextButton.styleFrom(
          backgroundColor: on ? const Color(0xFFFFBC66) : bg,
          foregroundColor: on ? _ink : fg,
          minimumSize: const Size(42, 42),
        ),
        onPressed: () {
          _body.applyStyle(flag);
          _vm.change((d) => d['paragraphs'] = List<int>.of(_body.formats));
        },
        child: Text(
          label,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            fontStyle: flag == 8 ? FontStyle.italic : FontStyle.normal,
            decoration: flag == 16
                ? TextDecoration.underline
                : TextDecoration.none,
          ),
        ),
      );
    }

    Widget taskRow(JournalMap task) {
      final id = task['id'] as String;
      final done = task['done'] == true;
      void edit(void Function(JournalMap) update) => _vm.change(
        (d) => update(
          (d['tasks'] as List).cast<JournalMap>().firstWhere(
            (t) => t['id'] == id,
          ),
        ),
      );
      return Row(
        key: ValueKey(id),
        children: [
          Checkbox(
            value: done,
            activeColor: ink,
            checkColor: base,
            side: BorderSide(color: ink, width: 1.6),
            onChanged: (v) => edit((t) => t['done'] = v == true),
          ),
          Expanded(
            child: TextFormField(
              initialValue: task['text'] as String? ?? '',
              autofocus: id == _focusTask,
              decoration: field('List item'),
              textInputAction: TextInputAction.next,
              onEditingComplete: () {},
              onFieldSubmitted: (_) => _task(id),
              onChanged: (v) => edit((t) => t['text'] = v),
              cursorColor: ink,
              style: TextStyle(
                fontSize: size,
                color: ink,
                decoration: done ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Remove item',
            onPressed: () => _vm.change(
              (d) => (d['tasks'] as List).removeWhere((t) => t['id'] == id),
            ),
            icon: Icon(Icons.close, color: ink, size: 20),
          ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: base,
      body: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: NotePaper(art))),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: _close,
                        tooltip: 'Save and close',
                        icon: Icon(Icons.arrow_back, color: ink),
                      ),
                      Expanded(
                        child: Text(
                          _body.codeMode
                              ? 'Code · ${editor.status}'
                              : editor.status,
                          style: TextStyle(fontSize: 11, color: ink),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      icon(
                        doc.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                        doc.pinned ? 'Unpin' : 'Pin',
                        () => _vm.change((d) => d['pinned'] = !doc.pinned),
                      ),
                      icon(Icons.history, 'Revision history', _revisions),
                      icon(Icons.delete_outline, 'Delete note', _deleteNote),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(21, 30, 20, 90),
                    children: [
                      TextField(
                        controller: _title,
                        textAlign: alignment,
                        style: TextStyle(
                          fontFamily: family,
                          color: ink,
                          fontSize: 27,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLength: 100,
                        maxLines: null,
                        decoration: field('Title'),
                        cursorColor: ink,
                        onChanged: (v) => _vm.change((d) => d['title'] = v),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _body,
                        textAlign: alignment,
                        style: TextStyle(
                          fontFamily: family,
                          color: ink,
                          fontSize: size,
                          height: 1.45,
                        ),
                        maxLength: 10000,
                        minLines: tasks.isEmpty ? 6 : 1,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        cursorColor: ink,
                        decoration: field(tasks.isEmpty ? 'Note' : ''),
                        inputFormatters: _body.codeMode
                            ? []
                            : [NoteListInput()],
                        onChanged: _saveBody,
                      ),
                      for (final t in tasks.where((t) => t['done'] != true))
                        taskRow(t),
                      if (tasks.isNotEmpty)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => _task(),
                            icon: Icon(Icons.add, color: ink),
                            label: Text(
                              'List item',
                              style: TextStyle(color: ink),
                            ),
                          ),
                        ),
                      if (checked.isNotEmpty) ...[
                        ListTile(
                          onTap: () =>
                              setState(() => _checkedOpen = !_checkedOpen),
                          leading: Icon(
                            _checkedOpen
                                ? Icons.expand_more
                                : Icons.chevron_right,
                            color: ink,
                          ),
                          title: Text(
                            '${checked.length} checked',
                            style: TextStyle(color: ink),
                          ),
                        ),
                        if (_checkedOpen)
                          for (final t in checked) taskRow(t),
                      ],
                    ],
                  ),
                ),
                TextFieldTapRegion(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                    child: _toolPage == 0
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                icon(
                                  Icons.add_box_outlined,
                                  'Lists',
                                  () => setState(() => _toolPage = 1),
                                ),
                                icon(
                                  Icons.palette_outlined,
                                  'Color and background',
                                  () => _paperChoice(doc),
                                ),
                                icon(
                                  Icons.text_format,
                                  'Formatting',
                                  () => setState(() => _toolPage = 2),
                                ),
                                icon(
                                  Icons.undo,
                                  'Undo',
                                  editor.canUndo
                                      ? () {
                                          _vm.undo();
                                          _syncNoteControllers();
                                        }
                                      : null,
                                ),
                                icon(
                                  Icons.redo,
                                  'Redo',
                                  editor.canRedo
                                      ? () {
                                          _vm.redo();
                                          _syncNoteControllers();
                                        }
                                      : null,
                                ),
                                icon(
                                  Icons.more_horiz,
                                  'More',
                                  () => setState(() => _toolPage = 3),
                                ),
                              ],
                            ),
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      if (_toolPage == 1) ...[
                                        icon(
                                          Icons.check_box_outlined,
                                          'Checkbox',
                                          () => _task(),
                                        ),
                                        icon(
                                          Icons.remove,
                                          'Dash list',
                                          () => _list('dash'),
                                        ),
                                        icon(
                                          Icons.format_list_bulleted,
                                          'Bullet list',
                                          () => _list('bullet'),
                                        ),
                                        icon(
                                          Icons.format_list_numbered,
                                          'Numbered list',
                                          () => _list('number'),
                                        ),
                                        icon(
                                          Icons.notes,
                                          'Plain text',
                                          () => _list('plain'),
                                        ),
                                      ] else if (_toolPage == 2) ...[
                                        PopupMenuButton<String>(
                                          tooltip: 'Font',
                                          icon: Icon(
                                            Icons.font_download_outlined,
                                            color: ink,
                                          ),
                                          onSelected: (v) =>
                                              _vm.change((d) => d['font'] = v),
                                          itemBuilder: (_) => [
                                            for (final f in bookFonts.entries)
                                              PopupMenuItem(
                                                value: f.key,
                                                child: Text(
                                                  f.key,
                                                  style: TextStyle(
                                                    fontFamily: f.value,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        styleButton('H1', 1),
                                        styleButton('H2', 2),
                                        styleButton('P', 0),
                                        styleButton('B', 4),
                                        styleButton('I', 8),
                                        styleButton('U', 16),
                                        icon(
                                          Icons.format_color_text,
                                          'Font color',
                                          () => _pickInk(doc, ink),
                                        ),
                                        icon(
                                          Icons.text_decrease,
                                          'Smaller',
                                          () => _vm.change(
                                            (d) => d['textSize'] = (size - 1)
                                                .clamp(12, 32),
                                          ),
                                        ),
                                        icon(
                                          Icons.text_increase,
                                          'Larger',
                                          () => _vm.change(
                                            (d) => d['textSize'] = (size + 1)
                                                .clamp(12, 32),
                                          ),
                                        ),
                                      ] else ...[
                                        icon(
                                          Icons.code,
                                          _body.codeMode
                                              ? 'Plain note'
                                              : 'Code note',
                                          () => _vm.change(
                                            (d) => d['code'] = !_body.codeMode,
                                          ),
                                        ),
                                        for (final align in [
                                          TextAlign.left,
                                          TextAlign.center,
                                          TextAlign.right,
                                        ])
                                          icon(
                                            align == TextAlign.left
                                                ? Icons.format_align_left
                                                : align == TextAlign.center
                                                ? Icons.format_align_center
                                                : Icons.format_align_right,
                                            align.name,
                                            () => _vm.change(
                                              (d) =>
                                                  d['alignment'] = align.name,
                                            ),
                                          ),
                                        icon(
                                          Icons.save_outlined,
                                          'Save now',
                                          () => _vm.flush(),
                                        ),
                                        icon(
                                          Icons.delete_outline,
                                          'Delete',
                                          _deleteNote,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              icon(
                                Icons.close,
                                'Close toolbar',
                                () => setState(() => _toolPage = 0),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editor = ref.watch(creativeEditorProvider(widget.document));
    final doc = editor.document;
    final index = _page.clamp(0, math.max(0, doc.pages.length - 1)).toInt();
    final selected = doc.isNote ? null : _element(_selected);
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          unawaited(_close());
        }
      },
      child: AbsorbPointer(
        absorbing: _closing,
        child: doc.isNote
            ? _note(doc, editor)
            : Theme(
                data: hdsDarkTheme(context),
                child: Scaffold(
                  backgroundColor: const Color(0xff161618),
                  appBar: AppBar(
                    backgroundColor: const Color(0xFF29282A),
                    foregroundColor: Colors.white,
                    surfaceTintColor: const Color(0xFF29282A),
                    elevation: 0,
                    leading: IconButton(
                      tooltip: 'Save and close',
                      icon: const Icon(Icons.arrow_back),
                      onPressed: _close,
                    ),
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          doc.isNote && doc.title.trim().isEmpty
                              ? 'Quick Note'
                              : doc.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          editor.status,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                    actions: [
                      IconButton(
                        tooltip: 'Search pages',
                        icon: const Icon(Icons.search),
                        onPressed: () => _pages(search: true),
                      ),
                      IconButton(
                        tooltip: 'Undo',
                        onPressed: editor.canUndo
                            ? () {
                                _vm.undo();
                                _syncNoteControllers();
                                setState(() {
                                  _page = _pageIndex;
                                  _replaceReader();
                                  _selected = null;
                                  _resetView();
                                });
                              }
                            : null,
                        icon: const Icon(Icons.undo),
                      ),
                      IconButton(
                        tooltip: 'Redo',
                        onPressed: editor.canRedo
                            ? () {
                                _vm.redo();
                                _syncNoteControllers();
                                setState(() {
                                  _page = _pageIndex;
                                  _replaceReader();
                                  _selected = null;
                                  _resetView();
                                });
                              }
                            : null,
                        icon: const Icon(Icons.redo),
                      ),
                      if (doc.isNote)
                        IconButton(
                          tooltip: 'Delete note',
                          onPressed: _deleteNote,
                          icon: const Icon(Icons.delete_outline),
                        ),
                      PopupMenuButton<String>(
                        onSelected: (action) async {
                          if (action == 'Revisions') {
                            await _revisions();
                          } else if (action == 'Save') {
                            await _vm.flush();
                          } else if (action == 'Rename') {
                            final name = await journalTextDialog(
                              context,
                              'Notebook name',
                              doc.title,
                            );
                            if (mounted &&
                                name != null &&
                                name.trim().isNotEmpty) {
                              _vm.change((d) => d['title'] = name.trim());
                              _syncNoteControllers();
                            }
                          } else if (action == 'Cover') {
                            final color = await quickJournalColor(
                              context,
                              doc.color,
                              title: doc.isNote ? 'Note color' : 'Cover color',
                            );
                            if (mounted && color != null) {
                              _vm.change((d) => d['color'] = color);
                            }
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'Save',
                            child: Text('Save now'),
                          ),
                          const PopupMenuItem(
                            value: 'Revisions',
                            child: Text('Revision history'),
                          ),
                          if (!doc.isNote) ...[
                            const PopupMenuItem(
                              value: 'Rename',
                              child: Text('Rename notebook'),
                            ),
                            const PopupMenuItem(
                              value: 'Cover',
                              child: Text('Cover color'),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                  body: SafeArea(
                    top: false,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 3, 4, 3),
                          child: Row(
                            children: [
                              for (final mode in [
                                'Object',
                                'Type',
                                'Draw',
                                'Pan',
                              ])
                                Expanded(
                                  child: TextButton(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      backgroundColor: _mode == mode
                                          ? const Color(0xff92480c)
                                          : const Color(0xff2c2b2e),
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(0, 44),
                                    ),
                                    onPressed: () => setState(() {
                                      _mode = mode;
                                      _selected = null;
                                      _pending = [];
                                    }),
                                    child: FittedBox(
                                      child: Text(
                                        mode == 'Pan' ? 'Zoom / Pan' : mode,
                                      ),
                                    ),
                                  ),
                                ),
                              IconButton(
                                tooltip: 'Reset zoom',
                                icon: const Icon(Icons.fit_screen),
                                onPressed: () => setState(_resetView),
                              ),
                            ],
                          ),
                        ),
                        Expanded(child: _readerView(doc, index)),
                        Center(
                          child: _strip([
                            IconButton(
                              tooltip: 'All pages',
                              icon: const Icon(Icons.grid_view),
                              onPressed: _pages,
                            ),
                            IconButton(
                              tooltip: _book
                                  ? 'Switch to vertical'
                                  : 'Switch to book',
                              icon: Icon(
                                _book ? Icons.menu_book : Icons.swap_vert,
                              ),
                              onPressed: () {
                                _vm.change(
                                  (d) =>
                                      d['layout'] = _book ? 'Vertical' : 'Book',
                                );
                                setState(_replaceReader);
                              },
                            ),
                            IconButton(
                              tooltip: 'Previous page',
                              onPressed: index > 0
                                  ? () => _switchPage(index - 1)
                                  : null,
                              icon: const Icon(Icons.chevron_left),
                            ),
                            Text(
                              doc.pages[index]['cover'] == true
                                  ? 'Cover'
                                  : _infinite
                                  ? '∞'
                                  : '${index + 1 - (doc.pages.first['cover'] == true ? 1 : 0)} / ${doc.pages.length - (doc.pages.first['cover'] == true ? 1 : 0)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Next page',
                              onPressed: index + 1 < doc.pages.length
                                  ? () => _switchPage(index + 1)
                                  : null,
                              icon: const Icon(Icons.chevron_right),
                            ),
                            IconButton(
                              tooltip: 'Add page',
                              icon: const Icon(Icons.add_box_outlined),
                              onPressed: _newPage,
                            ),
                            IconButton(
                              tooltip: 'Page options',
                              icon: const Icon(Icons.more_horiz),
                              onPressed: _pageOptions,
                            ),
                          ]),
                        ),
                        const Divider(height: 1, color: _line),
                        if (_mode == 'Draw') ...[
                          _strip([
                            for (final pen in [
                              'Pen',
                              'Pencil',
                              'Brush',
                              'Marker',
                              'Highlighter',
                              'Eraser',
                            ])
                              _tool(
                                pen,
                                pen == 'Eraser'
                                    ? Icons.auto_fix_normal
                                    : pen == 'Highlighter'
                                    ? Icons.format_color_fill
                                    : Icons.edit,
                                () => setState(() {
                                  _pen = pen;
                                  _penWidth = switch (pen) {
                                    'Pencil' => 1.5,
                                    'Brush' => 9,
                                    'Marker' => 7,
                                    'Highlighter' => 18,
                                    _ => 4,
                                  };
                                }),
                                selected: _pen == pen,
                              ),
                            _tool('Ink', Icons.palette, () async {
                              final color = await journalColorDialog(
                                context,
                                _inkColor,
                              );
                              if (mounted && color != null) {
                                setState(() => _inkColor = color);
                              }
                            }),
                            SizedBox(
                              width: 140,
                              child: Slider(
                                min: 1,
                                max: 30,
                                value: _penWidth,
                                label: _penWidth.round().toString(),
                                onChanged: (v) => setState(() => _penWidth = v),
                              ),
                            ),
                          ]),
                        ] else if (selected != null && _mode == 'Object') ...[
                          _strip([
                            if (selected['type'] == 'video')
                              _tool(
                                'Play',
                                Icons.play_circle_outline,
                                () => _play(selected),
                              ),
                            if ([
                              'text',
                              'sticky',
                              'code',
                              'widget',
                            ].contains(selected['type']))
                              _tool(
                                'Edit',
                                Icons.edit,
                                selected['locked'] == true
                                    ? null
                                    : () => _editText(selected['id'] as String),
                              ),
                            _tool(
                              selected['type'] == 'image' ? 'Crop' : 'Style',
                              Icons.palette,
                              selected['locked'] == true ? null : _style,
                            ),
                            _tool('Duplicate', Icons.copy, _duplicate),
                            _tool('Copy', Icons.content_copy, () {
                              setState(
                                () => _clipboard = copyJournalMap(selected),
                              );
                              _message('Copied');
                            }),
                            if (_clipboard != null)
                              _tool(
                                'Paste',
                                Icons.paste,
                                () => _paste(_clipboard!),
                              ),
                            _tool('Collect', Icons.bookmark_add_outlined, () {
                              _vm.change(
                                (d) => (d['collection'] ??= <JournalMap>[]).add(
                                  copyJournalMap(selected),
                                ),
                              );
                              _message('Saved in this notebook');
                            }),
                            _tool(
                              'More',
                              Icons.more_horiz,
                              selected['locked'] == true
                                  ? null
                                  : () => _details(selected),
                            ),
                            _tool(
                              'Front',
                              Icons.flip_to_front,
                              () => _layer(true),
                            ),
                            _tool(
                              'Back',
                              Icons.flip_to_back,
                              () => _layer(false),
                            ),
                            _tool(
                              selected['locked'] == true ? 'Unlock' : 'Lock',
                              selected['locked'] == true
                                  ? Icons.lock_open
                                  : Icons.lock,
                              () => _editElement(
                                selected['id'] as String,
                                (e) => e['locked'] = e['locked'] != true,
                              ),
                            ),
                            _tool(
                              'Delete',
                              Icons.delete_outline,
                              _deleteElement,
                            ),
                            _tool(
                              'Done',
                              Icons.check,
                              () => setState(() => _selected = null),
                            ),
                          ]),
                        ] else ...[
                          _strip([
                            _tool(
                              'Media',
                              Icons.photo_library_outlined,
                              _insertMedia,
                            ),
                            _tool('Text', Icons.title, () => _addText('text')),
                            _tool(
                              'Notes',
                              Icons.note_alt_outlined,
                              _insertNote,
                            ),
                            _tool('Code', Icons.code, () => _addText('code')),
                            _tool(
                              'Widgets',
                              Icons.dashboard_customize_outlined,
                              _widgets,
                            ),
                            if (_clipboard != null)
                              _tool(
                                'Paste',
                                Icons.paste,
                                () => _paste(_clipboard!),
                              ),
                            _tool(
                              'Saved',
                              Icons.bookmarks_outlined,
                              _collection,
                            ),
                            _tool(
                              'Sticky',
                              Icons.sticky_note_2_outlined,
                              () => _addText('sticky'),
                            ),
                            _tool(
                              'Sticker',
                              Icons.emoji_emotions_outlined,
                              () => _chooseObject(true),
                            ),
                            _tool(
                              'Shape',
                              Icons.category_outlined,
                              () => _chooseObject(false),
                            ),
                            _tool('Paper', Icons.description_outlined, _paper),
                            _tool(
                              'Draw',
                              Icons.draw,
                              () => setState(() => _mode = 'Draw'),
                            ),
                          ]),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

String pageText(JournalMap p) => [
  for (final e in _objects(p, 'elements'))
    '${e['text'] ?? ''} ${e['link'] ?? ''} ${e['comment'] ?? ''}',
].join('\n');
String documentText(CreativeDocument d) => [
  d.title,
  d.body,
  for (final t in d.data['tasks'] as List? ?? []) t['text'],
  ...d.pages.map(pageText),
].join('\n');

Size sheetSize(JournalMap p) {
  final h = switch (p['size']) {
    'Square' => 480.0,
    'A4' => 679.0,
    _ => 660.0,
  };
  if (p['size'] == 'Square') {
    return const Size(660, 660);
  }
  return p['landscape'] == true ? Size(h, 480) : Size(480, h);
}

Widget sheetPaper(
  CreativeDocument doc,
  JournalMap p, {
  Offset origin = Offset.zero,
}) {
  final kind = p['paper'] as String? ?? 'Blank';
  if (p['cover'] == true) {
    return CustomPaint(
      painter: NotebookPaper(p['pattern'] ?? 'Plain', Color(doc.color)),
    );
  }
  if (p['infinite'] != true &&
      (p['tint'] == null || kind == 'Black paper' || kind == 'Vintage')) {
    return CustomPaint(painter: _PaperPainter(kind));
  }
  return CustomPaint(
    painter: NotebookPaper(
      kind,
      _color(p, 'tint', 0xfffffcf6),
      origin: origin,
      binding: p['infinite'] == true ? 'Plain' : p['binding'] ?? 'Plain',
    ),
  );
}

Widget elementFace(String owner, JournalMap e, {bool preview = false}) {
  final type = e['type'];
  final text = e['text'] as String? ?? '';
  final base = _color(e, 'fill', 0xffffe070);
  final style = TextStyle(
    fontFamily: bookFonts[e['font']] ?? 'sans-serif',
    fontSize: _number(e, 'fontSize', 23),
    color: _color(e, 'ink', 0xff222222),
    letterSpacing: _number(e, 'spacing', 0),
    height: _number(e, 'lineHeight', 1.25),
    fontWeight: e['bold'] == true ? FontWeight.bold : FontWeight.normal,
    fontStyle: e['italic'] == true ? FontStyle.italic : FontStyle.normal,
    decoration: TextDecoration.combine([
      if (e['underline'] == true) TextDecoration.underline,
      if (e['strike'] == true) TextDecoration.lineThrough,
    ]),
  );
  final bg =
      ['sticky', 'widget', 'code'].contains(type) || e['highlight'] == true;
  final r = _number(e, 'radius', type == 'sticky' ? 10 : 0);
  final radius = BorderRadius.only(
    topLeft: Radius.circular(_number(e, 'tl', r)),
    topRight: Radius.circular(_number(e, 'tr', r)),
    bottomLeft: Radius.circular(_number(e, 'bl', r)),
    bottomRight: Radius.circular(_number(e, 'br', r)),
  );
  Widget child;
  if (type == 'image') {
    child = ClipRect(
      child: Transform.scale(
        scale: _number(e, 'crop', 1),
        alignment: Alignment(_number(e, 'ax', 0), _number(e, 'ay', 0)),
        child: JournalImage(
          owner,
          e['asset'],
          alignment: Alignment(_number(e, 'ax', 0), _number(e, 'ay', 0)),
          pixels: preview ? 420 : 1440,
          fit: e['contain'] == true ? BoxFit.contain : BoxFit.cover,
        ),
      ),
    );
  } else if (type == 'video') {
    child = ColoredBox(
      color: const Color(0xff222735),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Flexible(
              child: Icon(
                Icons.play_circle_fill,
                color: Colors.white,
                size: 40,
              ),
            ),
            Flexible(
              child: Text(
                text,
                style: const TextStyle(color: Colors.white),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  } else if (type == 'shape') {
    child = CustomPaint(painter: _ShapePainter(text, base));
  } else {
    child = Container(
      color: bg ? base : null,
      padding: EdgeInsets.all(type == 'sticker' ? 0 : 8),
      alignment: type == 'sticker' ? Alignment.center : Alignment.topLeft,
      child: SizedBox(
        width: double.infinity,
        child: type == 'code'
            ? Text.rich(syntaxSpan(text, style, base.computeLuminance() < .28))
            : Text(
                text,
                style: style,
                textAlign: type == 'sticker'
                    ? TextAlign.center
                    : switch (e['align']) {
                        'Center' => TextAlign.center,
                        'Right' => TextAlign.right,
                        _ => TextAlign.left,
                      },
              ),
      ),
    );
  }
  return DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      borderRadius: radius,
      border: e['border'] == true
          ? Border.all(color: _color(e, 'ink', 0xff252525), width: 2)
          : null,
    ),
    child: ClipRRect(borderRadius: radius, child: child),
  );
}

class PagePreview extends StatelessWidget {
  const PagePreview(
    this.doc,
    this.page, {
    super.key,
    this.fit = BoxFit.contain,
  });
  final CreativeDocument doc;
  final JournalMap page;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) {
    final size = sheetSize(page);
    return RepaintBoundary(
      child: FittedBox(
        fit: fit,
        clipBehavior: Clip.hardEdge,
        child: SizedBox.fromSize(
          size: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              sheetPaper(doc, page),
              for (final e in _objects(page, 'elements'))
                Positioned(
                  left: _number(e, 'x', 0),
                  top: _number(e, 'y', 0),
                  width: _number(e, 'w', 100),
                  height: _number(e, 'h', 100),
                  child: Transform.rotate(
                    angle: _number(e, 'rotation', 0),
                    child: elementFace(doc.id, e, preview: true),
                  ),
                ),
              CustomPaint(
                painter: _StrokePainter(
                  _objects(page, 'strokes'),
                  const [],
                  0,
                  1,
                  false,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaperPainter extends CustomPainter {
  _PaperPainter(this.paper);
  final String paper;
  @override
  void paint(Canvas canvas, Size size) {
    final dark = paper == 'Black paper';
    final vintage = paper == 'Vintage';
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = dark
            ? const Color(0xFF222222)
            : vintage
            ? const Color(0xFFF6E6BE)
            : Colors.white,
    );
    final line = Paint()
      ..color = (dark
          ? const Color(0xFF555555)
          : vintage
          ? const Color(0xFFC6AC7E)
          : const Color(0xFFD9D9D9))
      ..strokeWidth = 1;
    if (['Lined', 'Grid', 'Vintage', 'Black paper'].contains(paper)) {
      for (double y = 24; y < size.height; y += 24) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      }
    }
    if (paper == 'Grid') {
      for (double x = 24; x < size.width; x += 24) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      }
    }
    if (paper == 'Dotted') {
      for (double y = 16; y < size.height; y += 20) {
        for (double x = 16; x < size.width; x += 20) {
          canvas.drawCircle(Offset(x, y), 1, line);
        }
      }
    }
    final binding = Paint()
      ..color = dark ? const Color(0xFF777777) : const Color(0xFFB6B6B6);
    canvas.drawLine(
      const Offset(27, 0),
      Offset(27, size.height),
      binding..strokeWidth = 1,
    );
    for (double y = 24; y < size.height - 12; y += 44) {
      canvas.drawCircle(Offset(13, y), 4, binding);
      canvas.drawLine(
        Offset(0, y),
        Offset(12, y),
        Paint()
          ..color = (dark ? Colors.white : const Color(0xFF444444))
          ..strokeWidth = 3,
      );
    }
    canvas.drawRect(
      (Offset.zero & size).deflate(.75),
      Paint()
        ..color = const Color(0xFFBFBFBF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _PaperPainter oldDelegate) =>
      oldDelegate.paper != paper;
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(
    this.strokes,
    this.pending,
    this.ink,
    this.width,
    this.highlight, {
    this.origin = Offset.zero,
  });
  final Offset origin;
  final List<JournalMap> strokes;
  final List<Offset> pending;
  final int ink;
  final double width;
  final bool highlight;
  void _draw(
    Canvas canvas,
    List<Offset> points,
    Color color,
    double width,
    bool highlight, {
    String? tool,
  }) {
    if (points.isEmpty) {
      return;
    }
    final paint = Paint()
      ..color = (highlight ? color.withValues(alpha: .35) : color)
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    if (tool == 'Marker') {
      paint.strokeCap = StrokeCap.square;
    }
    if (tool == 'Pencil') {
      paint.color = color.withValues(alpha: .71);
    }
    if (tool == 'Brush' && points.length > 1) {
      for (var i = 1; i < points.length; i++) {
        final speed = (points[i] - points[i - 1]).distance;
        paint.strokeWidth = width * (1.3 - speed / 24).clamp(.28, 1.25);
        canvas.drawLine(points[i - 1], points[i], paint);
      }
      return;
    }
    if (points.length == 1) {
      canvas.drawCircle(
        points.first,
        width / 2,
        paint..style = PaintingStyle.fill,
      );
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    for (final stroke in strokes) {
      final points = (stroke['points'] as List)
          .map(
            (p) => Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()),
          )
          .toList();
      _draw(
        canvas,
        points,
        _color(stroke, 'ink', 0xFF222222),
        _number(stroke, 'width', 4),
        stroke['highlight'] == true,
        tool: stroke['tool'],
      );
    }
    _draw(canvas, pending, Color(ink), width, highlight);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StrokePainter oldDelegate) => true;
}

class _ShapePainter extends CustomPainter {
  _ShapePainter(this.shape, this.color);
  final String shape;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final w = size.width, h = size.height;
    if (shape == 'Circle') {
      canvas.drawOval(Offset.zero & size, paint);
    } else if (shape == 'Line') {
      canvas.drawLine(
        Offset(0, h / 2),
        Offset(w, h / 2),
        paint
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      );
    } else if (shape == 'Triangle') {
      canvas.drawPath(
        Path()
          ..moveTo(w / 2, 0)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close(),
        paint,
      );
    } else if (shape == 'Star') {
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final angle = i * math.pi / 5 - math.pi / 2;
        final radius = i.isEven ? .48 : .20;
        final p = Offset(
          w / 2 + w * radius * math.cos(angle),
          h / 2 + h * radius * math.sin(angle),
        );
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(path..close(), paint);
    } else if (shape == 'Arrow') {
      canvas.drawPath(
        Path()
          ..moveTo(0, h * .35)
          ..lineTo(w * .65, h * .35)
          ..lineTo(w * .65, 0)
          ..lineTo(w, h * .5)
          ..lineTo(w * .65, h)
          ..lineTo(w * .65, h * .65)
          ..lineTo(0, h * .65)
          ..close(),
        paint,
      );
    } else {
      canvas.drawRect(Offset.zero & size, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ShapePainter oldDelegate) =>
      shape != oldDelegate.shape || color != oldDelegate.color;
}

String formatNoteLines(String text, String mode) {
  var index = 0;
  final prefix = RegExp(r'^(?:[-•] |\d+\. )');
  return text
      .split('\n')
      .map((line) {
        final plain = line.replaceFirst(prefix, '');
        index++;
        return switch (mode) {
          'number' => '$index. $plain',
          'dash' => '- $plain',
          'bullet' => '• $plain',
          _ => plain,
        };
      })
      .join('\n');
}

double _contrast(int paper, int ink) {
  final a = Color(paper).computeLuminance();
  final b = Color(ink).computeLuminance();
  return (math.max(a, b) + .05) / (math.min(a, b) + .05);
}

Color readableNoteInk(int paper, int? preferred) {
  if (preferred != null && _contrast(paper, preferred) >= 4.5) {
    return Color(preferred);
  }
  return _contrast(paper, 0xFF000000) >= 4.5 ? Colors.black : Colors.white;
}

Future<int?> quickJournalColor(
  BuildContext context,
  int initial, {
  required String title,
  int? paper,
}) async {
  const colors = [
    0xFF000000,
    0xFF172661,
    0xFF651A30,
    0xFF084432,
    0xFF452356,
    0xFF762F07,
    ...journalColors,
    0xFFB5DEFF,
    0xFFFFDEA6,
    0xFF30343A,
  ];
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: homeGlass,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: hdsInk,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (paper != null)
              const Text(
                'Readable colors for this note',
                style: TextStyle(color: hdsMuted),
              ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final value in colors)
                  if (paper == null || _contrast(paper, value) >= 4.5)
                    Semantics(
                      button: true,
                      selected: initial == value,
                      label: 'Color ${value.toRadixString(16).substring(2)}',
                      child: GestureDetector(
                        onTap: () => Navigator.pop(sheet, value),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Color(value),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: initial == value ? homeOrange : hdsMuted,
                              width: initial == value ? 3 : 1,
                            ),
                          ),
                          child: initial == value
                              ? Icon(
                                  Icons.check,
                                  color: readableNoteInk(value, null),
                                )
                              : null,
                        ),
                      ),
                    ),
              ],
            ),
            TextButton(
              onPressed: () async {
                final picked = await journalColorDialog(sheet, initial);
                if (!sheet.mounted || picked == null) {
                  return;
                }
                if (paper != null && _contrast(paper, picked) < 4.5) {
                  await showDialog<void>(
                    context: sheet,
                    builder: (c) => AlertDialog(
                      title: const Text('Low contrast'),
                      content: const Text(
                        'Choose a lighter or darker font color.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  );
                  return;
                }
                Navigator.pop(sheet, picked);
              },
              child: const Text(
                'Custom color',
                style: TextStyle(color: homeHighlight),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
