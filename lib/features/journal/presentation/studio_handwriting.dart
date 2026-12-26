part of 'creative_editor.dart';

const _recognition = MethodChannel('hds/journal/ink');

class _InkRow {
  _InkRow(this.bounds);
  Rect bounds;
  final lines = <List<List<num>>>[];
}

// Retain writing order within a line, including dots, accents and crossbars.
List<_InkRow> _inkRows(List<List<List<num>>> strokes, double pitch) {
  final rows = <_InkRow>[];
  for (final line in strokes) {
    if (line.isEmpty) continue;
    final rect = _inkBounds(line);
    final previous = rows.lastOrNull;
    final old = previous?.bounds;
    final threshold = math.max(pitch * .72, (old?.height ?? 0) * .72);
    final newLine =
        old == null ||
        (rect.top > old.bottom + pitch * .15) ||
        (rect.center.dy - old.center.dy > threshold &&
            rect.left < old.right &&
            rect.top > old.center.dy);
    if (newLine) rows.add(_InkRow(rect));
    rows.last.lines.add(line);
    rows.last.bounds = rows.last.bounds.expandToInclude(rect);
  }
  return rows;
}

class _Handwriting {
  String language = 'id';
  bool correct = true, loading = false;
  int generation = 0;
  int? reading;
  bool failed = false;
  final choices = <String, List<String>>{};
  Timer? pause;
  String? page;
  final ids = <String>[];
  final samples = <List<List<num>>>[];
  void reset() {
    generation++;
    reading = null;
    choices.clear();
    failed = false;
    pause?.cancel();
    page = null;
    samples.clear();
    ids.clear();
  }
}

Future<String> _spell(String raw, String lang) async {
  try {
    final results = await DefaultSpellCheckService()
        .fetchSpellCheckSuggestions(
          lang == 'id' ? const Locale('id', 'ID') : const Locale('en', 'US'),
          raw,
        )
        .timeout(const Duration(milliseconds: 700));
    if (results == null) return raw;
    var value = raw;
    for (final span in results.reversed) {
      final word = span.range.textInside(raw);
      final proposal = span.suggestions.firstOrNull;
      if (proposal == null ||
          proposal.isEmpty ||
          word.length < 3 ||
          word != word.toLowerCase()) {
        continue;
      }
      if ((proposal.length - word.length).abs() > 1) continue;
      value = value.replaceRange(span.range.start, span.range.end, proposal);
    }
    return value;
  } catch (_) {
    return raw;
  }
}

extension _WritingTools on _CreativeEditorScreenState {
  Future<void> _prepareWriting([String? language]) async {
    if (_hand.loading) return;
    final lang = language ?? _hand.language;
    _hand.reset();
    final request = _hand.generation;
    _refreshTools(() => _hand.loading = true);
    try {
      final ready = await _recognition
          .invokeMethod<bool>('prepare', {'language': lang})
          .timeout(const Duration(minutes: 2));
      if (!mounted || request != _hand.generation || _closing) return;
      if (ready != true) {
        _message('Handwriting model unavailable. Connect and try again.');
        return;
      }
      _hand.language = lang;
      _ruler = false;
      _switchTool('Handwriting');
    } catch (_) {
      if (mounted && !_closing && request == _hand.generation) {
        _message('Connect to download the handwriting model, then try again.');
      }
    } finally {
      if (mounted) _refreshTools(() => _hand.loading = false);
    }
  }

  void _queueWord(JournalMap stroke) {
    final page = _doc.pages[_pageIndex]['id'] as String;
    if (page != _hand.page) _hand.reset();
    _hand.page = page;
    _hand.ids.add(stroke['id'] as String);
    final time = DateTime.now().millisecondsSinceEpoch;
    final points = stroke['points'] as List;
    _hand.samples.add([
      for (final (i, p) in points.indexed)
        [p[0], p[1], i < _liveInk.times.length ? _liveInk.times[i] : time + i],
    ]);
    _scheduleWord();
  }

