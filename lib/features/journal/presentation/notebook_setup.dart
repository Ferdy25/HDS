import 'journal_import.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/creative_document.dart';

export 'journal_fonts.dart';

const bookColors = [
  0xff202d48,
  0xff233f37,
  0xff653a50,
  0xffad5427,
  0xff936444,
  0xff8769a1,
  0xffbfe0ed,
  0xfff5d6a9,
  0xfffaf6ef,
  0xff131416,
];
const paperColors = [
  0xfffffcf6,
  0xfff8e2c2,
  0xffc1ebe5,
  0xffc2dff7,
  0xffffd3d7,
  0xffebe2fc,
  0xffe8f3cb,
  0xff242833,
  0xffffffff,
];
const templates = [
  'Blank',
  'Goal planner',
  'Daily routine',
  'Weekly focus',
  'Habit tracker',
  'Monthly goals',
  'Project',
  'Reflections',
];
JournalMap makeBlock(
  String type,
  String text,
  double x,
  double y,
  double w,
  double h, {
  int fill = 0xffffdfa2,
  double size = 20,
}) => {
  'id': journalId(),
  'type': type,
  'text': text,
  'x': x,
  'y': y,
  'w': w,
  'h': h,
  'fill': fill,
  'ink': 0xff25222a,
  'fontSize': size,
  'font': 'Sans',
  'radius': 14.0,
};

class BookSetup {
  String title = '',
      paper = 'Blank',
      template = 'Blank',
      layout = 'Vertical',
      size = 'Standard',
      binding = 'Plain',
      pattern = 'Marble';
  int color = bookColors.first, tint = paperColors.first;
  double longSide = 660;
  bool landscape = false, autoLines = false;
  Uint8List? image;
  JournalMap page() {
    final p = newJournalPage()
      ..addAll({
        'paper': paper,
        'tint': tint,
        'landscape': landscape,
        'infinite': layout == 'Infinite',
        'size': size,
        if (size != 'Device') 'longSide': longSide,
        if (paper == 'Lined' && autoLines) 'autoLines': true,
        'binding': binding,
      });
    if (template != 'Blank') {
      final entries = switch (template) {
        'Goal planner' => ['My goal', 'Actions', 'Milestones', 'Reflection'],
        'Daily routine' => ['Morning', 'Midday', 'Evening', 'Gratitude'],
        'Weekly focus' => [
          'Mon • Tue',
          'Wed • Thu',
          'Fri • Sat',
          'Sun • Review',
        ],
        'Habit tracker' => ['Habit 1', 'Habit 2', 'Habit 3', 'Habit 4'],
        'Monthly goals' => ['Week 1', 'Week 2', 'Week 3', 'Week 4'],
        'Project' => ['Brief', 'Resources', 'To do', 'Delivery'],
        _ => ['Today', 'Wins', 'Lessons', 'Tomorrow'],
      };
      final cards = (p['elements'] as List);
      final width = landscape ? 660.0 : 480.0,
          height = landscape ? 480.0 : 660.0;
      final w = (width - 72) / 2, h = (height - 110) / 2;
      cards.add(
        makeBlock(
          'sticky',
          template,
          30,
          18,
          width - 48,
          46,
          fill: 0xffffd395,
          size: 23,
        )..['bold'] = true,
      );
      for (var i = 0; i < 4; i++) {
        cards.add(
          makeBlock(
            'sticky',
            '${entries[i]}\n${template == 'Habit tracker' ? '□ □ □ □ □ □ □' : ''}',
            30 + (i % 2) * (w + 12),
            76 + (i ~/ 2) * (h + 12),
            w,
            h,
            fill: [0xffffe7de, 0xffe6eed7, 0xffe0eaff, 0xfffeedbf][i],
            size: 17,
          ),
        );
      }
    }
    return p;
  }

  JournalMap cover(String? asset) {
    return newJournalPage()..addAll({
      'cover': true,
      'pattern': pattern,
      'paper': 'Blank',
      'elements': <JournalMap>[
        if (asset != null)
          makeBlock('image', 'Cover', 0, 0, 480, 660)
            ..addAll({'asset': asset, 'radius': 0.0}),
        makeBlock('text', title, 46, 245, 388, 122, size: 32)..addAll({
          'coverTitle': true,
          'ink': asset != null || Color(color).computeLuminance() < .4
              ? 0xffffffff
              : 0xff201f25,
          'align': 'Center',
          'bold': true,
          'font': 'Serif',
        }),
      ],
    });
  }
}

class NotebookSetup extends StatefulWidget {
  const NotebookSetup({
    super.key,
    this.pageOnly = false,
    this.initialLayout = 'Vertical',
    this.board = false,
    this.initialTitle = '',
  });
  final bool pageOnly, board;
  final String initialTitle, initialLayout;
  @override
  State<NotebookSetup> createState() => _NotebookSetupState();
}

