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
  int preparation = 0;
  String? problem;
  // A failed manager lookup does not prove a previously installed model
  // cannot recognize ink. Allow one direct recognition before requiring retry.
  String? cachedAttempt;

  void leaveTool() {
    preparation++;
    loading = false;
    problem = null;
    cachedAttempt = null;
    reset();
  }

  int? reading;
  bool failed = false;
  final choices = <String, List<String>>{};
  Timer? pause;
  String? page;
  String? historyGroup;
  final ids = <String>[];
  final samples = <List<List<num>>>[];
  void reset() {
    generation++;
    reading = null;
    choices.clear();
    failed = false;
    pause?.cancel();
    page = null;
    historyGroup = null;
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
    final lang = language ?? _hand.language;
    if (_mode != 'Draw' || _pen != 'Handwriting') {
      _switchTool('Handwriting');
    }
    if (_hand.loading && lang == _hand.language) return;
    final request = ++_hand.preparation;
    _hand.pause?.cancel();
    _hand.generation++;
    _refreshTools(() {
      _ruler = false;
      _hand.loading = true;
      _hand.problem = null;
      _hand.cachedAttempt = null;
      _hand.failed = false;
      _hand.language = lang;
      _hand.reading = null;
    });
    String? problem;
    String? cachedAttempt;
    try {
      final ready = await _recognition
          .invokeMethod<bool>('prepare', {'language': lang})
          .timeout(const Duration(minutes: 2));
      if (ready != true) problem = 'Model unavailable';
    } on TimeoutException {
      problem = 'Download timed out';
    } on PlatformException catch (e) {
      final code = e.details is int ? ' (${e.details})' : '';
      final type = e.message;
      final detail = type != null && RegExp(r'^[a-zA-Z0-9_]{1,64}$').hasMatch(type)
          ? ' · $type'
          : '';
      final failure = 'Handwriting · ${e.code}$detail$code';
      problem = switch (e.code) {
        'storage' => 'Free up storage for the model',
        'permission' => 'Android blocked the model download',
        'download' => 'Model download failed$code. Check your connection',
        'manager' || 'check' || 'ink' => null,
        _ => failure,
      };
      if (problem == null) cachedAttempt = failure;
    } catch (_) {
      problem = 'Android handwriting service unavailable';
    }
    if (!mounted || _closing || request != _hand.preparation) return;
    _refreshTools(() {
      _hand.loading = false;
      _hand.problem = problem;
      _hand.cachedAttempt = cachedAttempt;
    });
    if (_mode != 'Draw' || _pen != 'Handwriting') return;
    if (problem != null) _message('$problem. Your ink is safe.');
    if (problem == null && _hand.ids.isNotEmpty && _liveInk.pointer == null) {
      _scheduleWord();
    }
  }

  String _writingGroup() {
    final page = _doc.pages[_pageIndex]['id'] as String;
    if (page != _hand.page) _hand.reset();
    _hand.page = page;
    return _hand.historyGroup ??= journalId();
  }

  void _queueWord(JournalMap stroke) {
    _writingGroup();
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
    if (_hand.loading || _hand.problem != null || _hand.ids.isEmpty) return;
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
        _hand.loading ||
        _hand.problem != null ||
        _liveInk.pointer != null ||
        _hand.samples.isEmpty ||
        _hand.reading == request) {
      return;
    }
    _hand.pause?.cancel();
    _refreshTools(() => _hand.reading = request);
    final ids = _hand.ids.toSet();
    final rows = _inkRows(_hand.samples, _autoLines ? _lineStep : _typeSize);
    final lines = <String>[];
    final rowChoices = <List<String>>[];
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
            .timeout(const Duration(seconds: 20));
        if (!valid()) return;
        _hand.cachedAttempt = null;
        final alternatives = <String>{
          for (final choice in results ?? const <String>[])
            if (choice.trim().isNotEmpty) choice.trim(),
        };
        if (alternatives.isEmpty) throw const FormatException();
        final raw = alternatives.first;
        final value = _hand.correct ? await _spell(raw, _hand.language) : raw;
        if (!valid()) return;
        lines.add(value);
        rowChoices.add({value, ...alternatives}.toList());
      }
      if (!valid()) return;
      final sources = _objects(
        _doc.pages[_pageIndex],
        'strokes',
      ).where((s) => ids.contains(s['id']));
      if (sources.length != ids.length || lines.isEmpty) return;
      // A recognized batch is one paragraph. The physical rows are soft wraps,
      // not explicit Enter characters. Keep alternatives for each row, but
      // replace the entire paragraph so the other recognized words survive.
      final rect = rows.first.bounds;
      final size = _sizeOf(_doc.pages[_pageIndex]);
      final at = _infinite ? rect.topLeft : Offset(
        rect.left.clamp(0.0, math.max(0.0, size.width - 98)),
        rect.top.clamp(0.0, math.max(0.0, size.height - 60)),
      );
      final id = journalId();
      final value = lines.join(' ');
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
      _reflowBlock(element);
      final options = <String>{value};
      for (final (i, alternatives) in rowChoices.indexed) {
        for (final alternative in alternatives) {
          options.add([
            for (final (j, line) in lines.indexed) i == j ? alternative : line,
          ].join(' '));
        }
      }
      if (options.length > 1) choices[id] = options.toList();
      _lastElement = id;
      _editPage((paper) {
        _objects(paper, 'strokes').removeWhere((s) => ids.contains(s['id']));
        _objects(paper, 'elements').add(element);
      }, historyGroup: _hand.historyGroup);
    } on PlatformException catch (e) {
      if (valid()) {
        failed = true;
        final managerError = _hand.cachedAttempt;
        if (managerError != null) {
          _hand.problem = '$managerError · ${e.code}';
        } else if (e.code == 'client' || e.code == 'initialize') {
          _hand.problem = 'Handwriting · ${e.code}';
        } else if (e.code == 'read' || e.code == 'storage') {
          _hand.problem = e.code == 'storage'
              ? 'Free up storage for the model'
              : 'Recognition failed. Check the model';
        } else {
          _message('Ink kept. Try again (${e.code}).');
        }
      }
    } catch (_) {
      if (valid()) {
        failed = true;
        if (_hand.cachedAttempt != null) {
          _hand.problem = _hand.cachedAttempt;
        } else {
          _message('Your ink was kept. Tap Retry to recognize it again.');
        }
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
        final problem = _hand.problem;
        if (failed && problem != null) _message('$problem. Your ink is safe.');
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
      _reflowBlock(e);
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
                    _typeNumber(_typeSize),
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
                  IconButton(
                    tooltip: 'Handwriting thickness',
                    onPressed: () => _quickWidths(_nibFor('Handwriting')),
                    icon: const Icon(Icons.line_weight, color: hdsInk),
                  ),
                  if (_hand.problem != null)
                    IconButton(
                      tooltip: 'Retry model',
                      onPressed: () => _prepareWriting(),
                      icon: const Icon(Icons.refresh, color: homeHighlight),
                    ),
                  if (_hand.ids.isNotEmpty && !_hand.loading && _hand.problem == null)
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
