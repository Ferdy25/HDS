import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'journal_fonts.dart';

class NoteListInput extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue value,
  ) {
    final pos = value.selection.extentOffset;
    if (pos <= 0 ||
        pos > value.text.length ||
        !value.selection.isCollapsed ||
        value.text[pos - 1] != '\n' ||
        value.text.length != oldValue.text.length + 1 ||
        oldValue.selection.extentOffset != pos - 1 ||
        !value.composing.isCollapsed) {
      return value;
    }
    final start = pos <= 1 ? 0 : value.text.lastIndexOf('\n', pos - 2) + 1;
    final line = value.text.substring(start, pos - 1);
    final match = RegExp(r'^(\s*)([-•]|(\d+)\.) (.*)$').firstMatch(line);
    if (match == null) {
      return value;
    }
    final n = int.tryParse(match[3] ?? '');
    final prefix = match[4]!.trim().isEmpty
        ? ''
        : '${match[1]}${n == null ? match[2] : "${n + 1}."} ';
    final from = prefix.isEmpty ? start : pos;
    return TextEditingValue(
      text: value.text.replaceRange(from, pos, prefix),
      selection: TextSelection.collapsed(offset: from + prefix.length),
    );
  }
}

// UTF-16 offsets follow TextSelection. Only non-default runs are persisted.
typedef Runs = List<Map<String, dynamic>>;
Runs readRuns(dynamic raw) => [
  for (final r in raw as List? ?? const [])
    if (r is Map && r['a'] is int && r['b'] is int && r['style'] is Map)
      Map<String, dynamic>.from(r),
];
Map<String, dynamic> markAt(Runs runs, int i) {
  for (final r in runs) {
    if (i >= r['a'] && i < r['b']) return Map<String, dynamic>.from(r['style']);
  }
  return {};
}

Color _runHighlight(Color marker, Color ink) {
  final light = ink.computeLuminance() + .05;
  final backdrop = light > .229 ? Colors.black : Colors.white;
  for (var i = 16; i > 0; i--) {
    final bg = Color.alphaBlend(marker.withValues(alpha: i * .04), backdrop);
    final ratio = (bg.computeLuminance() + .05) / light;
    if (ratio >= 4.5 || ratio <= 1 / 4.5) return bg;
  }
  return backdrop;
}

TextSpan richRuns(
  String text,
  TextStyle base,
  Runs runs, {
  int from = 0,
  bool dark = false,
  double factor = 1,
}) {
  final parts = <InlineSpan>[];
  int cursor = from;
  final limit = from + text.length;
  for (final r in runs) {
    final a = (r['a'] as int).clamp(cursor, limit),
        b = (r['b'] as int).clamp(a, limit);
    if (b <= a) continue;
    if (a > cursor) {
      parts.add(TextSpan(text: text.substring(cursor - from, a - from)));
    }
    final m = r['style'] as Map;
    final value = text.substring(a - from, b - from);
    // Journal inline highlighting is local to a run. Existing plain text and
    // Quick Notes without an explicit highlight keep their original style.
    final ink = m['ink'] is int ? Color(m['ink']) : base.color;
    final marker = m['markInk'] is int && m['markInk'] != 0
        ? Color(m['markInk'])
        : null;
    final style = base.copyWith(
      backgroundColor: marker == null
          ? null
          : _runHighlight(marker, ink ?? Colors.black),
      fontFamily: m['font'] != null ? journalFont(m['font']) : base.fontFamily,
      fontFamilyFallback: const ['HdsSans'],
      letterSpacing: (m['spacing'] as num?)?.toDouble(),
      fontSize: m['size'] == null
          ? null
          : (m['size'] as num).toDouble() * factor,
      fontWeight: m['bold'] == null
          ? null
          : m['bold'] == true
          ? FontWeight.bold
          : FontWeight.normal,
      fontStyle: m['italic'] == null
          ? null
          : m['italic'] == true
          ? FontStyle.italic
          : FontStyle.normal,
      color: m['ink'] is int ? Color(m['ink']) : null,
      decoration: m.containsKey('underline') || m.containsKey('strike')
          ? TextDecoration.combine([
              if (m['underline'] ??
                  base.decoration?.contains(TextDecoration.underline) ??
                  false)
                TextDecoration.underline,
              if (m['strike'] ??
                  base.decoration?.contains(TextDecoration.lineThrough) ??
                  false)
                TextDecoration.lineThrough,
            ])
          : null,
    );
    parts.add(
      m['code'] == true
          ? syntaxSpan(value, style, dark)
          : TextSpan(text: value, style: style),
    );
    cursor = b;
    if (cursor == limit) break;
  }
  if (cursor < limit) parts.add(TextSpan(text: text.substring(cursor - from)));
  return TextSpan(style: base, children: parts);
}