  void _scheduleWord() {
    _hand.pause?.cancel();
    if (_hand.ids.isEmpty) return;
    final index = ++_hand.generation;
    _hand.pause = Timer(
      const Duration(milliseconds: 850),
      () => _readWord(index),
    );
  }

  Future<void> _readWord(int request) async {
    bool valid() =>
        mounted &&
        !_closing &&
        _hand.generation == request &&
        _pen == 'Handwriting' &&
        _mode == 'Draw' &&
        _doc.pages[_pageIndex]['id'] == _hand.page;
    if (!valid() ||
        _liveInk.pointer != null ||
        _hand.samples.isEmpty ||
        _hand.reading == request) {
      return;
    }
    _hand.pause?.cancel();
    _refreshTools(() => _hand.reading = request);
    final ids = _hand.ids.toSet();
    final rows = _inkRows(_hand.samples, _autoLines ? _lineStep : _typeSize);
    final converted = <JournalMap>[];
    final choices = <String, List<String>>{};
    var failed = false;
    try {
      for (final row in rows) {
        if (!valid()) return;
        // ML Kit expects one line per request. Shift the writing into positive
        // coordinates, including strokes far to the left of the whiteboard.
        final rect = row.bounds;
        final results = await _recognition
            .invokeListMethod<String>('read', {
              'language': _hand.language,
              'lines': [
                for (final line in row.lines)
                  [
                    for (final p in line)
                      [p[0] - rect.left + 2, p[1] - rect.top + 2, p[2]],
                  ],
              ],
            })
            .timeout(const Duration(seconds: 8));
        if (!valid()) return;
        final alternatives = <String>{
          for (final choice in results ?? const <String>[])
            if (choice.trim().isNotEmpty) choice.trim(),
        };
        if (alternatives.isEmpty) throw const FormatException();
        final raw = alternatives.first;
        final value = _hand.correct ? await _spell(raw, _hand.language) : raw;
        if (!valid()) return;
        final size = _sizeOf(_doc.pages[_pageIndex]);
        final at = _infinite
            ? rect.topLeft
            : Offset(
                rect.left.clamp(0.0, math.max(0.0, size.width - 98)),
                rect.top.clamp(0.0, math.max(0.0, size.height - 60)),
              );
        final id = journalId();
        final element = <String, dynamic>{
          'id': id,
          'type': 'text',
          'text': value,
          'rotation': 0.0,
          'align': 'Left',
          'ink': _darkPaper ? 0xffffffff : 0xff222222,
          'x': at.dx,
          'y': at.dy,
          ..._textPreset(at, text: value),
          'autoWidth': true,
        };
        final ctrl = RunController(value, element);
        _measureText(element, ctrl);
        ctrl.dispose();
        // Keep recognized lines compact without scaling the handwriting.
        converted.add(element);
        final options = {value, ...alternatives}.toList();
        if (options.length > 1) choices[id] = options;
      }
      if (!valid()) return;
      final sources = _objects(
        _doc.pages[_pageIndex],
        'strokes',
      ).where((s) => ids.contains(s['id']));
      if (sources.length != ids.length || converted.isEmpty) return;
      _lastElement = converted.last['id'];
      _editPage((paper) {
        _objects(paper, 'strokes').removeWhere((s) => ids.contains(s['id']));
        _objects(paper, 'elements').addAll(converted);
      });
    } catch (_) {
      if (valid()) {
        failed = true;
        _message('Your ink was kept. Tap Retry to recognize it again.');
      }
    } finally {
      if (mounted && request == _hand.generation) {
        _refreshTools(() {
          if (failed) {
            _hand.reading = null;
            _hand.failed = true;
          } else {
            _hand.reset();
            _hand.choices.addAll(choices);
          }
        });
      }
    }
  }