class _NotebookSetupState extends State<NotebookSetup> {
  late bool paper = widget.pageOnly || widget.board;
  @override
  void initState() {
    super.initState();
    config.layout = widget.initialLayout;
    if (widget.board) {
      config.layout = 'Infinite';
      config.paper = 'Dotted';
      config.tint = 0xffffffff;
    }
  }

  late final config = BookSetup()..title = widget.initialTitle;
  late final name = TextEditingController(text: widget.initialTitle);
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Widget label(String text) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  );
  Widget choices(
    List<String> options,
    String current,
    ValueChanged<String> pick,
  ) => Wrap(
    spacing: 7,
    runSpacing: 6,
    children: [
      for (final o in options)
        ChoiceChip(
          label: Text(o),
          selected: o == current,
          onSelected: (_) => setState(() => pick(o)),
        ),
    ],
  );
  Widget colors(List<int> options, int current, ValueChanged<int> pick) => Wrap(
    spacing: 10,
    runSpacing: 10,
    children: [
      for (final v in options)
        InkWell(
          onTap: () => setState(() => pick(v)),
          child: CircleAvatar(
            backgroundColor: Color(v),
            radius: 19,
            child: current == v
                ? Icon(
                    Icons.check,
                    color: Color(v).computeLuminance() > .3
                        ? Colors.black
                        : Colors.white,
                  )
                : null,
          ),
        ),
    ],
  );
  Future<void> image() async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) {
        return;
      }
      final bytes = await prepareImage(await file.readAsBytes());
      if (mounted) {
        setState(() => config.image = bytes);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to open that image.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = config;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        title: widget.board
            ? const Text('New Whiteboard')
            : widget.pageOnly
            ? const Text('Create page')
            : choices(
                ['Cover', 'Paper'],
                paper ? 'Paper' : 'Cover',
                (v) => paper = v == 'Paper',
              ),
        actions: [
          if (!paper)
            TextButton(
              onPressed: () => setState(() => paper = true),
              child: const Text('Next'),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 630),
          child: ListView(
            key: ValueKey(paper),
            padding: const EdgeInsets.all(18),
            children: [
              Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: paper && c.landscape ? 236 : 156,
                  height: paper && c.landscape ? 158 : 210,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: Color(paper ? c.tint : c.color),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black,
                        blurRadius: 12,
                        offset: Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: NotebookPaper(
                          paper ? c.paper : c.pattern,
                          Color(paper ? c.tint : c.color),
                        ),
                      ),
                      if (!paper && c.image != null)
                        Image.memory(
                          c.image!,
                          fit: BoxFit.cover,
                          cacheWidth: 420,
                        ),
                      if (!paper || c.template != 'Blank')
                        Center(
                          child: Container(
                            color: paper ? const Color(0xfffff5e6) : null,
                            padding: const EdgeInsets.all(10),
                            child: Text(
                              paper
                                  ? c.template
                                  : c.title.trim().isEmpty
                                  ? 'My journal'
                                  : c.title,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color:
                                    !paper &&
                                        (c.image != null ||
                                            Color(c.color).computeLuminance() <
                                                .4)
                                    ? Colors.white
                                    : Colors.black,
                                shadows: !paper && c.image != null
                                    ? const [
                                        Shadow(
                                          color: Colors.black,
                                          blurRadius: 6,
                                          offset: Offset(0, 2),
                                        ),
                                      ]
                                    : null,
                                fontFamily: 'serif',
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (!paper) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.image_outlined),
                      onPressed: image,
                      label: const Text('Upload image'),
                    ),
                    if (c.image != null)
                      IconButton(
                        onPressed: () => setState(() => c.image = null),
                        icon: const Icon(Icons.close),
                      ),
                  ],
                ),
                TextField(
                  controller: name,
                  maxLength: 100,
                  onChanged: (v) => setState(() => c.title = v),
                  decoration: const InputDecoration(labelText: 'Name notebook'),
                ),
                choices(
                  ['Marble', 'Bloom', 'Plain'],
                  c.pattern,
                  (v) => c.pattern = v,
                ),
                label('Cover color'),
                colors(bookColors, c.color, (v) => c.color = v),
                const SizedBox(height: 14),
                const Text(
                  'Open the cover in the editor to add or move anything.',
                ),
              ] else ...[
                if (widget.board)
                  TextField(
                    controller: name,
                    maxLength: 100,
                    onChanged: (v) => config.title = v,
                    decoration: const InputDecoration(
                      labelText: 'Name',
                      hintText: 'Untitled whiteboard',
                    ),
                  ),
                if (!widget.board) ...[
                  label('Navigation'),
                  choices(['Vertical', 'Book'], c.layout, (v) => c.layout = v),
                ],
                if (c.layout != 'Infinite') ...[
                  label('Size & orientation'),
                  choices(['Device', 'Standard', 'A4', 'Square'], c.size, (v) {
                    c.size = v;
                    if (v == 'Device') {
                      c.landscape =
                          MediaQuery.orientationOf(context) ==
                          Orientation.landscape;
                    }
                  }),
                  if (c.size != 'Device')
                    choices(
                      ['Portrait', 'Landscape'],
                      c.landscape ? 'Landscape' : 'Portrait',
                      (v) => c.landscape = v == 'Landscape',
                    ),
                  label('Book'),
                  choices(
                    ['Plain', 'Spiral', 'Spread'],
                    c.binding,
                    (v) => c.binding = v,
                  ),
                ],
                label('Color'),
                colors(paperColors, c.tint, (v) => c.tint = v),
                label('Page style'),
                choices(
                  ['Blank', 'Lined', 'Grid', 'Dotted', 'Bands'],
                  c.paper,
                  (v) => c.paper = v,
                ),
                if (c.paper == 'Lined')
                  SwitchListTile(
                    title: const Text('Auto layout on lines'),
                    value: c.autoLines,
                    onChanged: (v) => setState(() => c.autoLines = v),
                  ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: () {
              if (!paper) {
                setState(() => paper = true);
                return;
              }
              final screen = MediaQuery.sizeOf(context);
              c.longSide = 480 * screen.longestSide / screen.shortestSide;
              if (widget.board && c.title.trim().isEmpty) {
                c.title = 'Untitled whiteboard';
              }
              if (!widget.pageOnly && c.title.trim().isEmpty) {
                setState(() => paper = false);
                name.clear();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Give your notebook a name.')),
                );
                return;
              }
              Navigator.pop(context, c);
            },
            child: Text(
              widget.board
                  ? 'Create whiteboard'
                  : paper
                  ? 'Create new page'
                  : 'Next',
            ),
          ),
        ),
      ),
    );
  }
}

