import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class NoteListInput extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue value,
  ) {
    final pos = value.selection.extentOffset;
    if (pos <= 0 ||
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

class StyledNoteController extends TextEditingController {
  StyledNoteController(String body, Map<String, dynamic> data)
    : super(text: body) {
    load(data);
  }
  bool codeMode = false;
  bool darkCode = false;
  List<int> formats = [];
  void load(Map<String, dynamic> data) {
    codeMode = data['code'] == true;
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
    if (codeMode) {
      return syntaxSpan(text, style ?? const TextStyle(), darkCode);
    }
    final lines = text.split('\n');
    return TextSpan(
      style: style,
      children: List.generate(lines.length, (i) {
        final code = i < formats.length ? formats[i] : 0;
        final heading = code & 3;
        return TextSpan(
          text: lines[i] + (i + 1 < lines.length ? '\n' : ''),
          style: TextStyle(
            fontSize: heading == 1
                ? 28
                : heading == 2
                ? 22
                : style?.fontSize,
            fontWeight: heading != 0 || (code & 4) != 0
                ? FontWeight.bold
                : FontWeight.normal,
            fontStyle: (code & 8) != 0 ? FontStyle.italic : FontStyle.normal,
            decoration: (code & 16) != 0
                ? TextDecoration.underline
                : TextDecoration.none,
          ),
        );
      }),
    );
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
    style: style.copyWith(fontFamily: 'monospace'),
    children: spans,
  );
}
