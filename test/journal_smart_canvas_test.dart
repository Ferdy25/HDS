import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/journal/domain/edit_history.dart';
import 'package:hds/features/journal/presentation/smart_shape.dart';

import 'journal_garden_test.dart' show openDevice;
import 'journal_ink_test.dart' show closeJournal, ink, openJournal, press;

void main() {
  test('Grouped history survives reopen, without resurrecting handwriting', () {
    JournalMap frame(List<String> ink, List<String> text) => {
      'pages': [
        {'strokes': ink, 'elements': text},
        {'elements': ['untouched']},
      ],
    };
    final original = frame([], []);
    final draw = frame(['old-draw'], []);
    final first = frame(['old-draw', 'hand-a'], []);
    final second = frame(['old-draw', 'hand-a', 'hand-b'], []);
    final converted = frame(['old-draw'], ['hello']);
    final history = EditHistory()
      ..record(original, draw)
      ..record(draw, first)
      ..record(first, second, mergePrevious: true)
      ..record(second, converted, mergePrevious: true);
    final restored = EditHistory()..restore(history.export());
    expect(restored.export()['past'], hasLength(2));
    final undone = restored.apply(converted, forward: false);
    expect(undone, draw);
    expect(restored.apply(undone, forward: true), converted);
  });

  test('Smart Shape recognizes clean outlines and refuses ambiguous scribbles', () {
    expect(recognizeJournalShape(const [
      Offset(0, 90), Offset(50, 0), Offset(100, 90), Offset(0, 90),
    ])?.name, 'Triangle');
    expect(recognizeJournalShape(const [
      Offset(0, 0), Offset(100, 0), Offset(100, 65), Offset(0, 65), Offset(0, 0),
    ])?.name, 'Rectangle');
    List<Offset> oval(double rx, double ry) => [
      for (var i = 0; i <= 48; i++)
        Offset(rx * math.cos(i * math.pi / 24), ry * math.sin(i * math.pi / 24)),
    ];
    expect(recognizeJournalShape(oval(50, 50))?.name, 'Circle');
    expect(recognizeJournalShape(oval(70, 35))?.name, 'Ellipse');
    expect(recognizeJournalShape(const [Offset(0, 0), Offset(80, 50)])?.name, 'Line');
    expect(recognizeJournalShape(const [
      Offset(0, 50), Offset(100, 50), Offset(75, 35), Offset(100, 50), Offset(75, 65),
    ])?.name, 'Arrow');
    expect(recognizeJournalShape([
      for (var i = 0; i <= 10; i++)
        Offset.fromDirection(i * math.pi / 5 - math.pi / 2, i.isEven ? 50 : 21),
    ])?.name, 'Star');
    expect(recognizeJournalShape(const [
      Offset(0, 0), Offset(80, 80), Offset(20, 100), Offset(100, 20),
    ]), isNull);
  });

  test('Rough and nearly closed outlines are corrected, without forcing scribbles', () {
    final roughSquare = recognizeJournalShape(const [
      Offset(0, 0), Offset(35, 3), Offset(100, -4), Offset(104, 28),
      Offset(102, 72), Offset(53, 69), Offset(-3, 65), Offset(1, 22),
    ]);
    expect(roughSquare?.name, 'Rectangle');
    final nearSquare = recognizeJournalShape(const [
      Offset(0, 0), Offset(100, 3), Offset(97, 95), Offset(-2, 101), Offset(1, 18),
    ]);
    expect(nearSquare?.name, 'Rectangle');
    final square = nearSquare!;
    expect(square.rect.width, square.rect.height);
    final trapezoid = recognizeJournalShape(const [
      Offset(24, 1), Offset(76, -2), Offset(99, 69), Offset(0, 73), Offset(21, 13),
    ]);
    expect(trapezoid?.name, 'Trapezoid');
    expect(trapezoid!.topRatio, inInclusiveRange(.4, .7));
    expect(recognizeJournalShape(const [
      Offset(0, 0), Offset(100, 0), Offset(74, 66), Offset(24, 65), Offset(0, 0),
    ])?.name, 'Trapezoid');
    expect(recognizeJournalShape([
      for (var i = 0; i <= 48; i++)
        Offset(
          80 * math.cos(i * math.pi / 24) * math.cos(.6) -
              26 * math.sin(i * math.pi / 24) * math.sin(.6),
          80 * math.cos(i * math.pi / 24) * math.sin(.6) +
              26 * math.sin(i * math.pi / 24) * math.cos(.6),
        ),
    ])?.name, 'Ellipse');
    expect(recognizeJournalShape(const [
      Offset(0, 0), Offset(100, 100), Offset(0, 100), Offset(100, 0), Offset(0, 1),
    ]), isNull);
  });

  test('Missing corner and incomplete edge become closed geometry', () {
    expect(recognizeJournalShape(const [
      Offset(20, 0), Offset(60, 0), Offset(130, 0), Offset(130, 70),
      Offset(0, 70), Offset(0, 25),
    ])?.name, 'Rectangle');
    expect(recognizeJournalShape(const [
      Offset(25, 44), Offset(51, 0), Offset(104, 95),
      Offset(54, 93), Offset(0, 94), Offset(11, 74),
    ])?.name, 'Triangle');
    expect(recognizeJournalShape(const [
      Offset(24, 0), Offset(78, 0), Offset(101, 69), Offset(0, 70),
      Offset(16, 23),
    ])?.name, 'Trapezoid');
  });

  test('Custom outline retains concavity, closes the gap and is bounded', () {
    const outline = [
      Offset(12, 15), Offset(57, 0), Offset(95, 22), Offset(70, 45),
      Offset(100, 85), Offset(53, 92), Offset(40, 63), Offset(0, 72),
      Offset(9, 37),
    ];
    expect(recognizeJournalShape(outline), isNull);
    final custom = recognizeCustomJournalShape(outline)!;
    expect(custom.name, 'Custom');
    expect(custom.rect.width, 100);
    expect(custom.rect.height, 92);
    expect(custom.points.length, greaterThanOrEqualTo(7));
    for (final p in custom.points) {
      expect(p.dx, inInclusiveRange(0, 1));
      expect(p.dy, inInclusiveRange(0, 1));
    }
    expect(recognizeCustomJournalShape(const [
      Offset(0, 0), Offset(100, 100), Offset(0, 100), Offset(100, 0), Offset(0, 1),
    ]), isNull);
    expect(recognizeCustomJournalShape(const [
      Offset(0, 0), Offset(20, 80), Offset(90, 30), Offset(50, 70),
    ]), isNull);
  });

  testWidgets('Shape mode creates editable geometry, Draw keeps exactly the original path', (t) async {
    final get = await openDevice(t, lined: false);
    final center = t.getCenter(find.byType(PageView));
    Future<void> triangle() async {
      final gesture = await t.startGesture(center + const Offset(-55, 45));
      await gesture.moveTo(center + const Offset(0, -55));
      await t.pump();
      await gesture.moveTo(center + const Offset(55, 45));
      await t.pump();
      await gesture.moveTo(center + const Offset(-55, 45));
      await gesture.up();
      await t.pumpAndSettle();
    }
    await press(t, 'Draw');
    await triangle();
    expect(ink(get), hasLength(1));
    expect(get().pages.last['elements'], isEmpty);
    final raw = copyJournalMap(ink(get).single);
    await press(t, 'Shapes');
    await triangle();
    expect(ink(get).single, raw);
    expect(get().pages.last['elements'].single['text'], 'Triangle');
    expect(get().pages.last['elements'].single['type'], 'shape');
    expect(find.byTooltip('Shapes settings'), findsOneWidget);
    final second = await t.startGesture(center + const Offset(-30, -50));
    for (final point in const [
      Offset(30, -51), Offset(58, 47), Offset(-62, 49), Offset(-34, -41),
    ]) {
      await second.moveTo(center + point);
      await t.pump();
    }
    await second.up();
    await t.pumpAndSettle();
    final elements = get().pages.last['elements'] as List;
    expect(elements, hasLength(2));
    expect(elements.last['text'], 'Trapezoid');
    expect(elements.last['shapeTopRatio'], inInclusiveRange(.4, .7));
    expect(ink(get).single, raw);
    await press(t, 'Undo');
    expect(get().pages.last['elements'], hasLength(1));
    await press(t, 'Undo');
    expect(get().pages.last['elements'], isEmpty);
    expect(ink(get).single, raw);
    await press(t, 'Redo');
    await press(t, 'Redo');
    expect(get().pages.last['elements'].last['text'], 'Trapezoid');
    expect(ink(get).single, raw);
    await closeJournal(t);
  });

  testWidgets('Custom gesture is a closed editable object with undo and redo', (t) async {
    final get = await openDevice(t, lined: false);
    final center = t.getCenter(find.byType(PageView)) - const Offset(50, 46);
    await press(t, 'Shapes');
    final gesture = await t.startGesture(center + const Offset(12, 15));
    for (final point in const [
      Offset(57, 0), Offset(95, 22), Offset(70, 45), Offset(100, 85),
      Offset(53, 92), Offset(40, 63), Offset(0, 72), Offset(9, 37),
    ]) {
      await gesture.moveTo(center + point);
      await t.pump();
    }
    await gesture.up();
    await t.pumpAndSettle();
    final shape = copyJournalMap(get().pages.last['elements'].single);
    expect(shape['type'], 'shape');
    expect(shape['text'], 'Custom');
    expect(shape['shapePath'], isA<List>());
    expect(shape['shapeOutline'], isTrue);
    expect(ink(get), isEmpty);
    await press(t, 'Undo');
    expect(get().pages.last['elements'], isEmpty);
    await press(t, 'Redo');
    expect(get().pages.last['elements'].single, shape);
    await closeJournal(t);
  });

  testWidgets('Uncertain Shapes gestures remain ink; switching Draw restores the pen', (t) async {
    final get = await openDevice(t, lined: false);
    final center = t.getCenter(find.byType(PageView));
    await press(t, 'Shapes');
    final gesture = await t.startGesture(center + const Offset(-50, -50));
    for (final point in const [
      Offset(50, 50), Offset(-50, 50), Offset(50, -50), Offset(-50, -49),
    ]) {
      await gesture.moveTo(center + point);
      await t.pump();
    }
    await gesture.up();
    await t.pumpAndSettle();
    expect(get().pages.last['elements'], isEmpty);
    expect(ink(get), hasLength(1));
    expect(ink(get).single['points'], hasLength(5));
    await press(t, 'Object');
    await press(t, 'Draw');
    expect(find.byTooltip('Fountain Pen settings'), findsOneWidget);
    await closeJournal(t);
  });

  for (final layout in ['Device', 'Book', 'Infinite']) {
    testWidgets('Keyboard keeps active text visible without editing coordinates: $layout', (t) async {
      final get = layout == 'Device'
          ? await openDevice(t, lined: false)
          : await openJournal(t, layout: layout);
      await press(t, 'Type');
      final page = t.getRect(find.byType(PageView));
      await t.tapAt(Offset(page.center.dx - 60, page.bottom - 100));
      await t.pumpAndSettle();
      final field = find.byType(TextFormField);
      expect(field, findsOneWidget);
      final before = copyJournalMap(get().pages.last['elements'].single);
      t.view.viewInsets = const FakeViewPadding(bottom: 310);
      await t.pumpAndSettle();
      final viewport = t.getRect(find.byType(PageView));
      final editor = t.getRect(field);
      expect(editor.top, greaterThanOrEqualTo(viewport.top - 1));
      expect(editor.bottom, lessThan(viewport.bottom));
      expect(get().pages.last['elements'].single, before);
      await t.enterText(field, 'Tetap terlihat');
      await t.pumpAndSettle();
      expect(get().pages.last['elements'].single['text'], 'Tetap terlihat');
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await press(t, 'Done');
      await closeJournal(t);
    });
  }
}
