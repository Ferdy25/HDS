import 'package:flutter/services.dart'
    show
        MethodChannel,
        DefaultSpellCheckService,
        FilteringTextInputFormatter,
        PlatformException;

import 'dart:typed_data' show Uint8List;

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;

import '../../../core/sync/habit_sync_status.dart';
import 'journal_import.dart';
import 'dictation_io.dart' if (dart.library.js_interop) 'dictation_web.dart';

import 'package:flutter/gestures.dart'
    show DragStartBehavior, PointerScrollEvent, PointerDeviceKind;
import 'package:file_selector/file_selector.dart' show openFile, XTypeGroup;
import 'package:printing/printing.dart' show Printing;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/creative_repository.dart';
import 'notebook_setup.dart';
import 'journal_media.dart';
import 'note_canvas.dart';
import 'book_page_turn.dart';
import '../../home/presentation/widgets/hds_dark_theme.dart';

import 'dart:async';
import 'dart:ui' show ClipOp, PointMode;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/creative_document.dart';
import 'creative_view_model.dart';

part 'studio_ink.dart';
part 'graphite.dart';
part 'studio_tools.dart';
part 'studio_handwriting.dart';
part 'studio_page.dart';
part 'ink_masks.dart';
part 'studio_pdf.dart';
part 'studio_speech.dart';

const _selectionAccent = Color(0xffbc5400);
const _ink = Color(0xFF222222);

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

Future<int?> journalColorDialog(BuildContext context, int initial) =>
    quickJournalColor(context, initial, title: 'Color');

