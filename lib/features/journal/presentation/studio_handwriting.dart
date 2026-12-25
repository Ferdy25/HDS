part of 'creative_editor.dart';

const _recognition = MethodChannel('hds/journal/ink');

class _Handwriting {
  String language = 'id';
  bool correct = true, loading = false;
  int generation = 0;
  Timer? pause;
  String? page;
  final ids = <String>[];
  final samples = <List<List<num>>>[];
  void reset() {
    generation++;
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
      if (!mounted ||
          request != _hand.generation ||
          ready != true ||
          _closing) {
        return;
      }
      _hand.language = lang;
      _ruler = false;
      _switchTool('Handwriting');
    } catch (_) {
      if (mounted && !_closing) {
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
    if (!valid() || _liveInk.pointer != null) return;
    try {
      final results = await _recognition
          .invokeListMethod<String>('read', {
            'language': _hand.language,
            'lines': _hand.samples,
          })
          .timeout(const Duration(seconds: 8));
      if (!valid()) return;
      var value = results?.firstOrNull?.trim() ?? '';
      if (value.isEmpty) throw const FormatException();
      if (_hand.correct) value = await _spell(value, _hand.language);
      if (!valid()) return;
      final ids = _hand.ids.toSet();
      final page = _doc.pages[_pageIndex];
      final sources = _objects(
        page,
        'strokes',
      ).where((s) => ids.contains(s['id']));
      if (sources.length != ids.length) return;
      final pts = _hand.samples.expand((s) => s).map(_sample);
      final x = pts.map((p) => p.dx).reduce(math.min);
      final y = pts.map((p) => p.dy).reduce(math.min);
      final at = _infinite
          ? Offset(x, y)
          : Offset(
              math.min(x, _sizeOf(page).width - 98),
              math.min(y, _sizeOf(page).height - 60),
            );
      final style = _textPreset(at, text: value);
      final measure = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            fontFamily: journalFont(_typeFont),
            fontSize: _typeSize,
            height: _number(style, 'lineHeight', 1.25),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: math.max(10.0, _number(style, 'w', 100) - 18));
      style['h'] = measure.height + 22;
      style['w'] = math.min(
        _number(style, 'w', 100),
        math.max(85, measure.width + 24),
      );
      measure.dispose();
      final id = journalId();
      _lastElement = id;
      _editPage((paper) {
        _objects(paper, 'strokes').removeWhere((s) => ids.contains(s['id']));
        _objects(paper, 'elements').add({
          'id': id,
          'type': 'text',
          'text': value,
          'rotation': 0.0,
          'align': 'Left',
          'ink': _darkPaper ? 0xffffffff : 0xff222222,
          'x': at.dx,
          'y': at.dy,
          ...style,
        });
      });
    } catch (_) {
      if (valid()) _message('Could not read this line. Your ink was kept.');
    } finally {
      if (request == _hand.generation) _hand.reset();
    }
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
    onPressed: () => _editPage((p) => p['autoLines'] = !_autoLines),
    icon: Icon(
      Icons.format_line_spacing,
      color: _autoLines ? homeHighlight : hdsInk,
    ),
  );
}