class RunController extends TextEditingController {
  RunController(String text, Map<String, dynamic> data) : super(text: text) {
    restore(data);
  }
  Runs runs = [];
  Map<String, dynamic>? _typingStyle;
  void restore(Map<String, dynamic> data) {
    runs = readRuns(data['runs']);
    _typingStyle = null;
    if (data['type'] == 'code' && !data.containsKey('runs')) {
      // Existing standalone code elements have an implicit code range.
      if (text.isNotEmpty) {
        _replace(0, text.length, text.length, {'code': true}, merge: true);
      }
      _typingStyle = {'code': true};
    }
  }

  Map<String, dynamic> get active =>
      _typingStyle ??
      markAt(
        runs,
        selection.isValid
            ? (selection.isCollapsed && selection.start > 0
                  ? selection.start - 1
                  : selection.start)
            : text.length - 1,
      );
  void _replace(
    int a,
    int b,
    int count,
    Map<String, dynamic> mark, {
    bool merge = false,
  }) {
    final moved = count - (b - a);
    final list = <Map<String, dynamic>>[];
    void add(int start, int end, Map style) {
      if (start >= end || style.isEmpty) return;
      if (list.isNotEmpty &&
          list.last['b'] == start &&
          mapEquals(list.last['style'] as Map, style)) {
        list.last['b'] = end;
        return;
      }
      list.add({
        'a': start,
        'b': end,
        'style': Map<String, dynamic>.from(style),
      });
    }

    for (final r in runs) {
      if (r['a'] < a) add(r['a'], (r['b'] as int).clamp(0, a), r['style']);
    }
    if (merge) {
      int pos = a;
      for (final r in runs) {
        final start = (r['a'] as int).clamp(pos, b),
            end = (r['b'] as int).clamp(start, b);
        if (start >= end) continue;
        add(pos, start, mark);
        add(start, end, {...r['style'] as Map, ...mark});
        pos = end;
      }
      add(pos, b, mark);
    } else {
      add(a, a + count, mark);
    }
    for (final r in runs) {
      if (r['b'] > b) {
        add(
          (r['a'] as int).clamp(b, r['b'] as int) + moved,
          r['b'] + moved,
          r['style'],
        );
      }
    }
    runs = list;
  }

  // A notebook element is one block. A quick note consists of paragraphs.
  // Formatting the block never moves the caret or selects text on screen.
  void formatBlock(String key, dynamic next, {bool paragraph = false}) {
    if (text.isEmpty ||
        (selection.isValid && !selection.isCollapsed) ||
        key == 'code') {
      mark(key, next);
      return;
    }
    final cursor = selection.isValid ? selection.start : text.length;
    var a = 0, b = text.length;
    if (paragraph && selection.isValid) {
      a = cursor == 0 ? 0 : text.lastIndexOf('\n', cursor - 1) + 1;
      final end = text.indexOf('\n', cursor);
      if (end != -1) b = end;
    }
    final style = {key: next};
    if (b > a) _replace(a, b, b - a, style, merge: true);
    _typingStyle = {...active, ...style};
    notifyListeners();
  }

  void mark(String key, dynamic next) {
    final style = {key: next};
    if (!selection.isValid || selection.isCollapsed) {
      _typingStyle = {...active, ...style};
    } else {
      _replace(
        selection.start,
        selection.end,
        selection.end - selection.start,
        style,
        merge: true,
      );
      _typingStyle = null;
    }
    notifyListeners();
  }