Future<String?> journalFontSheet(BuildContext context, Object? current) {
  final selected = journalFont(current);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: homeGlass,
    builder: (c) => Theme(
      data: hdsDarkTheme(c),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(c).height * .75,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'Font',
                  style: TextStyle(
                    color: hdsInk,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final f in bookFonts.entries)
                ListTile(
                  selected: selected == f.value,
                  selectedTileColor: hdsSelected,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  title: Text(
                    f.key,
                    style: TextStyle(
                      color: hdsInk,
                      fontFamily: f.value,
                      fontSize: 18,
                    ),
                  ),
                  subtitle: Text(
                    'Aa · The quick brown fox',
                    style: TextStyle(color: hdsMuted, fontFamily: f.value),
                  ),
                  trailing: selected == f.value
                      ? const Icon(Icons.check_circle, color: homeHighlight)
                      : null,
                  onTap: () => Navigator.pop(c, f.value),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<double?> journalSizeSheet(BuildContext context, double initial) {
  var value = initial.clamp(8.0, 160.0);
  return showModalBottomSheet<double>(
    context: context,
    backgroundColor: homeGlass,
    showDragHandle: true,
    builder: (c) => Theme(
      data: hdsDarkTheme(c),
      child: StatefulBuilder(
        builder: (c, update) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Font size · ${value.round()}',
                  style: const TextStyle(
                    color: hdsInk,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Slider(
                  min: 8,
                  max: 160,
                  divisions: 152,
                  value: value,
                  onChanged: (v) => update(() => value = v),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final n in [12, 16, 20, 24, 32, 48, 64, 96])
                      ChoiceChip(
                        label: Text('$n'),
                        selected: value.round() == n,
                        onSelected: (_) => update(() => value = n.toDouble()),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.pop(c, value),
                  child: const Text('Apply'),
                ),
              ],
            ),
          ),
        ),
      ),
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
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _pageKey = GlobalKey();
  final _canvasFrame = GlobalKey();
  Matrix4 _pageMatrix = Matrix4.identity();
  final _bodyFocus = FocusNode();
  final _bookArea = GlobalKey();
  late final _foldAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  Offset? _foldCorner, _foldFinger;
  double _dragStartX = 0, _dragTravel = 0;
  Size _foldSize = Size.zero;
  int? _foldTarget;
  bool _settlingFold = false;
  String? _lastElement;

  late int _page = widget.initialPage;
  String? _selected;
  String _mode = 'Object';
  final _nibCache = <String, _Nib>{};
  String _pen = 'Fountain Pen';
  String _lastNib = 'Fountain Pen';
  bool get _darkPaper {
    final page = _doc.pages[_pageIndex];
    return page['paper'] == 'Black paper' ||
        _color(
              page,
              'tint',
              page['cover'] == true ? _doc.color : 0xfffffcf6,
            ).computeLuminance() <
            .28;
  }

  _Nib _nibFor(String name) =>
      _nibCache.putIfAbsent(name, () => _Nib(name))..darkPaper = _darkPaper;
  _Nib get _nib => _nibFor(_pen);
  final _hand = _Handwriting();
  final _liveInk = _LiveInk();
  bool _fullCanvas = false;
  Alignment _compactAnchor = Alignment.topRight;
  final _recentInks = <int>[];
  void _refreshTools(VoidCallback update) => setState(update);
  BuildContext get _toolContext => context;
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
    _hand.reset();
    _liveInk.dispose();
    _title.dispose();
    _counter?.cancel();
    _inline?.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    _foldAnimation.dispose();
    _reader.dispose();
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

  Future<void> _persistNavigation() async {
    final cloud = ref.read(habitSyncStatusProvider)?.journals;
    if (cloud == null) return;
    if (await _vm.flush()) await cloud.afterNavigationChange();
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
    _body.text = _doc.body;
    _body.load(_doc.data);
  }

  void _editPage(void Function(JournalMap) edit, {bool preview = false}) {
    final index = _pageIndex;
    void apply(JournalMap data) {
      final page = (data['pages'] as List).cast<JournalMap>()[index];
      edit(page);
      if (!preview) {
        data['lastEditPage'] = page['id'];
        data['lastEditElement'] = _lastElement ?? _selected;
        _lastElement = null;
      }
    }

    if (preview) {
      _vm.preview(apply);
    } else {
      _vm.changePage(index, apply);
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
    if (preview && _start?['id'] == id) {
      final draft = JournalMap.of(_start!);
      edit(draft);
      setState(() => _moving = draft);
      return;
    }
    if (!preview) _lastElement = id;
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
    _lastElement = id;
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
        if (type == 'text' && _darkPaper) 'ink': 0xffffffff,
        ...extra,
      }),
    );
    setState(() {
      _selected = id;
      _mode = 'Object';
    });
  }

  bool _importing = false;
  bool _voiceOpen = false;
  bool _stopPdf = false, _choosingPdf = false;
  int? _pdfDone, _pdfTotal;

  void _addText(String type) {
    if (type == 'text') {
      setState(() {
        _mode = 'Type';
        _selected = _typing = null;
      });
      return;
    }
    _newElement(
      type,
      extra: type == 'sticky'
          ? {'radius': 3.0, 'w': 196.0, 'h': 196.0}
          : const {},
    );
    setState(() => _typing = _selected);
  }

  void _editText(String id) {
    final element = _element(id);
    if (element == null ||
        element['locked'] == true ||
        !['text', 'code', 'widget', 'sticky'].contains(element['type'])) {
      return;
    }
    setState(() {
      _controllerId = null;
      _typing = _selected = id;
      _mode = 'Object';
    });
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
    final result = await _studioSheet<String>(
      context,
      (c) => _ToolSheet(sticker ? 'Stickers' : 'Shapes', [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (final value in values)
              if (sticker)
                IconButton(
                  tooltip: value,
                  style: IconButton.styleFrom(
                    backgroundColor: hdsField,
                    minimumSize: const Size.square(62),
                  ),
                  onPressed: () => Navigator.pop(c, value),
                  icon: Text(value, style: const TextStyle(fontSize: 29)),
                )
              else
                _choice(
                  value,
                  false,
                  () => Navigator.pop(c, value),
                  width: 88,
                  icon: SizedBox(
                    width: 34,
                    height: 32,
                    child: CustomPaint(
                      painter: _ShapePainter(value, homeHighlight),
                    ),
                  ),
                ),
          ],
        ),
        if (!sticker) ...[
          const SizedBox(height: 14),
          _choice('Draw Shape', true, () => Navigator.pop(c, 'Draw Shape')),
        ],
      ]),
    );
    if (mounted && result == 'Draw Shape') {
      _switchTool('Shapes');
      await _openNib();
      return;
    }
    if (mounted && result != null) {
      _newElement(
        sticker ? 'sticker' : 'shape',
        content: result,
        extra: sticker ? const {} : {'fill': _nibFor('Shapes').ink},
      );
    }
  }

  Future<void> _style() async {
    final id = _selected;
    final element = _element(id);
    if (id == null || element == null || element['locked'] == true) {
      return;
    }
    final draft = copyJournalMap(element);
    final textBlock = const [
      'text',
      'sticky',
      'code',
      'widget',
    ].contains(element['type']);
    final editing = _typing == id && _controllerId == id;
    final selection = editing ? _inline?.selection : null;
    final range =
        selection != null && selection.isValid && !selection.isCollapsed;
    const fields = [
      'font',
      'fontSize',
      'bold',
      'italic',
      'underline',
      'strike',
      'ink',
      'spacing',
    ];
    if (range) {
      draft['highlight'] = (_inline!.active['markInk'] ?? 0) != 0;
      for (final key in fields) {
        final v = _inline!.active[key == 'fontSize' ? 'size' : key];
        if (v != null) draft[key] = v;
      }
    }
    final initial = JournalMap.of(draft);
    final result = await showModalBottomSheet<JournalMap>(
      context: context,
      backgroundColor: homeGlass,
      isScrollControlled: true,
      builder: (context) => Theme(
        data: hdsDarkTheme(context),
        child: Material(
          type: MaterialType.transparency,
          textStyle: const TextStyle(color: hdsInk, fontSize: 15),
          child: StatefulBuilder(
            builder: (context, setLocal) => SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Element style',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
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
                        value: journalFont(draft['font']),
                        items: bookFonts.entries
                            .map(
                              (name) => DropdownMenuItem(
                                value: name.value,
                                child: Text(
                                  name.key,
                                  style: TextStyle(fontFamily: name.value),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setLocal(() => draft['font'] = v),
                      ),
                      Text(
                        'Font size: ${_number(draft, "fontSize", 23).round()}',
                      ),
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
                        value: _number(
                          draft,
                          'spacing',
                          0,
                        ).clamp(0, 8).toDouble(),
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
                        onChanged: (v) =>
                            setLocal(() => draft['lineHeight'] = v),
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
                            .map(
                              (v) => DropdownMenuItem(value: v, child: Text(v)),
                            )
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
                    if (draft['type'] == 'image' ||
                        draft['type'] == 'video') ...[
                      SizedBox(
                        height: math.min(
                          220,
                          MediaQuery.sizeOf(context).height * .32,
                        ),
                        child: Center(
                          child: AspectRatio(
                            aspectRatio:
                                _number(draft, 'w', 260) /
                                _number(draft, 'h', 180),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(color: homeHighlight),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(1),
                                child: elementFace(_doc.id, draft),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SwitchListTile(
                        title: Text(
                          draft['type'] == 'image'
                              ? 'Fit entire image'
                              : 'Fit entire video',
                        ),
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
                    if (draft['type'] == 'shape' && draft['text'] != 'Line')
                      SwitchListTile(
                        title: const Text('Fill shape'),
                        value: draft['solid'] != false,
                        onChanged: (v) => setLocal(() => draft['solid'] = v),
                      ),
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
                                      for (final key in [
                                        'tl',
                                        'tr',
                                        'bl',
                                        'br',
                                      ]) {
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
        ),
      ),
    );
    if (mounted && result != null) {
      if (_element(id) == null || _selected != id) return;
      if (!textBlock) {
        _editElement(id, (e) => e.addAll(result));
        return;
      }
      final ctrl = editing
          ? _inline!
          : RunController(element['text'] ?? '', element);
      if (range) {
        ctrl.selection = selection;
        if (initial['highlight'] != result['highlight'] ||
            (result['highlight'] == true &&
                initial['fill'] != result['fill'])) {
          ctrl.formatBlock(
            'markInk',
            result['highlight'] == true ? (result['fill'] ?? 0xffffe12c) : 0,
          );
        }
      }
      for (final key in fields) {
        if (initial[key] == result[key]) continue;
        ctrl.formatBlock(key == 'fontSize' ? 'size' : key, result[key]);
      }
      _editElement(id, (e) {
        for (final key in result.keys) {
          if (initial[key] != result[key] &&
              (!range ||
                  (!fields.contains(key) &&
                      key != 'highlight' &&
                      key != 'fill'))) {
            e[key] = result[key];
          }
        }
        e['runs'] = ctrl.runs;
        _measureText(e, ctrl);
      });
      if (!editing) ctrl.dispose();
    }
  }

  Offset _toPage(Offset global) {
    final box = _pageKey.currentContext?.findRenderObject() as RenderBox?;
    return _world(box?.globalToLocal(global) ?? global);
  }

  JournalMap? _moving;
  double _pageScale = 1;
  void _startGesture(String id, Offset global) {
    if (_pinching) return;
    final element = _element(id);
    if (element == null || element['locked'] == true) {
      return;
    }
    setState(() {
      _selected = id;
    });
    _start = copyJournalMap(element);
    _focal = _toPage(global);
    _moving = null;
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
      final center = Offset(x + w / 2, y + h / 2);
      final before = focal - center, after = _toPage(global) - center;
      factor = after.distance / math.max(1.0, before.distance);
      turn = after.direction - before.direction;
      if (turn.abs() < .08) turn = 0;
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
    final pw = _sizeOf(page).width;
    final ph = _sizeOf(page).height;
    _editElement(id, (e) {
      e['w'] = nw;
      if (factor != 1) {
        e['autoWidth'] = false;
        if (start['runs'] != null) {
          e['runs'] = [
            for (final r in readRuns(start['runs']))
              {
                ...r,
                'style': {
                  ...r['style'] as Map,
                  if (r['style']['size'] != null)
                    'size': (r['style']['size'] * factor).clamp(7, 240),
                },
              },
          ];
        }
      }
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
      final changed = _moving;
      _moving = null;
      if (changed != null && mounted) {
        setState(() => _typing = null);
        _editElement(changed['id'], (e) => e.addAll(changed));
      }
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
    setState(() => _selected = _typing = null);
  }

  late PageController _reader = _controller(widget.initialPage);
  bool _scrollByHand = false;
  PageController _controller(int index) =>
      PageController(initialPage: index, keepPage: false);
  void _replaceReader() {
    final previous = _reader;
    _scrollByHand = false;
    _reader = _controller(_pageIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      previous.dispose();
    });
  }

  // The listener observes both pointers even when the first lands on a handle,
  // a drawing layer or a book corner with its own gesture recognizer.
  final _contacts = <int, Offset>{};
  bool _pinching = false;
  double _initialSpan = 1;
  Offset _pageOffset = Offset.zero;
  Offset get _midpoint => (_contacts.values.first + _contacts.values.last) / 2;
  double get _span => (_contacts.values.first - _contacts.values.last).distance;
  Offset _canvasPosition(PointerEvent e) {
    final box = _canvasFrame.currentContext?.findRenderObject() as RenderBox?;
    return box != null && box.hasSize
        ? box.globalToLocal(e.position)
        : e.localPosition;
  }

  void _trackDown(PointerDownEvent e) {
    _contacts[e.pointer] = _canvasPosition(e);
    if (_contacts.length != 2 || _settlingFold) return;
    _beginPinch();
  }

  void _beginPinch() {
    _initialSpan = math.max(1.0, _span);
    _beforeZoom = _zoom;
    _anchor = _infinite
        ? _midpoint / _zoom - _origin
        : (_midpoint - _pageOffset) / _zoom;
    setState(() {
      _pinching = true;
      _liveInk.clear();
      if (_hand.ids.isNotEmpty) _scheduleWord();
      _moving = null;
      _start = null;
      _focal = null;
      _foldCorner = _foldFinger = null;
      _foldTarget = null;
    });
  }

  void _trackUp(PointerEvent e) {
    _contacts.remove(e.pointer);
    if (!_pinching) return;
    if (_contacts.length == 2) _beginPinch();
    if (_contacts.isEmpty) {
      scheduleMicrotask(() {
        if (mounted && _contacts.isEmpty) setState(() => _pinching = false);
      });
    }
  }

  void _placePage(Offset next, Size area) {
    double limit(double value, double extent) {
      if (_mode == 'Pan') {
        final margin = math.min(120.0, extent * .22);
        final slack = extent * (1 - _zoom);
        return value.clamp(
          math.min(slack, 0.0) - margin,
          math.max(slack, 0.0) + margin,
        );
      }
      if (_zoom <= 1) return extent * (1 - _zoom) / 2;
      return value.clamp(extent * (1 - _zoom), 0.0);
    }

    _pageOffset = Offset(
      limit(next.dx, area.width),
      limit(next.dy, area.height),
    );
    _pageMatrix = Matrix4.identity()
      ..translateByDouble(_pageOffset.dx, _pageOffset.dy, 0, 1)
      ..scaleByDouble(_zoom, _zoom, 1, 1);
  }

  void _trackMove(PointerMoveEvent e) {
    final box = _canvasFrame.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final area = box.size;
    if (!_contacts.containsKey(e.pointer)) return;
    _contacts[e.pointer] = _canvasPosition(e);
    if (!_pinching || _contacts.length != 2) return;
    setState(() {
      _zoom = (_beforeZoom * _span / _initialSpan).clamp(
        _infinite ? .1 : .5,
        _infinite ? 10.0 : 6.0,
      );
      if (_infinite) {
        _origin = _midpoint / _zoom - _anchor;
      } else {
        if ((_zoom - 1).abs() < .035) _zoom = 1;
        _placePage(_midpoint - _anchor * _zoom, area);
      }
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
    _pageOffset = Offset.zero;
    _pageMatrix = Matrix4.identity();
    _zoom = 1;
    _origin = Offset.zero;
  }

  void _historyStep({required bool forward}) {
    final index = _pageIndex;
    final page = _doc.pages[index];
    final layout = _book;
    _hand.reset();
    _liveInk.clear();
    if (forward) {
      _vm.redo();
    } else {
      _vm.undo();
    }
    setState(() {
      _start = _moving = null;
      _focal = null;
      _controllerId = null;
      _typing = _selected = null;
      final pages = _doc.pages;
      final found = pages[index.clamp(0, pages.length - 1)]['id'] == page['id']
          ? index.clamp(0, pages.length - 1)
          : pages.indexWhere((p) => p['id'] == page['id']);
      _page = found < 0 ? index.clamp(0, pages.length - 1) : found;
      if (found < 0 || (page['infinite'] == true) != _infinite) {
        _resetView();
      }
      if (_page != index || layout != _book || found < 0) _replaceReader();
    });
  }

  void _activate(int i) {
    if (i == _page) return;
    _hand.reset();
    setState(() {
      _page = i;
      _typing = null;
      _liveInk.clear();
      _selected = null;
      _resetView();
    });
  }

  void _switchPage(int index) {
    final target = index.clamp(0, _doc.pages.length - 1).toInt();
    if (_settlingFold || target == _pageIndex) return;
    if (_book && !_infinite) {
      if ((target - _pageIndex).abs() == 1 && !_foldSize.isEmpty) {
        final forward = target > _pageIndex;
        setState(() {
          _foldTarget = target;
          _foldCorner = Offset(forward ? _foldSize.width : 0, _foldSize.height);
          _foldFinger = _foldCorner! + Offset(forward ? -2 : 2, -1);
          _selected = _typing = null;
        });
        unawaited(_finishFold(true));
        return;
      }
      if (_reader.hasClients) _reader.jumpToPage(target);
      _activate(target);
      return;
    }
    if (_reader.hasClients) {
      _reader
          .animateToPage(
            target,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeInOutCubic,
          )
          .then((_) {
            if (mounted && _reader.hasClients) {
              _activate((_reader.page ?? target.toDouble()).round());
            }
          });
    } else {
      _activate(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _reader.hasClients) _reader.jumpToPage(target);
      });
    }
  }

  void _backToEdit() {
    final id = _doc.data['lastEditPage'];
    final index = _doc.pages.indexWhere((p) => p['id'] == id);
    if (index < 0) {
      _message('No saved edit location yet.');
      return;
    }
    final element = _objects(
      _doc.pages[index],
      'elements',
    ).where((e) => e['id'] == _doc.data['lastEditElement']).firstOrNull;
    _switchPage(index);
    if (element != null) unawaited(_focusResult(index, element));
  }

  Future<void> _finishFold(bool commit) async {
    final start = _foldFinger, corner = _foldCorner, target = _foldTarget;
    if (start == null || corner == null || target == null || _settlingFold) {
      return;
    }
    _settlingFold = true;
    final end = commit
        ? Offset(
            corner.dx == 0 ? _foldSize.width * 2.25 : -_foldSize.width * 1.25,
            corner.dy,
          )
        : corner + Offset(corner.dx == 0 ? .01 : -.01, 0);
    void tick() {
      if (mounted) {
        setState(
          () => _foldFinger = Offset.lerp(
            start,
            end,
            Curves.easeOutCubic.transform(_foldAnimation.value),
          ),
        );
      }
    }

    _foldAnimation.addListener(tick);
    try {
      await _foldAnimation.forward(from: 0).orCancel;
      if (!mounted) return;
      if (commit) {
        if (_reader.hasClients) _reader.jumpToPage(target);
        _activate(target);
      }
    } on TickerCanceled {
      // Editor closed mid-gesture.
    } finally {
      _foldAnimation.removeListener(tick);
      if (mounted) {
        setState(() {
          _foldFinger = _foldCorner = null;
          _foldTarget = null;
          _settlingFold = false;
        });
      }
    }
  }

  Widget _bookOverlay(CreativeDocument doc, int index) => LayoutBuilder(
    builder: (c, box) {
      final page = doc.pages[index];
      final size = sheetSize(page);
      final fit = math.min(
        box.maxWidth / size.width,
        math.max(0.0, box.maxHeight - 10) / size.height,
      );
      _foldSize = page['size'] == 'Device'
          ? box.biggest
          : Size(size.width * fit, size.height * fit);
      if (_foldSize.isEmpty) return const SizedBox.shrink();
      final corner = _foldCorner, finger = _foldFinger, target = _foldTarget;
      final fold = corner != null && finger != null
          ? PaperFold(_foldSize, corner, finger)
          : null;
      Widget edge(bool forward, bool bottom) => Positioned(
        key: ValueKey('edge-$forward-$bottom'),
        top: bottom ? null : 0,
        bottom: bottom ? 0 : null,
        right: forward ? 0 : null,
        left: forward ? null : 0,
        width: math.min(48, _foldSize.width / 4),
        height: _foldSize.height / 2,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: (d) {
            _dragStartX = d.globalPosition.dx;
            _dragTravel = 0;
            if (_pinching || _settlingFold) return;
            setState(() {
              _foldTarget = forward ? index + 1 : index - 1;
              _foldCorner = Offset(
                forward ? _foldSize.width : 0,
                bottom ? _foldSize.height : 0,
              );
              _foldFinger = _foldCorner! + Offset(forward ? -2 : 2, 0);
            });
          },
          onHorizontalDragUpdate: (d) {
            if (_settlingFold || _foldTarget == null) return;
            final render =
                _bookArea.currentContext?.findRenderObject() as RenderBox?;
            if (render == null) return;
            _dragTravel =
                (d.globalPosition.dx - _dragStartX) * (forward ? -1 : 1);
            final p = render.globalToLocal(d.globalPosition);
            setState(
              () => _foldFinger = Offset(
                p.dx.clamp(-_foldSize.width * 1.2, _foldSize.width * 2.2),
                p.dy.clamp(0.0, _foldSize.height),
              ),
            );
          },
          onHorizontalDragEnd: (d) {
            if (_pinching || _foldTarget == null) return;
            final travel = _dragTravel;
            final speed = d.velocity.pixelsPerSecond.dx * (forward ? -1 : 1);
            unawaited(
              _finishFold(
                travel >= (_foldSize.width * .18).clamp(42.0, 100.0) ||
                    (travel > 24 && speed > 300),
              ),
            );
          },
          onHorizontalDragCancel: () => unawaited(_finishFold(false)),
        ),
      );
      return Center(
        child: SizedBox.fromSize(
          key: _bookArea,
          size: _foldSize,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              if (fold != null && target != null) ...[
                Positioned.fill(
                  child: IgnorePointer(
                    child: PagePreview(doc, doc.pages[target], live: true),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: ClipPath(
                      clipper: FoldFrontClip(fold),
                      child: PagePreview(doc, page, live: true),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: FoldBackPainter(
                        fold,
                        Color(page['tint'] as int? ?? 0xfffaf7ef),
                      ),
                    ),
                  ),
                ),
              ],
              if (!_settlingFold &&
                  (_mode == 'Object' || _mode == 'Type') &&
                  _selected == null &&
                  _typing == null &&
                  !_pinching &&
                  _zoom == 1)
                for (final bottom in [false, true]) ...[
                  if (index > 0) edge(false, bottom),
                  if (index + 1 < doc.pages.length) edge(true, bottom),
                ],
            ],
          ),
        ),
      );
    },
  );

  Future<void> _newPage() async {
    final config = await Navigator.push<BookSetup>(
      context,
      MaterialPageRoute(
        builder: (c) => Theme(
          data: hdsDarkTheme(c),
          child: NotebookSetup(
            pageOnly: true,
            initialLayout: _book ? 'Book' : 'Vertical',
          ),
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
    unawaited(_persistNavigation());
  }

  Future<void> _pages({bool search = false}) async {
    var query = '';
    final pages = _doc.pages;
    final texts = pages.map(pageText).toList(growable: false);
    final normalized = texts
        .map((v) => v.toLowerCase())
        .toList(growable: false);
    final theme = hdsDarkTheme(context);
    Widget content(BuildContext c) => Theme(
      data: theme,
      child: Material(
        color: homeGlass,
        child: SafeArea(
          child: StatefulBuilder(
            builder: (context, update) {
              final matches = [
                for (var i = 0; i < pages.length; i++)
                  if (normalized[i].contains(query)) i,
              ];
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                    child: Row(
                      children: [
                        Expanded(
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
                        IconButton(
                          tooltip: 'Close search',
                          onPressed: () => Navigator.pop(c),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: matches.isEmpty
                        ? const Center(child: Text('No matching pages'))
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (_, j) {
                              final i = matches[j], page = pages[i];
                              return ListTile(
                                selected: i == _pageIndex,
                                selectedTileColor: hdsSelected,
                                selectedColor: homeHighlight,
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
                                  texts[i]
                                      .split('\n')
                                      .firstWhere(
                                        (s) => s.toLowerCase().contains(query),
                                        orElse: () => '',
                                      ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => Navigator.pop(c, i),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    final choice = MediaQuery.sizeOf(context).width >= 760
        ? await showDialog<int>(
            context: context,
            builder: (c) => Dialog(
              backgroundColor: homeGlass,
              alignment: Alignment.centerLeft,
              clipBehavior: Clip.antiAlias,
              insetPadding: const EdgeInsets.all(18),
              child: SizedBox(width: 350, child: content(c)),
            ),
          )
        : await showModalBottomSheet<int>(
            context: context,
            isScrollControlled: true,
            backgroundColor: homeGlass,
            showDragHandle: true,
            builder: (c) => Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(c).bottom,
              ),
              child: SizedBox(
                height: MediaQuery.sizeOf(c).height * .67,
                child: content(c),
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
    final reader = NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth != 0 || _book) return false;
        if (n is ScrollStartNotification) {
          _scrollByHand = n.dragDetails != null;
        } else if (n is UserScrollNotification &&
            _typing == null &&
            _mode == 'Object') {
          // Wheel and trackpad scrolling may start without drag details.
          _scrollByHand = true;
        }
        if (n is ScrollEndNotification && _scrollByHand && _reader.hasClients) {
          _scrollByHand = false;
          if (!_pinching && _typing == null) {
            _activate((_reader.page ?? index.toDouble()).round());
          }
        }
        return false;
      },
      child: PageView.builder(
        key: ObjectKey(_reader),
        controller: _reader,
        pageSnapping: true,
        scrollDirection: _book ? Axis.horizontal : Axis.vertical,
        physics:
            !_book &&
                !_infinite &&
                !_pinching &&
                _zoom == 1 &&
                _mode == 'Object' &&
                _selected == null &&
                _typing == null
            ? const DeliberatePagePhysics()
            : const NeverScrollableScrollPhysics(),
        itemCount: doc.pages.length,
        itemBuilder: (c, i) => Padding(
          padding: EdgeInsets.symmetric(
            vertical:
                _infinite || _fullCanvas || doc.pages[i]['size'] == 'Device'
                ? 0
                : 5,
          ),
          child: i == index
              ? _canvas(doc.pages[i])
              : GestureDetector(
                  onTap: () => _switchPage(i),
                  child: PagePreview(doc, doc.pages[i], live: true),
                ),
        ),
      ),
    );
    return Listener(
      key: const ValueKey('journal-viewport'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: _trackDown,
      onPointerUp: _trackUp,
      onPointerCancel: _trackUp,
      onPointerMove: _trackMove,
      onPointerSignal: (e) {
        if (_infinite || _mode != 'Pan' || e is! PointerScrollEvent) return;
        final box =
            _canvasFrame.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) return;
        final at = _canvasPosition(e);
        final anchor = (at - _pageOffset) / _zoom;
        setState(() {
          _zoom = (_zoom * math.exp(-e.scrollDelta.dy * .002)).clamp(.5, 6.0);
          _placePage(at - anchor * _zoom, box.size);
        });
      },
      child: !_book || _infinite
          ? reader
          : Stack(
              fit: StackFit.expand,
              children: [reader, _bookOverlay(doc, index)],
            ),
    );
  }

  Widget _canvas(JournalMap page) {
    return LayoutBuilder(
      key: _canvasFrame,
      builder: (c, box) {
        final device = page['size'] == 'Device' && !_infinite;
        final typing = _element(_typing);
        final keyboard =
            device && typing != null && MediaQuery.viewInsetsOf(c).bottom > 0;
        if (!keyboard || _deviceArea.width != box.maxWidth) {
          _deviceArea = box.biggest;
        }
        final size = _surface = _deviceSheet(page, _deviceArea);
        _writingShift = 0;
        if (_infinite) {
          final view = Size(box.maxWidth / _zoom, box.maxHeight / _zoom);
          _pageScale = _zoom;
          _view = view;
          return Listener(
            onPointerSignal: (ev) {
              if (ev is PointerScrollEvent) {
                final anchor = ev.localPosition / _zoom - _origin;
                setState(() {
                  _zoom = (_zoom * math.exp(-ev.scrollDelta.dy * .002)).clamp(
                    .1,
                    10.0,
                  );
                  _origin = ev.localPosition / _zoom - anchor;
                });
              }
            },
            child: ClipRect(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: _mode == 'Draw' || _pinching
                    ? null
                    : (d) {
                        if (_pinching || d.pointerCount > 1) return;
                        _beforeZoom = _zoom;
                        _anchor = d.localFocalPoint / _zoom - _origin;
                      },
                onScaleUpdate: _mode == 'Draw' || _pinching
                    ? null
                    : (d) => setState(() {
                        if (_pinching || d.pointerCount > 1) return;
                        _zoom = (_beforeZoom * d.scale).clamp(.1, 10.0);
                        _origin = d.localFocalPoint / _zoom - _anchor;
                      }),
                child: FittedBox(
                  fit: BoxFit.fill,
                  child: SizedBox.fromSize(size: view, child: _scene(page)),
                ),
              ),
            ),
          );
        }
        final fit = math.min(
          box.maxWidth / size.width,
          _deviceArea.height / size.height,
        );
        _placePage(_pageOffset, box.biggest);
        _pageScale = fit * _zoom;
        if (keyboard) {
          final bottom =
              (_number(typing, 'y', 0) + _number(typing, 'h', 48)) *
                  _pageScale +
              _pageOffset.dy;
          _writingShift = (bottom + 68 - box.maxHeight).clamp(
            0.0,
            math.max(0.0, _deviceArea.height - box.maxHeight + 68),
          );
        }
        final sheet = OverflowBox(
          alignment: Alignment.topCenter,
          minWidth: _deviceArea.width,
          maxWidth: _deviceArea.width,
          minHeight: _deviceArea.height,
          maxHeight: _deviceArea.height,
          child: Center(
            child: SizedBox(
              width: size.width * fit,
              height: size.height * fit,
              child: FittedBox(
                child: SizedBox.fromSize(size: size, child: _scene(page)),
              ),
            ),
          ),
        );
        return ClipRect(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: _mode == 'Pan' || (_zoom > 1 && _mode == 'Object')
                ? (d) {
                    if (!_pinching) {
                      setState(
                        () => _placePage(_pageOffset + d.delta, box.biggest),
                      );
                    }
                  }
                : null,
            child: Transform(
              transform: Matrix4.translationValues(0, -_writingShift, 0)
                ..multiply(_pageMatrix),
              child: RepaintBoundary(child: sheet),
            ),
          ),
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
              if (_pinching) return;
              if (_mode == 'Type') {
                final size = _infinite ? _view : _sizeOf(page);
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
                  extra: _textPreset(_world(start)),
                );
                setState(() => _typing = _selected);
              } else {
                setState(() => _selected = _typing = null);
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
                    if (e['id'] != _selected) _objectWidget(e),
                if (_selected != null && _element(_selected) != null)
                  _objectWidget(_moving ?? _element(_selected)!),
              ],
            ),
          ),
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                key: const ValueKey('journal-ink'),
                painter: _StrokePainter(
                  _objects(
                    page,
                    'strokes',
                  ).where((v) => !_seeTape || v['tool'] != 'Tape').toList(),
                  origin: origin,
                  eraser: _mode == 'Draw' && _pen == 'Eraser' ? _liveInk : null,
                ),
              ),
            ),
          ),
          if (_mode == 'Draw')
            Listener(
              key: const ValueKey('ink-input'),
              behavior: HitTestBehavior.opaque,
              onPointerDown: (event) {
                if (_pinching ||
                    _liveInk.pointer != null ||
                    _contacts.isNotEmpty ||
                    event.buttons != 1) {
                  return;
                }
                if (_pen == 'Tape' && _seeTape) {
                  setState(() => _seeTape = false);
                }
                if (_pen == 'Handwriting') {
                  if (_hand.failed) _hand.reset();
                  _hand.choices.clear();
                  _hand.pause?.cancel();
                  _hand.generation++;
                }
                _liveInk.pointer = event.pointer;
                _liveInk.pageId = page['id'] as String?;
                _liveInk.style = _nib.style();
                _liveInk.straight = _pen == 'Shapes' || _nib.straight;
                _sampleInk(event, page);
              },
              onPointerMove: (event) => _sampleInk(event, page),
              onPointerUp: (event) {
                if (event.pointer != _liveInk.pointer) return;
                if (event.kind != PointerDeviceKind.stylus) {
                  _sampleInk(event, page);
                }
                _finishStroke();
              },
              onPointerCancel: (e) {
                if (e.pointer == _liveInk.pointer) {
                  _liveInk.clear();
                  if (_pen == 'Handwriting' && _hand.ids.isNotEmpty) {
                    _scheduleWord();
                  }
                }
              },
              child: RepaintBoundary(
                child: CustomPaint(painter: _LivePainter(_liveInk, origin)),
              ),
            ),
          if (_ruler && _mode == 'Draw') _straightedge(),
        ],
      ),
    );
  }

  void _sampleInk(PointerEvent e, JournalMap page) {
    if (_pinching ||
        e.pointer != _liveInk.pointer ||
        _liveInk.pageId != page['id']) {
      return;
    }
    final pos = _ruler && _guide.center != null && _pen != 'Eraser'
        ? _guide.project(e.localPosition, _liveInk.points.isEmpty)
        : e.localPosition;
    _liveInk.add(_world(pos), e, _objects(page, 'strokes'), _seeTape);
  }

  Future<void> _insertMedia() async {
    if (_importing) return;
    setState(() => _importing = true);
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
        final (bytes, mime) = await prepareImport(file, video: video);
        if (!mounted || _closing) return;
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
            'mime': mime,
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
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Offset get _drop {
    if (_infinite) {
      return _view.center(Offset.zero) - _origin - const Offset(105, 58);
    }
    final box = _canvasFrame.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize && _zoom > 1) {
      final center = _toPage(box.localToGlobal(box.size.center(Offset.zero)));
      final size = _sizeOf(_doc.pages[_pageIndex]);
      return Offset(
        (center.dx - 100).clamp(0.0, size.width - 200),
        (center.dy - 72).clamp(0.0, size.height - 150),
      );
    }
    return const Offset(48, 64);
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _play(JournalMap e, {bool trim = false}) async {
    final repo = ref.read(creativeRepositoryProvider);
    final owner = _doc.id;
    final result = await Navigator.push<(int, int)>(
      context,
      MaterialPageRoute(
        builder: (_) => JournalVideo(
          repo,
          owner,
          e['asset'],
          e['mime'] ?? 'video/mp4',
          from: e['clipIn'] ?? 0,
          to: e['clipOut'],
          trim: trim,
          crop: _number(e, 'crop', 1),
          ax: _number(e, 'ax', 0),
          ay: _number(e, 'ay', 0),
          frameRatio: e['crop'] != null || e['contain'] == false
              ? _number(e, 'w', 260) / _number(e, 'h', 180)
              : null,
          contain: e['contain'] != false,
        ),
      ),
    );
    if (!mounted || !trim || result == null || _closing) return;
    _editElement(e['id'], (item) {
      item['clipIn'] = result.$1;
      item['clipOut'] = result.$2;
    });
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
        'runs': [
          for (final r in readRuns(item.data['runs']))
            {
              ...r,
              'a': r['a'] + text.indexOf(item.body),
              'b': r['b'] + text.indexOf(item.body),
            },
        ],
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

  void _stretch(String id, bool horizontal, DragUpdateDetails d, bool reverse) {
    final start = _start;
    if (start == null || _focal == null) {
      return;
    }
    final a = _number(start, 'rotation', 0);
    final delta = _toPage(d.globalPosition) - _focal!;
    final v =
        (horizontal
            ? Offset(math.cos(a), math.sin(a))
            : Offset(-math.sin(a), math.cos(a))) *
        (reverse ? -1.0 : 1.0);
    final key = horizontal ? 'w' : 'h';
    final old = _number(start, key, 100);
    final length = math.max(32.0, old + delta.dx * v.dx + delta.dy * v.dy);
    final center = v * ((length - old) / 2);
    _editElement(id, (e) {
      e[key] = length;
      e['autoWidth'] = false;
      e['x'] =
          _number(start, 'x', 0) +
          center.dx -
          (horizontal ? (length - old) / 2 : 0);
      e['y'] =
          _number(start, 'y', 0) +
          center.dy -
          (horizontal ? 0 : (length - old) / 2);
    }, preview: true);
  }

  Future<void> _transform(JournalMap e) async {
    final id = e['id'] as String;
    final a = _number(e, 'rotation', 0);
    var angle = (((a * 180 / math.pi) + 180) % 360) - 180, factor = 1.0;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: const Color(0xff222328),
      builder: (c) => StatefulBuilder(
        builder: (c, update) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 88,
                  child: Center(
                    child: Transform.rotate(
                      angle: angle * math.pi / 180,
                      child: Transform.scale(
                        scale: math.sqrt(factor),
                        child: Container(
                          width: 58,
                          height: 38,
                          decoration: BoxDecoration(
                            color: const Color(0xffffae53),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Icon(
                            Icons.arrow_upward,
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Text(
                  'Rotation   ${angle.round()}°',
                  style: const TextStyle(color: Colors.white),
                ),
                Slider(
                  min: -180,
                  max: 180,
                  divisions: 360,
                  value: angle,
                  onChanged: (v) => update(() => angle = v),
                ),
                Text(
                  'Scale   ${(factor * 100).round()}%',
                  style: const TextStyle(color: Colors.white),
                ),
                Slider(
                  min: .25,
                  max: 3,
                  divisions: 55,
                  value: factor,
                  onChanged: (v) => update(() => factor = v),
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => update(() {
                        angle = 0;
                        factor = 1;
                      }),
                      child: const Text('Reset angle'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Apply'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || applied != true || _pageKey.currentContext == null) return;
    _startGesture(id, Offset.zero);
    _updateGesture(id, Offset.zero, factor, angle * math.pi / 180 - a);
    _endGesture();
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
              if (_doc.pages[_pageIndex]['size'] != 'Device')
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
          if (page['size'] == 'PDF') {
            final size = sheetSize(page);
            for (final e in _objects(page, 'elements')) {
              if (e['pdfPage'] != null && e['locked'] == true) {
                e['w'] = size.width;
                e['h'] = size.height;
              }
            }
          }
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
                      subtitle: revision['recovered'] == true
                          ? const Text('Recovered during sync')
                          : null,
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

  void _finishStroke() {
    try {
      if (_pinching ||
          _liveInk.points.isEmpty ||
          _doc.pages[_pageIndex]['id'] != _liveInk.pageId ||
          _pen == 'Laser Pointer') {
        return;
      }
      if (_pen == 'Eraser') {
        final radius = _nib.width / 2;
        if (_nib.eraseMode == 'Object') {
          final ids = _objects(_doc.pages[_pageIndex], 'elements')
              .where((obj) => _touchesObject(obj, _liveInk.points, radius))
              .map((obj) => obj['id'])
              .toSet();
          if (ids.isNotEmpty) {
            _editPage(
              (page) => _objects(
                page,
                'elements',
              ).removeWhere((obj) => ids.contains(obj['id'])),
            );
          }
        } else if (_liveInk.erased.isNotEmpty) {
          _editPage((page) {
            final strokes = _objects(page, 'strokes');
            if (_nib.eraseMode == 'Stroke') {
              strokes.removeWhere((s) => _liveInk.erased.contains(s['id']));
            } else {
              for (final s in strokes) {
                if (_liveInk.erased.contains(s['id'])) {
                  final extra = _nearbyCuts(s, _liveInk.points, radius);
                  if (extra.isNotEmpty) {
                    s['cuts'] = [...?s['cuts'] as List?, ...extra];
                  }
                }
              }
            }
          });
        }
        return;
      }
      if (_pen == 'Shapes') {
        final shape = _shapeFrame(_liveInk.points, _liveInk.style);
        _newElement(
          'shape',
          content: _nib.shape,
          at: shape.rect.topLeft,
          extra: {
            'fill': _nib.ink,
            'solid': _nib.filled,
            'strokeWidth': _nib.width,
            'w': shape.rect.width,
            'h': shape.rect.height,
            'rotation': shape.rotation,
            'radius': 0.0,
          },
        );
        return;
      }
      final stroke = _liveInk.finish();
      _editPage((page) => _objects(page, 'strokes').add(stroke));
      if (_pen == 'Handwriting') _queueWord(stroke);
    } finally {
      _liveInk.clear();
    }
  }

  Widget _tool(
    String label,
    IconData icon,
    VoidCallback? action, {
    bool selected = false,
  }) {
    final ink = selected
        ? homeBackground
        : action == null
        ? hdsMuted
        : hdsInk;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Semantics(
        selected: selected,
        button: true,
        child: Tooltip(
          message: label,
          child: Material(
            color: selected ? homeHighlight : homeGlass,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: action,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                constraints: const BoxConstraints(
                  minWidth: 48,
                  minHeight: 48,
                  maxWidth: 72,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: ink, size: 21),
                    if (_mode != 'Draw' || selected)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: TextStyle(
                            color: ink,
                            fontSize: 10,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _strip(List<Widget> children, {bool navigation = false}) {
    final controls = <Widget>[
      if (!navigation && children.isEmpty) ...[
        _tool(
          'Object',
          Icons.highlight_alt,
          () => _switchTool('Object'),
          selected: _mode == 'Object',
        ),
        _tool(
          'Type',
          Icons.text_fields,
          () => _switchTool('Type'),
          selected: _mode == 'Type',
        ),
        if (_mode != 'Draw')
          _tool('Draw', Icons.draw_outlined, () => _switchTool('Draw')),
        _tool(
          'Zoom / Pan',
          Icons.pan_tool_outlined,
          () => _switchTool('Pan'),
          selected: _mode == 'Pan',
        ),
      ],
      ...children,
    ];
    final strip = _StudioStrip(
      key: ValueKey(
        navigation ? 'journal-navigation' : 'tools-$_mode-$_selected',
      ),
      controls: controls,
      cellWidth: navigation ? null : 52,
    );
    if (navigation) return strip;
    return Material(
      key: const ValueKey('journal-toolbar'),
      color: homeGlass,
      child: Row(
        children: [
          Expanded(child: Center(child: strip)),
          IconButton(
            tooltip: 'Tools',
            onPressed: _moreTools,
            icon: const Icon(Icons.expand_circle_down_outlined, color: hdsInk),
          ),
        ],
      ),
    );
  }

  void _switchTool(String v) {
    _hand.reset();
    if (v == 'Draw' && _pen == 'Handwriting') v = _lastNib;
    setState(() {
      _selected = _typing = null;
      _liveInk.clear();
      if (['Object', 'Type', 'Pan', 'Draw'].contains(v)) {
        _mode = v;
        return;
      }
      _mode = 'Draw';
      _pen = v;
      if (_nibs.contains(v)) _lastNib = v;
      if (v == 'Tape') _seeTape = false;
    });
  }

  bool _ruler = false;
  final _guide = _Guide();
  Size _surface = Size.zero, _deviceArea = Size.zero;
  double _writingShift = 0;
  Size _sizeOf(JournalMap p) =>
      p['size'] == 'Device' && !_surface.isEmpty ? _surface : sheetSize(p);
  bool get _lined =>
      _doc.pages[_pageIndex]['paper'] == 'Lined' &&
      _doc.pages[_pageIndex]['cover'] != true;
  bool get _autoLines => _lined && _doc.pages[_pageIndex]['autoLines'] == true;
  double get _lineStep =>
      _doc.pages[_pageIndex]['tint'] == null && !_infinite ? 24 : 28;
  String _typeFont = 'Sans';
  double _typeSize = 23;
  int? _typeInk;
  JournalMap _textPreset(Offset at, {String? text}) {
    final w = math.max(
      85.0,
      (_infinite
              ? _view.width - _origin.dx
              : _sizeOf(_doc.pages[_pageIndex]).width) -
          at.dx -
          3,
    );
    final pitch = _lineStep * math.max(1, (_typeSize / _lineStep).ceil());
    final height = _autoLines ? pitch : _typeSize * 1.25;
    final y = _autoLines
        ? (at.dy / _lineStep).round() * _lineStep - 6.0
        : at.dy;
    return {
      'font': _typeFont,
      'fontSize': _typeSize,
      if (_typeInk != null) 'ink': _typeInk,
      'w': _autoLines || text != null ? w : 96.0,
      'h': height + 19,
      'autoWidth': !_autoLines && text == null,
      if (_autoLines) ...{
        'y': _infinite ? y : math.max(0.0, y),
        'lineHeight': height / _typeSize,
        'lineGrid': _lineStep,
      },
    };
  }

  void _toggleLines() {
    final enable = !_autoLines, step = _lineStep;
    final current = _typing;
    _editPage((p) {
      p['autoLines'] = enable;
      if (current == null) return;
      for (final item in _objects(p, 'elements')) {
        if (item['id'] != current) continue;
        if (!enable) {
          item.remove('lineGrid');
          item['lineHeight'] = 1.25;
        } else {
          final size = _number(item, 'fontSize', 23);
          item['lineGrid'] = step;
          item['lineHeight'] = math.max(1, (size / step).ceil()) * step / size;
          final y = (_number(item, 'y', 0) / step).round() * step - 6.0;
          item['y'] = _infinite ? y : math.max(0.0, y);
        }
        _measureLines(item);
      }
    });
  }

  void _measureLines(JournalMap item) {
    if (_inline != null && item['id'] == _controllerId) {
      _measureText(item, _inline!);
    }
  }

  void _measureText(JournalMap item, RunController ctrl) {
    if (!['text', 'code', 'sticky', 'widget'].contains(item['type'])) return;
    if (item['lineGrid'] != null) {
      final step = _number(item, 'lineGrid', 28);
      final base = _number(item, 'fontSize', 23);
      var largest = base;
      for (final r in ctrl.runs) {
        largest = math.max(
          largest,
          ((r['style']['size'] ?? base) as num).toDouble(),
        );
      }
      if (base > 0 && step > 0) {
        item['lineHeight'] = math.max(1, (largest / step).ceil()) * step / base;
      }
    }
    final painter = TextPainter(
      text: ctrl.buildTextSpan(
        context: context,
        withComposing: false,
        style: _gridStyle(item),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      strutStyle: _ruledStrut(item),
    );
    if (item['autoWidth'] == true) {
      final space = _infinite
          ? 650.0
          : _sizeOf(_doc.pages[_pageIndex]).width - _number(item, 'x', 0);
      painter.layout();
      item['w'] = (painter.width + 31).clamp(85.0, math.max(85.0, space));
    }
    painter.layout(maxWidth: math.max(10.0, _number(item, 'w', 220) - 18));
    final height = painter.height + 20;
    painter.dispose();
    item['h'] = math.max(
      _number(item, 'h', 45),
      _infinite
          ? height
          : math.min(
              height,
              _sizeOf(_doc.pages[_pageIndex]).height - _number(item, 'y', 0),
            ),
    );
  }

  void _saveInline(String id, RunController ctrl) {
    _editElement(id, (item) {
      item['text'] = ctrl.text;
      item['runs'] = ctrl.runs;
      _measureText(item, ctrl);
    });
  }

  bool _seeTape = false;
  final _clock = Stopwatch();
  Timer? _counter;
  void _timeKeeper() {
    if (_clock.isRunning) {
      _clock.stop();
      _counter?.cancel();
    } else {
      _clock.start();
      _counter = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
    setState(() {});
  }

  Future<void> _moreTools() async {
    final groups = <String, List<(String, IconData, VoidCallback)>>{
      'Tools': [
        ('Object', Icons.highlight_alt, () => _switchTool('Object')),
        ('Type', Icons.text_fields, () => _switchTool('Type')),
        if (JournalSpeech.supported)
          ('Voice to text', Icons.mic_none_rounded, _dictate),
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          ('Handwriting', Icons.gesture, _prepareWriting),
        ('Eraser', Icons.auto_fix_normal, () => _switchTool('Eraser')),
        ('Zoom / Pan', Icons.pan_tool_outlined, () => _switchTool('Pan')),
        if (_lined)
          ('Auto layout on lines', Icons.format_line_spacing, _toggleLines),
      ],
      'Draw': [
        for (final name in [
          ..._nibs,
          'Highlighter',
          'Stamps',
          'Tape',
          'Shapes',
          'Laser Pointer',
        ])
          (name, _toolIcon(name), () => _switchTool(name)),
      ],
      'Insert': [
        ('Quick Note', Icons.sticky_note_2_outlined, () => _addText('sticky')),
        ('Code Note', Icons.code, () => _addText('code')),
        ('Media', Icons.photo_library_outlined, _insertMedia),
        ('Import PDF', Icons.picture_as_pdf_outlined, _insertPdf),
        ('My notes', Icons.note_alt_outlined, _insertNote),
        ('Widgets', Icons.dashboard_customize_outlined, _widgets),
        if (_clipboard != null)
          ('Paste', Icons.paste, () => _paste(_clipboard!)),
        ('Saved', Icons.bookmarks_outlined, _collection),
        ('Sticker', Icons.emoji_emotions_outlined, () => _chooseObject(true)),
        ('Shape', Icons.category_outlined, () => _chooseObject(false)),
      ],
      'Accessories': [
        (
          'Ruler',
          Icons.straighten,
          () {
            if (!_ruler &&
                (_mode != 'Draw' || ['Eraser', 'Handwriting'].contains(_pen))) {
              _switchTool(_lastNib);
            }
            setState(() {
              _guide.center = null;
              _ruler = !_ruler;
            });
          },
        ),
        (
          _clock.isRunning ? 'Pause time keeper' : 'Time keeper',
          Icons.timer_outlined,
          _timeKeeper,
        ),
        ('Paper', Icons.description_outlined, _paper),
        ('Fit page', Icons.fit_screen_outlined, () => setState(_resetView)),
        ('Hide toolbar', Icons.fullscreen_rounded, _toggleCanvas),
      ],
    };
    bool active(String name) => switch (name) {
      'Ruler' => _ruler,
      'Auto layout on lines' => _autoLines,
      'Zoom / Pan' => _mode == 'Pan',
      _ => name == (_mode == 'Draw' ? _pen : _mode),
    };
    final action = await _studioSheet<VoidCallback>(
      context,
      (c) => _ToolSheet('Tools', [
        for (final group in groups.entries) ...[
          if (group.key != 'Tools')
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 20, 0, 8),
              child: Text(
                group.key.toUpperCase(),
                style: const TextStyle(
                  fontSize: 12,
                  color: hdsMuted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Material(
            color: hdsField,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, row) in group.value.indexed) ...[
                  if (i != 0)
                    const Divider(height: 1, indent: 56, color: hdsLine),
                  ListTile(
                    key: ValueKey('tool-option-${row.$1}'),
                    selected: active(row.$1),
                    textColor: hdsInk,
                    iconColor: hdsInk,
                    selectedColor: homeHighlight,
                    leading: group.key == 'Draw' || row.$1 == 'Eraser'
                        ? _nibIcon(row.$1, Color(_nibFor(row.$1).ink))
                        : Icon(row.$2),
                    title: Text(row.$1),
                    trailing: active(row.$1)
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () => Navigator.pop(c, row.$3),
                  ),
                ],
              ],
            ),
          ),
        ],
      ]),
    );
    if (mounted && action != null) action();
  }

  Widget _typeBar(JournalMap e) {
    final ctrl = _forElement(e);
    void format(String k, dynamic value) {
      if (k == 'size') _typeSize = (value as num).toDouble();
      if (k == 'ink') _typeInk = value;
      if (k == 'font') _typeFont = value;
      final whole = !ctrl.selection.isValid || ctrl.selection.isCollapsed;
      ctrl.formatBlock(k, value);
      _editElement(e['id'], (d) {
        if (whole && k != 'code' && k != 'markInk') {
          d[k == 'size' ? 'fontSize' : k] = value;
        }
        d['runs'] = ctrl.runs;
        _measureText(d, ctrl);
      });
    }

    void prefix(String marker) {
      final offset = ctrl.selection.isValid
          ? ctrl.selection.start
          : ctrl.text.length;
      final pos = offset == 0 ? 0 : ctrl.text.lastIndexOf('\n', offset - 1) + 1;
      ctrl.value = TextEditingValue(
        text: ctrl.text.replaceRange(pos, pos, marker),
        selection: TextSelection.collapsed(offset: offset + marker.length),
      );
      _saveInline(e['id'], ctrl);
    }

    Future<void> pickMark(String key) async {
      final selection = ctrl.selection;
      final highlight = key == 'markInk';
      final color = await _studioInkColor(
        highlight ? 'Highlight Text' : 'Text color',
        (ctrl.active[key] ?? 0) != 0
            ? ctrl.active[key]
            : (highlight ? 0xffffe12c : e['ink'] ?? 0xff222222),
        clear: highlight,
      );
      if (!mounted || _typing != e['id'] || color == null) return;
      if (selection.isValid) ctrl.selection = selection;
      format(key, color);
    }

    Widget button(
      IconData icon,
      String label,
      VoidCallback fn, {
      bool selected = false,
      Widget? face,
      bool light = false,
    }) => IconButton(
      tooltip: label,
      isSelected: selected,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: selected
            ? homeHighlight
            : light
            ? const Color(0xfff7f3ed)
            : homeGlass,
        foregroundColor: selected || light ? homeBackground : hdsInk,
      ),
      onPressed: fn,
      icon:
          face ??
          Icon(
            icon,
            size: 22,
            color: selected || light ? homeBackground : hdsInk,
          ),
    );
    return TextFieldTapRegion(
      child: ListenableBuilder(
        listenable: ctrl,
        builder: (c, _) {
          final active = ctrl.active;
          final size = (active['size'] ?? e['fontSize'] ?? 23).toDouble();
          final top = <Widget>[
            _tool('Object', Icons.highlight_alt, () => _switchTool('Object')),
            button(
              Icons.format_color_text,
              'Text color',
              () => pickMark('ink'),
              face: _swatch(active['ink'] ?? e['ink'] ?? 0xff222222, size: 24),
            ),
            button(
              Icons.text_fields,
              'Font size',
              () async {
                final selection = ctrl.selection;
                final value = await journalSizeSheet(context, size);
                if (mounted && value != null && _typing == e['id']) {
                  if (selection.isValid) ctrl.selection = selection;
                  format('size', value);
                }
              },
              face: Text(
                '${size.round()}',
                style: const TextStyle(
                  color: hdsInk,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            button(
              Icons.font_download_outlined,
              'Font',
              () async {
                final selection = ctrl.selection;
                final value = await journalFontSheet(
                  context,
                  active['font'] ?? e['font'],
                );
                if (mounted && value != null && _typing == e['id']) {
                  if (selection.isValid) ctrl.selection = selection;
                  format('font', value);
                }
              },
              face: Text(
                'Aa',
                style: TextStyle(
                  color: hdsInk,
                  fontFamily: journalFont(active['font'] ?? e['font']),
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                  decoration: TextDecoration.underline,
                  decorationColor: hdsInk,
                ),
              ),
            ),
            if (JournalSpeech.supported)
              button(Icons.mic_none_rounded, 'Voice to text', _dictate),
            button(
              Icons.border_color_outlined,
              'Highlight Text',
              () => pickMark('markInk'),
              selected: (active['markInk'] ?? 0) != 0,
            ),
            button(
              Icons.code,
              'Code snippet',
              () => format('code', active['code'] != true),
              selected: active['code'] == true,
            ),
            if (_lined) _lineButton(),
            button(Icons.more_horiz, 'More styles', _style),
          ];
          final bottom = <Widget>[
            for (final mark in [
              ('bold', Icons.format_bold),
              ('italic', Icons.format_italic),
              ('underline', Icons.format_underline),
              ('strike', Icons.strikethrough_s),
            ])
              button(
                mark.$2,
                mark.$1,
                () => format(mark.$1, (active[mark.$1] ?? e[mark.$1]) != true),
                selected: (active[mark.$1] ?? e[mark.$1]) == true,
                light: true,
              ),
            button(
              switch (e['align']) {
                'Center' => Icons.format_align_center,
                'Right' => Icons.format_align_right,
                _ => Icons.format_align_left,
              },
              'Align',
              () => _editElement(
                e['id'],
                (d) => d['align'] = switch (e['align']) {
                  'Center' => 'Right',
                  'Right' => 'Left',
                  _ => 'Center',
                },
              ),
              light: true,
            ),
            button(
              Icons.format_list_bulleted,
              'Bullet list',
              () => prefix('• '),
              light: true,
            ),
            button(
              Icons.format_list_numbered,
              'Numbered list',
              () => prefix('1. '),
              light: true,
            ),
            button(
              Icons.keyboard_hide,
              'Hide keyboard',
              () => FocusScope.of(context).unfocus(),
              light: true,
            ),
          ];
          final height =
              MediaQuery.sizeOf(c).height - MediaQuery.viewInsetsOf(c).bottom;
          return LayoutBuilder(
            builder: (c, box) {
              final compact = height < 390 || box.maxHeight < 175;
              Widget group(List<Widget> controls, bool light) => Material(
                color: light ? const Color(0xfff7f3ed) : homeGlass,
                borderRadius: BorderRadius.circular(28),
                clipBehavior: Clip.antiAlias,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: _StudioStrip(controls: controls)),
                    if (!light)
                      button(
                        Icons.check_rounded,
                        'Done',
                        () => setState(() => _typing = null),
                        selected: true,
                      ),
                    if (!light) const SizedBox(width: 5),
                  ],
                ),
              );
              final margin = _infinite
                  ? 0
                  : math.max(
                      0.0,
                      (_zoom * box.maxHeight - _surface.height * _pageScale) /
                          2,
                    );
              final y =
                  (_number(e, 'y', 0) + (_infinite ? _origin.dy : 0)) *
                      _pageScale +
                  _pageOffset.dy +
                  margin -
                  _writingShift;
              final pos = y >= 125
                  ? y - 122
                  : y + _number(e, 'h', 55) * _pageScale + 58;
              return Stack(
                key: const ValueKey('journal-toolbar'),
                children: [
                  Positioned(
                    left: 6,
                    right: 6,
                    top: compact
                        ? null
                        : pos.clamp(4.0, math.max(4.0, box.maxHeight - 120)),
                    bottom: compact ? 4 : null,
                    child: Center(
                      child: group([...top, if (compact) ...bottom], false),
                    ),
                  ),
                  if (!compact)
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 4,
                      child: Center(child: group(bottom, true)),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  String? _typing;
  String? _controllerId;
  RunController? _inline;
  RunController _forElement(JournalMap e) {
    if (_controllerId != e['id'] || _inline?.text != (e['text'] ?? '')) {
      final old = _inline;
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          old.dispose();
        });
      }
      _inline = RunController(e['text'] ?? '', e);
      _controllerId = e['id'];
    }
    return _inline!;
  }

  Widget _inlineEditor(JournalMap e, String id) {
    final ink = _color(e, 'ink', 0xff222222);
    return ColoredBox(
      color: e['type'] == 'sticky'
          ? Colors.transparent
          : e['type'] == 'text' && e['highlight'] != true
          ? Colors.transparent
          : _color(e, 'fill', 0xffffe070),
      child: TextFormField(
        key: ValueKey('inline-$id'),
        controller: _forElement(e),
        inputFormatters: _forElement(e).active['code'] == true
            ? []
            : [NoteListInput()],
        autofocus: true,
        autocorrect: e['type'] != 'code',
        enableSuggestions: e['type'] != 'code',
        strutStyle: _ruledStrut(e),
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
        decoration: InputDecoration(
          hintText: e['type'] == 'code'
              ? 'Paste or type code…'
              : e['type'] == 'text'
              ? ''
              : 'Start typing…',
          hintStyle: TextStyle(color: ink),
          filled: false,
          isDense: true,
          counterText: '',
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.all(8),
        ),
        style: _gridStyle(e),
        onChanged: (_) => _saveInline(id, _inline!),
      ),
    );
  }

  Widget _objectWidget(JournalMap original) {
    final e = _coverText(_doc.pages[_pageIndex], original);
    final id = e['id'] as String;
    final selected = _selected == id && _mode == 'Object';
    final locked = e['locked'] == true;
    final width = _number(e, 'w', 120), height = _number(e, 'h', 90);
    final typing = selected && _typing == id && !locked;
    final origin = _infinite ? _origin : Offset.zero;
    final target = (42 / math.max(.01, _pageScale))
        .clamp(18.0, 200.0)
        .toDouble();
    // Separate touch targets for a one-word label without inflating the text box.
    final compact =
        !typing && !locked && (width < target * 1.9 || height < target * 1.9);
    final grip = compact ? target * .76 : target;
    final extraX = compact ? math.max(0.0, grip - width / 2) : 0.0;
    final extraY = compact ? math.max(0.0, grip - height / 2) : 0.0;
    final pad = selected ? target * 1.68 + math.max(extraX, extraY) : 0.0;
    final angle = _number(e, 'rotation', 0);
    Widget handle(String name, IconData icon, double x, double y) {
      return Positioned(
        key: ValueKey('anchor-$name'),
        left: pad + x - grip / 2,
        top: pad + y - grip / 2,
        width: grip,
        height: grip,
        child: GestureDetector(
          key: ValueKey('handle-$name'),
          dragStartBehavior: DragStartBehavior.down,
          behavior: HitTestBehavior.opaque,
          onPanStart: (d) => _startGesture(id, d.globalPosition),
          onPanUpdate: (d) {
            if (['Width', 'Height', 'Left', 'Top'].contains(name)) {
              _stretch(
                id,
                name == 'Width' || name == 'Left',
                d,
                name == 'Left' || name == 'Top',
              );
              return;
            }
            _updateGesture(
              id,
              d.globalPosition,
              1,
              0,
              resize: name.startsWith('Scale'),
              rotate: name == 'Rotate',
            );
          },
          onPanEnd: (_) => _endGesture(),
          onPanCancel: _endGesture,
          child: Center(
            child: Container(
              width: grip * (compact ? .54 : .64),
              height: grip * (compact ? .54 : .64),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: name == 'Move' ? _selectionAccent : Colors.white,
                border: Border.all(color: _selectionAccent, width: grip * .035),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    offset: Offset(0, 2),
                    blurRadius: 5,
                  ),
                ],
              ),
              child: Icon(
                icon,
                semanticLabel: name,
                size: grip * (compact ? .36 : .42),
                color: name == 'Move' ? Colors.white : _selectionAccent,
              ),
            ),
          ),
        ),
      );
    }

    final body = typing ? _inlineEditor(e, id) : elementFace(_doc.id, e);
    final rotateBelow =
        _infinite ||
        _number(e, 'y', 0) + height + target * 1.5 <
            _sizeOf(_doc.pages[_pageIndex]).height;
    final rotateY = rotateBelow
        ? height + extraY + target * 1.1
        : -extraY - target * 1.1;
    return Positioned(
      key: ValueKey('element-$id'),
      left: _number(e, 'x', 0) + origin.dx - pad,
      top: _number(e, 'y', 0) + origin.dy - pad,
      width: width + 2 * pad,
      height: height + 2 * pad,
      child: Transform.rotate(
        angle: angle,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: pad,
              top: pad,
              width: width,
              height: height,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: typing
                    ? null
                    : () {
                        if (selected && e['type'] == 'video') {
                          _play(e);
                        } else if (selected && !locked) {
                          _editText(id);
                        } else {
                          setState(() {
                            _selected = id;
                            _typing = null;
                          });
                        }
                      },
                onScaleStart: locked || typing
                    ? null
                    : (d) => _startGesture(id, d.focalPoint),
                onScaleUpdate: locked || typing
                    ? null
                    : (d) =>
                          _updateGesture(id, d.focalPoint, d.scale, d.rotation),
                onScaleEnd: locked || typing ? null : (_) => _endGesture(),
                child: typing && e['type'] == 'sticky'
                    ? _paperSlip(e, body)
                    : body,
              ),
            ),
            if (selected)
              Positioned(
                left: pad,
                top: pad,
                width: width,
                height: height,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: _selectionAccent,
                        width: target * .035,
                      ),
                    ),
                  ),
                ),
              ),
            if (selected && !locked && typing && e['type'] != 'text') ...[
              handle(
                'Move',
                Icons.open_with,
                width / 2,
                rotateBelow ? -target * 1.02 : height + target * 1.02,
              ),
              if (width > target * 1.6)
                handle('Scale', Icons.open_in_full, width, height),
            ],
            if (selected && !locked && !typing) ...[
              Positioned(
                left: pad + width / 2 - target * .018,
                top: pad + (rotateBelow ? height : rotateY),
                height: target * 1.1 + extraY,
                width: target * .036,
                child: const IgnorePointer(
                  child: ColoredBox(color: _selectionAccent),
                ),
              ),
              handle('Width', Icons.swap_horiz, width + extraX, height / 2),
              handle('Height', Icons.swap_vert, width / 2, height + extraY),
              handle('Rotate', Icons.rotate_right, width / 2, rotateY),
              handle(
                'Scale',
                Icons.open_in_full,
                width + extraX,
                height + extraY,
              ),
              handle('Left', Icons.swap_horiz, -extraX, height / 2),
              handle('Top', Icons.swap_vert, width / 2, -extraY),
              handle('ScaleNW', Icons.north_west, -extraX, -extraY),
              handle('ScaleNE', Icons.north_east, width + extraX, -extraY),
              handle('ScaleSW', Icons.south_west, -extraX, height + extraY),
              handle(
                'Move',
                Icons.open_with,
                width / 2,
                rotateBelow
                    ? -extraY - target * 1.02
                    : height + extraY + target * 1.02,
              ),
            ],
            if (selected && locked)
              Positioned(
                left: pad,
                top: pad,
                child: const Icon(Icons.lock, color: _selectionAccent),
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
    final original = _body.selection;
    final color = await quickJournalColor(
      context,
      current.toARGB32(),
      title: 'Font color',
      paper: doc.color,
    );
    if (mounted && color != null) {
      if (original.isValid) _body.selection = original;
      _markBody('ink', color);
    }
  }

  int _toolPage = 0;
  bool _checkedOpen = true;
  String? _focusTask;

  void _markBody(String key, dynamic v) {
    _body.formatBlock(key, v, paragraph: true);
    setState(() {});
    _vm.change((d) {
      d['runs'] = _body.runs;
      d['code'] = false;
    });
  }

  void _saveBody(String value) {
    _body.changed(_doc.body);
    _vm.change((d) {
      d['body'] = value;
      d['code'] = false;
      d['runs'] = _body.runs;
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
    final family = journalFont(doc.data['font']);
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
    Widget icon(
      IconData glyph,
      String title,
      VoidCallback? action, {
      bool selected = false,
    }) => IconButton.filled(
      tooltip: title,
      style: IconButton.styleFrom(
        backgroundColor: selected ? homeOrange : bg,
        foregroundColor: selected ? homeBackground : fg,
        disabledBackgroundColor: bg,
        disabledForegroundColor: Color.lerp(fg, bg, .68),
      ),
      onPressed: action,
      icon: Icon(glyph, size: 21),
    );
    Widget styleButton(String label, int flag) {
      final on = flag < 4
          ? (_body.styleCode & 3) == flag
          : (_body.active[switch (flag) {
                      4 => 'bold',
                      8 => 'italic',
                      _ => 'underline',
                    }] ??
                    ((_body.styleCode & flag) != 0)) ==
                true;
      return TextButton(
        style: TextButton.styleFrom(
          backgroundColor: on ? const Color(0xFFFFBC66) : bg,
          foregroundColor: on ? _ink : fg,
          minimumSize: const Size(42, 42),
        ),
        onPressed: () {
          if (flag < 4) {
            _body.applyStyle(flag);
            _vm.change((d) => d['paragraphs'] = List<int>.of(_body.formats));
          } else {
            _markBody(switch (flag) {
              4 => 'bold',
              8 => 'italic',
              _ => 'underline',
            }, !on);
          }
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
                        focusNode: _bodyFocus,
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
                                if (JournalSpeech.supported)
                                  icon(
                                    Icons.mic_none_rounded,
                                    'Voice to text',
                                    _dictate,
                                  ),
                                icon(
                                  Icons.undo,
                                  'Undo',
                                  editor.canUndo
                                      ? () {
                                          _hand.reset();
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
                                          _hand.reset();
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
                                        icon(
                                          Icons.font_download_outlined,
                                          'Font',
                                          () async {
                                            final selection = _body.selection;
                                            final v = await journalFontSheet(
                                              context,
                                              _body.active['font'] ??
                                                  doc.data['font'],
                                            );
                                            if (mounted && v != null) {
                                              if (selection.isValid) {
                                                _body.selection = selection;
                                              }
                                              _markBody('font', v);
                                              _bodyFocus.requestFocus();
                                            }
                                          },
                                        ),
                                        icon(
                                          Icons.format_size,
                                          'Font size',
                                          () async {
                                            final selection = _body.selection;
                                            final v = await journalSizeSheet(
                                              context,
                                              (_body.active['size'] ?? size)
                                                  .toDouble(),
                                            );
                                            if (mounted && v != null) {
                                              if (selection.isValid) {
                                                _body.selection = selection;
                                              }
                                              _markBody('size', v);
                                              _bodyFocus.requestFocus();
                                            }
                                          },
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
                                          () => _markBody(
                                            'size',
                                            ((_body.active['size'] ?? size) - 1)
                                                .clamp(9, 64),
                                          ),
                                        ),
                                        icon(
                                          Icons.text_increase,
                                          'Larger',
                                          () => _markBody(
                                            'size',
                                            ((_body.active['size'] ?? size) + 1)
                                                .clamp(9, 64),
                                          ),
                                        ),
                                        icon(
                                          Icons.code,
                                          'Code snippet',
                                          () => _markBody(
                                            'code',
                                            _body.active['code'] != true,
                                          ),
                                          selected: _body.codeMode,
                                        ),
                                      ] else ...[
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
    final wide =
        MediaQuery.sizeOf(context).width >= 940 &&
        MediaQuery.textScalerOf(context).scale(14) <= 18;
    final device =
        !doc.isNote && !_infinite && doc.pages[index]['size'] == 'Device';
    final writing =
        _typing != null && selected != null && selected['locked'] != true;
    final short =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        350;
    String pageLabel() => doc.pages[index]['cover'] == true
        ? 'Cover'
        : _infinite
        ? '∞'
        : '${index + 1 - (doc.pages.first['cover'] == true ? 1 : 0)} / ${doc.pages.length - (doc.pages.first['cover'] == true ? 1 : 0)}';
    Widget navigation([BuildContext? sheet]) {
      VoidCallback action(VoidCallback go) => () {
        if (sheet != null) Navigator.pop(sheet);
        go();
      };
      return Center(
        child: _strip([
          IconButton(
            tooltip: 'All pages',
            icon: const Icon(Icons.grid_view),
            onPressed: action(_pages),
          ),
          IconButton(
            tooltip: _book ? 'Switch to vertical' : 'Switch to book',
            icon: Icon(_book ? Icons.menu_book : Icons.swap_vert),
            onPressed: action(() {
              _vm.change((d) => d['layout'] = _book ? 'Vertical' : 'Book');
              setState(_replaceReader);
              unawaited(_persistNavigation());
            }),
          ),
          IconButton(
            tooltip: 'Previous page',
            onPressed: index > 0 ? action(() => _switchPage(index - 1)) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Text(
            pageLabel(),
            style: const TextStyle(color: hdsInk, fontWeight: FontWeight.bold),
          ),
          IconButton(
            tooltip: 'Next page',
            onPressed: index + 1 < doc.pages.length
                ? action(() => _switchPage(index + 1))
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: 'Add page',
            icon: const Icon(Icons.add_box_outlined),
            onPressed: action(_newPage),
          ),
          IconButton(
            tooltip: 'Back to last edit',
            icon: const Icon(Icons.history),
            onPressed: action(_backToEdit),
          ),
          IconButton(
            tooltip: 'Page options',
            icon: const Icon(Icons.more_horiz),
            onPressed: action(_pageOptions),
          ),
        ], navigation: true),
      );
    }

    Widget tools() => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_mode == 'Draw' && _pen == 'Handwriting')
          _textTools(gesture: true)
        else if (_mode == 'Draw')
          _drawingBar()
        else if (_mode == 'Type')
          _textTools(gesture: false)
        else if (selected != null && _mode == 'Object') ...[
          _strip([
            _tool(
              'Done',
              Icons.check,
              () => setState(() => _selected = _typing = null),
            ),
            if ([
                  'text',
                  'sticky',
                  'code',
                  'widget',
                ].contains(selected['type']) &&
                selected['locked'] != true)
              _tool('Font', Icons.font_download_outlined, () async {
                final id = selected['id'] as String;
                final font = await journalFontSheet(context, selected['font']);
                if (!mounted ||
                    _closing ||
                    font == null ||
                    _selected != id ||
                    _element(id)?['locked'] == true) {
                  return;
                }
                final block = _element(id);
                if (block == null) return;
                final ctrl = RunController(block['text'] ?? '', block)
                  ..formatBlock('font', font);
                _editElement(id, (e) {
                  e['font'] = font;
                  e['runs'] = ctrl.runs;
                  _measureText(e, ctrl);
                });
                ctrl.dispose();
                _controllerId = null;
              }),
            if (selected['type'] == 'video')
              _tool('Play', Icons.play_circle_outline, () => _play(selected)),
            if (selected['type'] == 'video')
              _tool(
                'Trim',
                Icons.content_cut,
                selected['locked'] == true
                    ? null
                    : () => _play(selected, trim: true),
              ),
            if (['text', 'sticky', 'code', 'widget'].contains(selected['type']))
              _tool(
                'Edit',
                Icons.edit,
                selected['locked'] == true
                    ? null
                    : () => _editText(selected['id'] as String),
              ),
            _tool(
              ['image', 'video'].contains(selected['type']) ? 'Crop' : 'Style',
              ['image', 'video'].contains(selected['type'])
                  ? Icons.crop
                  : Icons.palette,
              selected['locked'] == true ? null : _style,
            ),
            _tool(
              'Transform',
              Icons.rotate_90_degrees_ccw,
              selected['locked'] == true ? null : () => _transform(selected),
            ),
            _tool('Duplicate', Icons.copy, _duplicate),
            _tool('Copy', Icons.content_copy, () {
              setState(() => _clipboard = copyJournalMap(selected));
              _message('Copied');
            }),
            if (_clipboard != null)
              _tool('Paste', Icons.paste, () => _paste(_clipboard!)),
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
              selected['locked'] == true ? null : () => _details(selected),
            ),
            _tool('Front', Icons.flip_to_front, () => _layer(true)),
            _tool('Back', Icons.flip_to_back, () => _layer(false)),
            _tool(
              selected['locked'] == true ? 'Unlock' : 'Lock',
              selected['locked'] == true ? Icons.lock_open : Icons.lock,
              () => _editElement(
                selected['id'] as String,
                (e) => e['locked'] = e['locked'] != true,
              ),
            ),
            _tool('Delete', Icons.delete_outline, _deleteElement),
          ]),
        ] else
          _strip([]),
      ],
    );
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _fullCanvas) {
          _toggleCanvas();
        } else if (!didPop) {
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
                  backgroundColor: homeBackground,
                  appBar: _fullCanvas || (writing && short)
                      ? null
                      : AppBar(
                          backgroundColor: homeGlass,
                          foregroundColor: Colors.white,
                          surfaceTintColor: homeGlass,
                          elevation: 0,
                          leading: IconButton(
                            tooltip: 'Save and close',
                            icon: const Icon(Icons.arrow_back),
                            onPressed: _close,
                          ),
                          titleSpacing: wide ? 0 : 6,
                          centerTitle: false,
                          toolbarHeight: wide ? 64 : 54,
                          title: Row(
                            children: [
                              Flexible(
                                flex: wide ? 1 : 2,
                                child: Column(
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
                              ),
                              if (wide && !writing)
                                Expanded(flex: 6, child: tools()),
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
                                  ? () => _historyStep(forward: false)
                                  : null,
                              icon: const Icon(Icons.undo),
                            ),
                            IconButton(
                              tooltip: 'Redo',
                              onPressed: editor.canRedo
                                  ? () => _historyStep(forward: true)
                                  : null,
                              icon: const Icon(Icons.redo),
                            ),
                            IconButton(
                              tooltip: 'Hide toolbar',
                              onPressed: _toggleCanvas,
                              icon: const Icon(Icons.fullscreen_rounded),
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
                                    title: doc.isNote
                                        ? 'Note color'
                                        : 'Cover color',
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
                    top: !_fullCanvas && writing && short,
                    bottom: !device && !_fullCanvas,
                    left: !_fullCanvas && !device,
                    right: !_fullCanvas && !device,
                    child: Column(
                      children: [
                        if (!wide && !_fullCanvas && !writing) tools(),
                        if ((_importing && !_choosingPdf) || _hand.loading)
                          LinearProgressIndicator(
                            value: _pdfTotal == null
                                ? null
                                : (_pdfDone ?? 0) / _pdfTotal!,
                            minHeight: 3,
                            color: homeOrange,
                            backgroundColor: hdsField,
                            semanticsLabel: 'Preparing',
                          ),
                        if (_pdfDone != null)
                          Row(
                            children: [
                              const SizedBox(width: 16),
                              Expanded(
                                child: Text(
                                  _pdfTotal == null
                                      ? 'PDF · $_pdfDone'
                                      : 'PDF · $_pdfDone / $_pdfTotal',
                                  style: const TextStyle(color: hdsInk),
                                ),
                              ),
                              TextButton(
                                onPressed: _stopPdf
                                    ? null
                                    : () => setState(() => _stopPdf = true),
                                child: Text(
                                  _stopPdf ? 'Cancelling…' : 'Cancel',
                                ),
                              ),
                            ],
                          ),
                        if (!_fullCanvas && _clock.elapsedMilliseconds > 0)
                          Text(
                            _clock.elapsed.toString().split('.').first,
                            style: const TextStyle(color: Colors.white),
                          ),
                        Expanded(
                          key: const ValueKey('reader-body'),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _readerView(doc, index),
                              if (writing && !_fullCanvas) _typeBar(selected),
                              if (device &&
                                  !_fullCanvas &&
                                  !writing &&
                                  _mode == 'Object' &&
                                  selected == null)
                                Positioned(
                                  bottom:
                                      MediaQuery.viewPaddingOf(context).bottom +
                                      (_zoom == 1 ? 6 : 66),
                                  left: 10,
                                  child: Material(
                                    color: homeGlass,
                                    borderRadius: BorderRadius.circular(24),
                                    child: TextButton.icon(
                                      icon: const Icon(
                                        Icons.layers_outlined,
                                        color: hdsInk,
                                        size: 17,
                                      ),
                                      label: Text(
                                        pageLabel(),
                                        style: const TextStyle(color: hdsInk),
                                      ),
                                      onPressed: () =>
                                          showModalBottomSheet<void>(
                                            context: context,
                                            backgroundColor: homeGlass,
                                            builder: (c) => SafeArea(
                                              child: SizedBox(
                                                height: 66,
                                                child: navigation(c),
                                              ),
                                            ),
                                          ),
                                    ),
                                  ),
                                ),
                              if (_fullCanvas) _compactTools(),
                              if (!_fullCanvas &&
                                  (_infinite || _zoom != 1) &&
                                  _typing == null)
                                Positioned(
                                  bottom: 10,
                                  left: 14,
                                  child: Material(
                                    color: homeGlass,
                                    borderRadius: BorderRadius.circular(15),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        TextButton(
                                          onPressed: () => setState(_resetView),
                                          child: Text(
                                            '${(_zoom * 100).round()}%',
                                            style: const TextStyle(
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        if (_infinite)
                                          IconButton(
                                            tooltip: 'Background',
                                            icon: const Icon(
                                              Icons.grid_4x4,
                                              color: hdsMuted,
                                            ),
                                            onPressed: _paper,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),

                        if (!device &&
                            !_fullCanvas &&
                            _typing == null &&
                            (!_infinite || doc.pages.length > 1))
                          navigation(),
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
    'PDF' => _number(p, 'longSide', 660),
    'Device' => (p['longSide'] as num? ?? 660).toDouble(),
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

JournalMap _coverText(JournalMap page, JournalMap e) {
  if (page['cover'] == true &&
      e['type'] == 'sticky' &&
      e['fill'] == 0xfffff5e6 &&
      e['align'] == 'Center' &&
      e['font'] == 'Serif' &&
      e['bold'] == true &&
      e['w'] == 388 &&
      e['h'] == 122) {
    return {...e, 'type': 'text', 'coverTitle': true, 'ink': 0xffffffff};
  }
  return e;
}

Widget _paperSlip(JournalMap e, Widget child) {
  final fill = _color(e, 'fill', 0xffffe070);
  return DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(4),
      boxShadow: const [
        BoxShadow(
          color: Color(0x40000000),
          blurRadius: 13,
          offset: Offset(2, 9),
          spreadRadius: -3,
        ),
      ],
    ),
    child: ClipPath(
      clipper: _Fold(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(fill, Colors.black, .07)!,
                  fill,
                  Color.lerp(fill, Colors.white, .13)!,
                ],
                stops: const [0, .17, 1],
              ),
            ),
          ),
          child,
          Positioned(
            bottom: 0,
            right: 0,
            width: 24,
            height: 24,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(5),
                  ),
                  color: Color.lerp(fill, Colors.white, .55),
                  boxShadow: const [
                    BoxShadow(color: Color(0x40000000), blurRadius: 5),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Fold extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..lineTo(s.width, 0)
    ..lineTo(s.width, s.height - 24)
    ..lineTo(s.width - 24, s.height)
    ..lineTo(0, s.height)
    ..close();
  @override
  bool shouldReclip(_Fold oldClip) => false;
}

Widget elementFace(String owner, JournalMap e, {bool preview = false}) {
  final type = e['type'];
  final text = e['text'] as String? ?? '';
  final base = _color(e, 'fill', 0xffffe070);
  final style = TextStyle(
    shadows: e['coverTitle'] == true
        ? [
            Shadow(
              blurRadius: 7,
              offset: const Offset(0, 2),
              color: _color(e, 'ink', 0xff25222a).computeLuminance() > .5
                  ? _ink
                  : hdsMuted,
            ),
          ]
        : null,
    fontFamily: journalFont(e['font']),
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
  final bg = ['widget', 'code'].contains(type) || e['highlight'] == true;
  final r = _number(e, 'radius', type == 'sticky' ? 10 : 0);
  final radius = BorderRadius.only(
    topLeft: Radius.circular(_number(e, 'tl', r)),
    topRight: Radius.circular(_number(e, 'tr', r)),
    bottomLeft: Radius.circular(_number(e, 'bl', r)),
    bottomRight: Radius.circular(_number(e, 'br', r)),
  );
  Widget child;
  if (type == 'image' || type == 'video') {
    final video = type == 'video';
    final start = (e['clipIn'] as int?) ?? 0;
    final end = (e['clipOut'] as int?) ?? (start + 1000);
    final anchor = Alignment(_number(e, 'ax', 0), _number(e, 'ay', 0));
    final image = ClipRect(
      child: Transform.scale(
        scale: _number(e, 'crop', 1),
        alignment: anchor,
        child: JournalImage(
          owner,
          e['asset'],
          alignment: anchor,
          pixels: video
              ? 512
              : preview
              ? 360
              : e['pdfPage'] != null
              ? 2160
              : _number(e, 'w', 260) > 460
              ? 1440
              : 960,
          fit: e['contain'] == true ? BoxFit.contain : BoxFit.cover,
          paper: e['pdfPage'] != null,
          videoMime: video ? (e['mime'] ?? 'video/mp4') : null,
          posterMs: start + math.min(350, (end - start) ~/ 3),
        ),
      ),
    );
    child = video
        ? Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xff364559)),
              image,
              const Center(
                child: Icon(
                  Icons.play_circle_fill,
                  color: Colors.white,
                  size: 34,
                  shadows: [Shadow(color: Colors.black54, blurRadius: 9)],
                ),
              ),
            ],
          )
        : image;
  } else if (type == 'shape') {
    child = CustomPaint(
      painter: _ShapePainter(
        text,
        base,
        solid: e['solid'] != false,
        thickness: _number(e, 'strokeWidth', 6),
      ),
    );
  } else {
    child = Container(
      color: bg ? base : null,
      padding: EdgeInsets.all(type == 'sticker' ? 0 : 8),
      alignment: type == 'sticker' ? Alignment.center : Alignment.topLeft,
      child: SizedBox(
        width: double.infinity,
        child: e['lineGrid'] != null
            ? Builder(
                builder: (context) => RichText(
                  text: richRuns(
                    text,
                    _gridStyle(e),
                    readRuns(e['runs']),
                    dark: style.color!.computeLuminance() > .45,
                  ),
                  textAlign: switch (e['align']) {
                    'Center' => TextAlign.center,
                    'Right' => TextAlign.right,
                    _ => TextAlign.left,
                  },
                  textScaler: MediaQuery.textScalerOf(context),
                  strutStyle: _ruledStrut(e),
                ),
              )
            : type == 'code' && !e.containsKey('runs')
            ? Text.rich(syntaxSpan(text, style, base.computeLuminance() < .28))
            : (e['runs'] as List? ?? const []).isNotEmpty
            ? Text.rich(
                richRuns(
                  text,
                  style,
                  readRuns(e['runs']),
                  dark: style.color!.computeLuminance() > .45,
                ),
                strutStyle: _ruledStrut(e),
                textAlign: switch (e['align']) {
                  'Center' => TextAlign.center,
                  'Right' => TextAlign.right,
                  _ => TextAlign.left,
                },
              )
            : Text(
                text,
                style: style,
                strutStyle: _ruledStrut(e),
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
  if (type == 'sticky') return _paperSlip(e, child);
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
    this.live = false,
  });
  final CreativeDocument doc;
  final JournalMap page;
  final BoxFit fit;
  final bool live;
  @override
  Widget build(BuildContext context) {
    if (live && page['size'] == 'Device' && page['infinite'] != true) {
      return LayoutBuilder(
        builder: (_, box) => _paper(_deviceSheet(page, box.biggest)),
      );
    }
    return _paper(sheetSize(page));
  }

  Widget _paper(Size size) {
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
                    child: elementFace(
                      doc.id,
                      _coverText(page, e),
                      preview: true,
                    ),
                  ),
                ),
              CustomPaint(painter: _StrokePainter(_objects(page, 'strokes'))),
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

class _ShapePainter extends CustomPainter {
  _ShapePainter(
    this.shape,
    this.color, {
    this.solid = true,
    this.thickness = 6,
  });
  final bool solid;
  final double thickness;
  final String shape;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeJoin = StrokeJoin.round;
    if (!solid) {
      paint.style = PaintingStyle.stroke;
      paint.strokeWidth = thickness;
    }
    final w = size.width, h = size.height;
    if (shape == 'Circle') {
      canvas.drawOval(Offset.zero & size, paint);
    } else if (shape == 'Line') {
      canvas.drawLine(
        Offset(0, h / 2),
        Offset(w, h / 2),
        paint
          ..strokeWidth = thickness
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
      shape != oldDelegate.shape ||
      color != oldDelegate.color ||
      solid != oldDelegate.solid ||
      thickness != oldDelegate.thickness;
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
  var color = initial;
  var custom = false;
  const colors = [
    0xff000000,
    0xff172661,
    0xff651a30,
    0xff084432,
    0xff452356,
    0xff762f07,
    ...journalColors,
    0xffb5deff,
    0xffffdea6,
    0xff30343a,
  ];
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: homeGlass,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => Theme(
      data: hdsDarkTheme(c),
      child: StatefulBuilder(
        builder: (c, update) {
          final hsv = HSVColor.fromColor(Color(color));
          final readable = paper == null || _contrast(paper, color) >= 4.5;
          void change(HSVColor v) =>
              update(() => color = v.toColor().toARGB32());
          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                20 + MediaQuery.viewInsetsOf(c).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: hdsInk,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Container(
                        width: 44,
                        height: 34,
                        decoration: BoxDecoration(
                          color: Color(color),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: hdsLine),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final value in colors.toSet())
                        if (paper == null || _contrast(paper, value) >= 4.5)
                          Semantics(
                            selected: color == value,
                            button: true,
                            label:
                                'Color ${value.toRadixString(16).substring(2)}',
                            child: InkWell(
                              onTap: () => update(() => color = value),
                              borderRadius: BorderRadius.circular(24),
                              child: Container(
                                width: 43,
                                height: 43,
                                decoration: BoxDecoration(
                                  color: Color(value),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: color == value
                                        ? homeOrange
                                        : hdsLine,
                                    width: color == value ? 3 : 1,
                                  ),
                                ),
                                child: color == value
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
                  TextButton.icon(
                    onPressed: () => update(() => custom = !custom),
                    icon: Icon(custom ? Icons.expand_less : Icons.tune),
                    label: const Text('Custom color'),
                  ),
                  if (custom) ...[
                    SizedBox(
                      height: 125,
                      child: LayoutBuilder(
                        builder: (c, box) {
                          void choose(Offset p) => change(
                            hsv
                                .withSaturation(
                                  (p.dx / box.maxWidth).clamp(0, 1),
                                )
                                .withValue(
                                  (1 - p.dy / box.maxHeight).clamp(0, 1),
                                ),
                          );
                          return GestureDetector(
                            onTapDown: (d) => choose(d.localPosition),
                            onPanUpdate: (d) => choose(d.localPosition),
                            child: Stack(
                              children: [
                                Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    gradient: LinearGradient(
                                      colors: [
                                        Colors.white,
                                        hsv
                                            .withSaturation(1)
                                            .withValue(1)
                                            .toColor(),
                                      ],
                                    ),
                                  ),
                                ),
                                Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    gradient: const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.transparent,
                                        Colors.black,
                                      ],
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: (box.maxWidth * hsv.saturation - 9)
                                      .clamp(0, box.maxWidth - 18),
                                  top: (box.maxHeight * (1 - hsv.value) - 9)
                                      .clamp(0, box.maxHeight - 18),
                                  child: Container(
                                    width: 18,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 2,
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0xff47484b),
                                          blurRadius: 3,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    Container(
                      height: 8,
                      margin: const EdgeInsets.only(top: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        gradient: const LinearGradient(
                          colors: [
                            Colors.red,
                            Colors.yellow,
                            Colors.green,
                            Colors.cyan,
                            Colors.blue,
                            Colors.purple,
                            Colors.red,
                          ],
                        ),
                      ),
                    ),
                    Slider(
                      min: 0,
                      max: 359.99,
                      value: hsv.hue.clamp(0, 359.99),
                      onChanged: (v) => change(hsv.withHue(v)),
                    ),
                    Center(
                      child: Text(
                        '#${(color & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}',
                        style: const TextStyle(color: hdsInk),
                      ),
                    ),
                  ],
                  if (!readable)
                    const Text(
                      'Choose a lighter or darker color for readable text.',
                      style: TextStyle(color: homeHighlight),
                    ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: readable ? () => Navigator.pop(c, color) : null,
                    child: const Text('Apply'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _StudioStrip extends StatefulWidget {
  const _StudioStrip({super.key, required this.controls, this.cellWidth});
  final double? cellWidth;
  final List<Widget> controls;
  @override
  State<_StudioStrip> createState() => _StudioStripState();
}

class _StudioStripState extends State<_StudioStrip> {
  final _scroll = ScrollController(keepScrollOffset: false);
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final controlWidth = widget.cellWidth != null && box.maxWidth.isFinite
            ? box.maxWidth /
                  math.max(1, (box.maxWidth / widget.cellWidth!).floor())
            : 0.0;
        return ScrollConfiguration(
          behavior: behavior.copyWith(
            dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
            scrollbars: false,
          ),
          child: Scrollbar(
            controller: _scroll,
            thickness: 3,
            radius: const Radius.circular(2),
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(
                horizontal: widget.cellWidth != null ? 0 : 5,
                vertical: 4,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in widget.controls)
                    if (controlWidth > 0)
                      SizedBox(width: controlWidth, child: item)
                    else
                      item,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