  Future<void> _alternatives() async {
    final request = _hand.generation;
    final choices = Map.of(_hand.choices);
    final replacement = await showModalBottomSheet<(String, String)>(
      context: _toolContext,
      showDragHandle: true,
      backgroundColor: homeGlass,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final entry in choices.entries) ...[
              for (final text in entry.value)
                ListTile(
                  title: Text(text, style: const TextStyle(color: hdsInk)),
                  trailing: _element(entry.key)?['text'] == text
                      ? const Icon(Icons.check, color: homeHighlight)
                      : null,
                  onTap: () => Navigator.pop(c, (entry.key, text)),
                ),
              if (entry.key != choices.keys.last) const Divider(color: hdsLine),
            ],
          ],
        ),
      ),
    );
    if (!mounted ||
        replacement == null ||
        _closing ||
        _hand.generation != request) {
      return;
    }
    final (id, word) = replacement;
    final current = _element(id);
    if (current == null ||
        current['text'] == word ||
        current['locked'] == true) {
      return;
    }
    _editElement(id, (e) {
      e['text'] = word;
      final ctrl = RunController(word, e);
      _measureText(e, ctrl);
      ctrl.dispose();
    });
  }

  Widget _textTools({required bool gesture}) => Material(
    key: const ValueKey('journal-toolbar'),
    color: homeGlass,
    child: Row(
      children: [
        Expanded(
          child: Center(
            child: _StudioStrip(
              controls: [
                _tool(
                  gesture ? 'Handwriting' : 'Type',
                  gesture ? Icons.gesture : Icons.text_fields,
                  _moreTools,
                  selected: true,
                ),
                IconButton(
                  tooltip: 'Text color',
                  icon: _swatch(
                    _typeInk ?? (_darkPaper ? 0xffffffff : 0xff222222),
                  ),
                  onPressed: () async {
                    final v = await _studioInkColor(
                      'Text color',
                      _typeInk ?? (_darkPaper ? 0xffffffff : 0xff222222),
                    );
                    if (mounted && v != null) _refreshTools(() => _typeInk = v);
                  },
                ),
                TextButton(
                  onPressed: () async {
                    final v = await journalSizeSheet(_toolContext, _typeSize);
                    if (mounted && v != null) {
                      _refreshTools(() => _typeSize = v);
                    }
                  },
                  child: Text(
                    '${_typeSize.round()}',
                    style: const TextStyle(color: hdsInk, fontSize: 17),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    final v = await journalFontSheet(_toolContext, _typeFont);
                    if (mounted && v != null) {
                      _refreshTools(() => _typeFont = v);
                    }
                  },
                  child: Text(
                    'Aa',
                    style: TextStyle(
                      color: hdsInk,
                      fontFamily: journalFont(_typeFont),
                      fontSize: 19,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
                if (gesture) ...[
                  if (_hand.ids.isNotEmpty)
                    IconButton(
                      tooltip: _hand.failed ? 'Retry' : 'Convert now',
                      onPressed: _hand.reading == _hand.generation
                          ? null
                          : () => _readWord(_hand.generation),
                      icon: Icon(
                        _hand.failed ? Icons.refresh : Icons.done_rounded,
                        color: homeHighlight,
                      ),
                    ),
                  if (_hand.choices.isNotEmpty)
                    IconButton(
                      tooltip: 'Other readings',
                      onPressed: _alternatives,
                      icon: const Icon(
                        Icons.text_snippet_outlined,
                        color: homeHighlight,
                      ),
                    ),
                  TextButton(
                    onPressed: () =>
                        _prepareWriting(_hand.language == 'id' ? 'en' : 'id'),
                    child: Text(
                      _hand.language.toUpperCase(),
                      style: const TextStyle(color: hdsInk),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Autocorrect',
                    isSelected: _hand.correct,
                    onPressed: () =>
                        _refreshTools(() => _hand.correct = !_hand.correct),
                    icon: Icon(
                      Icons.spellcheck,
                      color: _hand.correct ? homeHighlight : hdsMuted,
                    ),
                  ),
                ],
                if (_lined) _lineButton(),
                _tool(
                  'Object',
                  Icons.highlight_alt,
                  () => _switchTool('Object'),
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
  Widget _lineButton() => IconButton(
    tooltip: 'Auto layout on lines',
    isSelected: _autoLines,
    onPressed: _toggleLines,
    icon: Icon(
      Icons.format_line_spacing,
      color: _autoLines ? homeHighlight : hdsInk,
    ),
  );
}