  @override
  set value(TextEditingValue v) {
    final before = text, after = v.text;
    if (before != after) {
      var a = 0;
      final cap =
          selection.isValid &&
              v.selection.isValid &&
              selection.start <= v.selection.end
          ? selection.start
          : before.length;
      while (a < cap &&
          a < before.length &&
          a < after.length &&
          before.codeUnitAt(a) == after.codeUnitAt(a)) {
        a++;
      }
      int b = before.length, c = after.length;
      while (b > a &&
          c > a &&
          before.codeUnitAt(b - 1) == after.codeUnitAt(c - 1)) {
        b--;
        c--;
      }
      final style =
          _typingStyle ??
          markAt(
            runs,
            b > a
                ? a
                : a == 0
                ? 0
                : a - 1,
          );
      _replace(a, b, c - a, style);
      if (c > a) _typingStyle = style;
    } else if (v.selection.isValid &&
        v.selection != selection &&
        before.isNotEmpty) {
      _typingStyle = null;
    }
    super.value = v;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) => richRuns(
    text,
    style ?? const TextStyle(),
    runs,
    dark: (style?.color?.computeLuminance() ?? 0) > .45,
  );
}

class StyledNoteController extends RunController {
  StyledNoteController(String body, Map<String, dynamic> data)
    : super(body, data) {
    load(data);
  }
  bool get codeMode => active['code'] == true;
  bool darkCode = false;
  List<int> formats = [];
  void load(Map<String, dynamic> data) {
    restore(data);
    if (data['code'] == true) {
      // Preserve legacy whole-note code as character ranges before the first edit.
      if (text.isNotEmpty) {
        _replace(0, text.length, text.length, {'code': true}, merge: true);
      }
      _typingStyle = {'code': true};
    }
    darkCode =
        Color(data['color'] as int? ?? 0xffffffff).computeLuminance() < .28;
    formats = (data['paragraphs'] as List? ?? const [])
        .whereType<int>()
        .toList();
    if (formats.isEmpty) {
      formats.add(0);
    }
  }

  int get currentLine => selection.isValid
      ? '\n'.allMatches(text.substring(0, selection.start)).length
      : 0;
  int get styleCode => currentLine < formats.length ? formats[currentLine] : 0;
  void applyStyle(int tag) {
    final last = selection.isValid
        ? '\n'.allMatches(text.substring(0, selection.end)).length
        : currentLine;
    while (formats.length <= last) {
      formats.add(0);
    }
    final current = styleCode;
    for (var i = currentLine; i <= last; i++) {
      if (tag < 4) {
        formats[i] = (formats[i] & ~3) | tag;
      } else {
        formats[i] = (current & tag) == 0
            ? formats[i] | tag
            : formats[i] & ~tag;
      }
    }
    notifyListeners();
  }

  void changed(String oldText) {
    final delta =
        '\n'.allMatches(text).length - '\n'.allMatches(oldText).length;
    final line = currentLine;
    if (delta == 0) {
      return;
    }
    while (formats.length <= '\n'.allMatches(oldText).length) {
      formats.add(0);
    }
    if (delta > 0) {
      final at = (line - delta + 1).clamp(0, formats.length).toInt();
      formats.insertAll(
        at,
        List.filled(delta, at > 0 ? formats[at - 1] & ~3 : 0),
      );
    } else {
      final at = (line + 1).clamp(0, formats.length).toInt();
      formats.removeRange(at, (at - delta).clamp(at, formats.length).toInt());
    }
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (withComposing &&
        value.isComposingRangeValid &&
        !value.composing.isCollapsed) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    return noteParagraphSpan(
      text,
      style ?? const TextStyle(),
      runs,
      formats,
      dark: darkCode,
    );
  }
}

// Editor, home preview and library all use the same paragraph/run renderer.
TextSpan noteParagraphSpan(
  String body,
  TextStyle base,
  Runs runs,
  List<int> formats, {
  bool dark = false,
  double factor = 1,
}) {
  var offset = 0;
  final lines = body.split('\n');
  return TextSpan(
    style: base,
    children: List.generate(lines.length, (i) {
      final flags = i < formats.length ? formats[i] : 0;
      final heading = flags & 3;
      final value = lines[i] + (i + 1 < lines.length ? '\n' : '');
      final from = offset;
      offset += value.length;
      return richRuns(
        value,
        base.copyWith(
          fontSize: heading == 1
              ? 28 * factor
              : heading == 2
              ? 22 * factor
              : base.fontSize,
          fontWeight: heading != 0 || (flags & 4) != 0
              ? FontWeight.bold
              : FontWeight.normal,
          fontStyle: (flags & 8) != 0 ? FontStyle.italic : FontStyle.normal,
          decoration: (flags & 16) != 0
              ? TextDecoration.underline
              : TextDecoration.none,
        ),
        runs,
        from: from,
        dark: dark,
        factor: factor,
      );
    }),
  );
}