class NotebookPaper extends CustomPainter {
  NotebookPaper(
    this.kind,
    this.base, {
    this.origin = Offset.zero,
    this.binding = 'Plain',
  });
  final String kind, binding;
  final Color base;
  final Offset origin;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(base, BlendMode.srcOver);
    final pen = Paint()
      ..color = Color.lerp(
        base,
        base.computeLuminance() < .35 ? Colors.white : Colors.black,
        .17,
      )!;
    if (kind == 'Marble' || kind == 'Bloom') {
      for (var i = 0; i < 15; i++) {
        pen
          ..color = Color.lerp(
            base,
            i % 3 == 0 ? const Color(0xffffcd78) : Colors.white,
            i % 3 == 0 ? .78 : .13,
          )!
          ..strokeWidth = i % 3 == 0 ? 1.8 : 7
          ..style = PaintingStyle.stroke;
        final y = h * (i / 9 - .28);
        if (kind == 'Marble') {
          canvas.drawPath(
            Path()
              ..moveTo(-w * .1, y)
              ..cubicTo(
                w * .22,
                y + h * .34,
                w * .55,
                y - h * .29,
                w * 1.1,
                y + h * .06,
              ),
            pen,
          );
        } else {
          canvas.drawCircle(
            Offset(w * .86, h * .77),
            w * (.05 + i * .063),
            pen,
          );
        }
      }
      return;
    }
    if (kind == 'Dotted') {
      final step = w * h > 5000000
          ? 96.0
          : w * h > 2000000
          ? 48.0
          : 24.0;
      for (double y = origin.dy % step; y < h; y += step) {
        for (double x = origin.dx % step; x < w; x += step) {
          canvas.drawCircle(Offset(x, y), step / 17, pen);
        }
      }
    }
    if (kind == 'Grid' || kind == 'Lined') {
      for (double y = origin.dy % 28; y < h; y += 28) {
        canvas.drawLine(Offset(0, y), Offset(w, y), pen);
      }
      if (kind == 'Grid') {
        for (double x = origin.dx % 28; x < w; x += 28) {
          canvas.drawLine(Offset(x, 0), Offset(x, h), pen);
        }
      }
    }
    if (kind == 'Bands') {
      for (double y = origin.dy % 64 - 64; y < h; y += 64) {
        canvas.drawRect(Rect.fromLTWH(0, y, w, 32), pen);
      }
    }
    if (binding == 'Spread') {
      canvas.drawLine(Offset(w / 2, 0), Offset(w / 2, h), pen..strokeWidth = 3);
    }
    if (binding == 'Spiral') {
      for (double y = 18; y < h; y += 32) {
        canvas.drawCircle(Offset(12, y), 5, pen);
      }
    }
  }

  @override
  bool shouldRepaint(NotebookPaper old) =>
      old.kind != kind ||
      old.base != base ||
      old.origin != origin ||
      old.binding != binding;
}