TextSpan notePreviewSpan(
  String text,
  Map<String, dynamic> data,
  TextStyle style, {
  double factor = .65,
  bool dark = false,
}) {
  final body = data['body'] as String? ?? '';
  final ctrl = StyledNoteController(body, data);
  try {
    if (body.trim().isEmpty && text.isNotEmpty) {
      return TextSpan(text: text, style: style);
    }
    final tail = text.startsWith(body) ? text.substring(body.length) : '';
    return TextSpan(
      style: style,
      children: [
        noteParagraphSpan(
          body,
          style,
          ctrl.runs,
          ctrl.formats,
          dark: dark,
          factor: factor,
        ),
        if (tail.isNotEmpty) TextSpan(text: tail),
      ],
    );
  } finally {
    ctrl.dispose();
  }
}

const notePapers = [
  0xFFFFF6EE,
  0xFFF7D6C9,
  0xFFF4ADAA,
  0xFFFFBA8A,
  0xFFFFF7B0,
  0xFFE2F5CC,
  0xFFBCE6DA,
  0xFFCADEEF,
  0xFFDACBF4,
  0xFF232327,
];
const paperNames = ['Plain', 'Pasta', 'Orchard', 'Sunset', 'Mountains'];

class NotePaper extends CustomPainter {
  const NotePaper(this.theme);
  final int theme;
  @override
  void paint(Canvas canvas, Size size) {
    if (theme == 0 || size.isEmpty) {
      return;
    }
    final w = size.width, h = size.height;
    final brush = Paint()..isAntiAlias = true;
    void disk(double x, double y, double r, int color) {
      brush
        ..style = PaintingStyle.fill
        ..color = Color(color);
      canvas.drawCircle(Offset(x * w, y * h), w * r, brush);
    }

    void ridge(double base, double bend, int color) {
      final path = Path()
        ..moveTo(0, h)
        ..lineTo(0, h * base)
        ..cubicTo(
          w * .3,
          h * (base - bend),
          w * .61,
          h * (base + bend),
          w,
          h * (base - .04),
        )
        ..lineTo(w, h)
        ..close();
      canvas.drawPath(
        path,
        brush
          ..style = PaintingStyle.fill
          ..color = Color(color),
      );
    }

    if (theme == 1) {
      disk(.2, .92, .16, 0xFFED9660);
      disk(.8, .9, .13, 0xFFE9A474);
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .012
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFFFF4E6);
      for (var i = 0; i < 14; i++) {
        final d = i * w * .014;
        canvas.drawPath(
          Path()
            ..moveTo(-8, h * .83 + d)
            ..cubicTo(
              w * .21,
              h * .75 + d,
              w * .3,
              h * .98 - d,
              w * .5,
              h * .87 + d,
            )
            ..cubicTo(
              w * .75,
              h * .78 + d,
              w * .79,
              h * .94 - d,
              w * 1.06,
              h * .83 + d,
            ),
          brush,
        );
      }
      for (var i = 0; i < 2; i++) {
        canvas.drawPath(
          Path()
            ..moveTo(w * (.51 + i * .05), h * .87)
            ..cubicTo(
              w * .47,
              h * .7,
              w * .69,
              h * .67,
              w * (.65 + i * .035),
              h * .55,
            ),
          brush,
        );
      }
      canvas.save();
      canvas.translate(w * .79, h * .54);
      canvas.rotate(.69);
      brush.strokeWidth = w * .022;
      for (var i = 0; i < 4; i++) {
        final dx = (i - 1.5) * w * .052;
        canvas.drawPath(
          Path()
            ..moveTo(dx, w * .21)
            ..lineTo(dx, 0)
            ..quadraticBezierTo(dx, -w * .088, 0, -w * .1),
          brush,
        );
      }
      canvas.drawLine(
        Offset(0, -w * .1),
        Offset(0, -w * .55),
        brush..strokeWidth = w * .05,
      );
      canvas.restore();
      ridge(.91, .03, 0xFF497696);
      ridge(.98, .05, 0xFF366482);
    } else if (theme == 2) {
      disk(.2, .81, .16, 0xFF648657);
      disk(.35, .84, .1, 0xFF9DAD55);
      disk(.17, .77, .033, 0xFFDC8136);
      ridge(.88, .11, 0xFFE2A653);
      ridge(.95, -.13, 0xFF8C5239);
    } else if (theme == 3) {
      for (var i = 0; i < 4; i++) {
        disk(
          .74,
          .84,
          .3 - i * .063,
          [0xFFEE9164, 0xFFF2AC7C, 0xFFFFC492, 0xFFFFE3BE][i],
        );
      }
      ridge(.86, .03, 0xFF709CAB);
      ridge(.93, -.04, 0xFF42677C);
    } else {
      disk(.22, .79, .1, 0xFFFFDC9E);
      ridge(.83, -.35, 0xFF778DB2);
      ridge(.89, .29, 0xFF4D6A91);
      ridge(.96, -.18, 0xFF2D435B);
    }
  }

  @override
  bool shouldRepaint(NotePaper oldDelegate) => oldDelegate.theme != theme;
}

final _tokens = RegExp(
  r'''(//[^\n]*|#[^\n]*|--[ \t][^\n]*|/\*[\s\S]*?\*/)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|(\b(?:class|const|let|def|import|from|return|print|for|in|if|else|while|function|final|var|void|int|bool|String|double|as|async|await|new|public|private|static|true|false|null|None|try|catch|except|throw|break|continue|switch|case|default|fun|val|select|where|insert|into|join|group|by|order|update|and|or|not|extends|enum|export|type|func|struct|package)\b)|(\b\d+(?:\.\d+)?\b)|([a-z_]\w*(?=\())''',
  caseSensitive: false,
);
TextSpan syntaxSpan(String source, TextStyle style, bool dark) {
  final palette = dark
      ? const [0xffb2bdcd, 0xff91ebad, 0xffffb46c, 0xff80c9ff, 0xffd9afff]
      : const [0xff46535f, 0xff005522, 0xff812003, 0xff053488, 0xff53218c];
  final spans = <TextSpan>[];
  var start = 0;
  for (final m in _tokens.allMatches(source)) {
    if (m.start > start) {
      spans.add(TextSpan(text: source.substring(start, m.start)));
    }
    final group = List.generate(
      5,
      (i) => i,
    ).firstWhere((i) => m.group(i + 1) != null);
    spans.add(
      TextSpan(
        text: m.group(0),
        style: TextStyle(color: Color(palette[group])),
      ),
    );
    start = m.end;
  }
  spans.add(TextSpan(text: source.substring(start)));
  return TextSpan(
    style: style.copyWith(fontFamily: 'HdsMono'),
    children: spans,
  );
}

/// Android and browsers report offsets in UTF-16, like TextSelection.
TextEditingValue insertSpeech(TextEditingValue previous, String speech) {
  final original = previous.text;
  final selection = previous.selection;
  final text = speech.trim();
  if (text.isEmpty) return previous;
  final valid = selection.isValid && selection.end <= original.length;
  final a = valid ? selection.start : original.length;
  final b = valid ? selection.end : original.length;
  final left = original.substring(0, a);
  final right = original.substring(b);
  final spaceLeft =
      left.isNotEmpty &&
      !RegExp(r'[\s(\[{/\-]$').hasMatch(left) &&
      !RegExp(r'^[,.;!?:)\]}]').hasMatch(text);
  final spaceRight =
      right.isNotEmpty && !RegExp(r'^[\s,.;!?:)\]}/\-]').hasMatch(right);
  final replacement = '${spaceLeft ? " " : ""}$text${spaceRight ? " " : ""}';
  return TextEditingValue(
    text: original.replaceRange(a, b, replacement),
    selection: TextSelection.collapsed(offset: a + replacement.length),
  );
}
