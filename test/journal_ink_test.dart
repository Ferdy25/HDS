import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/journal/presentation/creative_editor.dart';
import 'package:hds/features/journal/presentation/creative_view_model.dart';
import 'package:hds/features/journal/presentation/note_canvas.dart';

import 'journal_studio_test.dart' show example, isolated;

Future<CreativeDocument Function()> openJournal(
  WidgetTester t, {
  String layout = 'Vertical',
  double width = 390,
  bool dark = false,
  double scale = 1,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 800);
  addTearDown(t.view.reset);
  final first = example();
  final doc = first.withData({
    ...first.data,
    'layout': layout,
    'pages': [
      newJournalPage(),
      newJournalPage()
        ..['infinite'] = layout == 'Infinite'
        ..['tint'] = dark ? 0xff242833 : 0xfffffcf6,
    ],
  });
  await t.pumpWidget(
    ProviderScope(
      overrides: [creativeRepositoryProvider.overrideWithValue(isolated())],
      child: RepaintBoundary(
        key: const ValueKey('screen'),
        child: MaterialApp(
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: CreativeEditorScreen(document: doc, initialPage: 1),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  final container = ProviderScope.containerOf(
    t.element(find.byType(CreativeEditorScreen)),
    listen: false,
  );
  return () => container.read(creativeEditorProvider(doc)).document;
}

Future<void> press(WidgetTester t, String tooltip) async {
  var target = find.byTooltip(tooltip);
  if(target.evaluate().isEmpty){
    await t.tap(find.byTooltip('Tools'));
    await t.pumpAndSettle();
    target=find.byKey(ValueKey('tool-option-$tooltip'));
  }
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget, reason: tooltip);
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> closeJournal(WidgetTester t) async {
  expect(t.takeException(), isNull);
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(milliseconds: 20));
}

List<JournalMap> ink(CreativeDocument Function() current) =>
    (current().pages.last['strokes'] as List).cast<JournalMap>();

void main() {
  test(
    'Local journal storage keeps mixed legacy and pressure strokes intact',
    () async {
      final repo = isolated();
      final original = example();
      final page = newJournalPage()
        ..['strokes'] = [
          {
            'id': 'a',
            'tool': 'Pen',
            'width': 4.0,
            'ink': 0xff20212a,
            'points': [
              [1.0, 4.0],
              [12.0, 23.0],
            ],
          },
          {
            'id': 'b',
            'tool': 'Fountain Pen',
            'width': 4.0,
            'ink': 0xff20212a,
            'smooth': true,
            'sensitivity': .6,
            'points': [
              [1.0, 4.0, 43],
              [12.0, 23.0, 205],
            ],
          },
          {
            'id': 'c',
            'tool': 'Tape',
            'pattern': 'Stars',
            'width': 22.0,
            'points': [
              [1, 2],
              [300, 4],
            ],
          },
          {
            'id': 'd',
            'tool': 'Stamps',
            'stamp': 'Heart',
            'width': 32.0,
            'spacing': 2.4,
            'points': [
              [10, 25],
            ],
          },
        ];
      final saved = original.withData({
        ...original.data,
        'pages': [page],
      });
      await repo.save(saved);
      final loaded = (await repo.watch().first).single;
      expect(loaded.pages.single['strokes'], equals(page['strokes']));
    },
  );
  for (final (layout, width) in [
    ('Vertical', 360.0),
    ('Book', 1060.0),
    ('Infinite', 390.0),
  ]) {
    testWidgets(
      '$layout has one toolbar, active nib, movable full canvas and undo on page two',
      (t) async {
        final current = await openJournal(t, layout: layout, width: width);
        await press(t, 'Draw');
        await press(t, 'Highlighter');
        if (width >= 1000) {
          await press(t, 'Thickness');
          await t.tap(find.text('42.0'));
          await t.pumpAndSettle();
          await press(t, 'Close settings');
        }
        await press(t, 'Highlighter settings');
        await t.tap(find.text('Chisel'));
        await t.tap(find.text('Straight highlights'));
        await t.pumpAndSettle();
        await press(t, 'Close settings');
        await press(t, 'Ink');
        await press(t, 'Ink #57d880');
        final h = t.getSize(find.byType(PageView)).height;
        await press(t, 'Hide toolbar');
        final compact = find.byKey(const ValueKey('compact-tools'));
        expect(find.byKey(const ValueKey('journal-toolbar')), findsNothing);
        expect(find.byTooltip('Highlighter settings'), findsOneWidget);
        expect(t.getSize(find.byType(PageView)).height, greaterThan(h));
        final before = t.getCenter(compact);
        await t.drag(compact, const Offset(-90, 70));
        await t.pumpAndSettle();
        expect(t.getCenter(compact).dx, lessThan(before.dx));
        expect(ink(current), isEmpty);
        final mid = t.getCenter(find.byType(PageView));
        final finger = await t.startGesture(mid - const Offset(70, 0));
        await finger.moveBy(const Offset(30, 30));
        await t.pump();
        expect(ink(current), isEmpty);
        await finger.moveTo(mid + const Offset(70, 0));
        await finger.up();
        await t.pumpAndSettle();
        final stroke = ink(current).single;
        expect(stroke['tool'], 'Highlighter');
        expect(stroke['width'], width >= 1000 ? 42.0 : 24.0);
        expect(stroke['ink'], 0xff57d880);
        expect(stroke['chisel'], isTrue);
        expect(stroke['points'], hasLength(2));
        expect(current().pages.first['strokes'], isEmpty);
        await press(t, 'Show toolbar');
        expect(find.byKey(const ValueKey('journal-toolbar')), findsOneWidget);
        await press(t, 'Undo');
        expect(ink(current), isEmpty);
        await press(t, 'Redo');
        expect(ink(current).single, equals(stroke));
        await press(t, 'Fountain Pen');
        await press(t, 'Highlighter');
        await t.tapAt(t.getCenter(find.byType(PageView)));
        await t.pumpAndSettle();
        expect(ink(current).last['ink'], 0xff57d880);
        expect(ink(current).last['chisel'], isTrue);
        await closeJournal(t);
      },
    );
  }

  testWidgets(
    'Stamps, patterned tape and segment erasing work as one undo per gesture',
    (t) async {
      final current = await openJournal(t, layout: 'Infinite');
      await press(t, 'Draw');
      await press(t, 'Stamps');
      await press(t, 'Stamps settings');
      await t.tap(find.text('Heart'));
      await t.pumpAndSettle();
      await press(t, 'Close settings');
      final center = t.getCenter(find.byType(PageView));
      await t.tapAt(center - const Offset(0, 80));
      await t.pumpAndSettle();
      expect(ink(current).single['stamp'], 'Heart');
      await press(t, 'Tape');
      await press(t, 'Tape settings');
      await t.tap(find.text('Stars'));
      await t.pumpAndSettle();
      await press(t, 'Close settings');
      await t.dragFrom(center - const Offset(125, 0), const Offset(250, 0));
      await t.pumpAndSettle();
      expect(ink(current).last['pattern'], 'Stars');
      expect(ink(current).last['points'], hasLength(2));
      await press(t, 'Eraser');
      await press(t, 'Eraser settings');
      await t.tap(find.text('Stroke'));
      await t.pumpAndSettle();
      await press(t, 'Close settings');
      final a = await t.startGesture(center);
      final b = await t.startGesture(center + const Offset(50, 0));
      await t.pump();
      await b.up();
      await a.up();
      await t.pumpAndSettle();
      expect(ink(current), hasLength(2));
      await t.tapAt(center);
      await t.pumpAndSettle();
      expect(ink(current).single['stamp'], 'Heart');
      await press(t, 'Undo');
      expect(ink(current), hasLength(2));
      expect(ink(current).last['pattern'], 'Stars');
      await closeJournal(t);
    },
  );

  testWidgets(
    'Each pen has a live preview and independent settings on narrow screens',
    (t) async {
      final current = await openJournal(t, width: 320, scale: 1.35);
      await press(t, 'Draw');
      await press(t, 'Thickness');
      final field = find.byKey(const ValueKey('number-Thickness'));
      await t.ensureVisible(field);
      await t.enterText(field, '7,25');
      await t.pumpAndSettle();
      const chosen = 7.25;
      await press(t, 'Close settings');
      await press(t, 'Fountain Pen settings');
      expect(find.byKey(const ValueKey('number-Thickness')), findsNothing);
      expect(find.text('Color'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Ink'), findsNothing);
      for (final name in [
        'Ball Pen',
        'Pencil',
        'Marker',
        'Brush Pen',
        'Fountain Pen',
      ]) {
        final tile = find.text(name).last;
        await t.ensureVisible(tile);
        await t.pumpAndSettle();
        await t.tap(tile);
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('nib-preview')), findsOneWidget);
        expect(
          find.text('Pressure sensitivity'),
          ['Fountain Pen', 'Brush Pen'].contains(name)
              ? findsOneWidget
              : findsNothing,
        );
      }
      await press(t, 'Close settings');
      await press(t, 'Thickness');
      expect(t.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText))).controller.text, '7.25');
      await press(t, 'Close settings');
      final p = t.getCenter(find.byType(PageView));
      await t.sendEventToBinding(
        PointerDownEvent(
          pointer: 90,
          kind: ui.PointerDeviceKind.stylus,
          position: p,
          pressureMin: 0,
          pressure: .25,
        ),
      );
      await t.sendEventToBinding(
        PointerMoveEvent(
          pointer: 90,
          kind: ui.PointerDeviceKind.stylus,
          position: p + const Offset(30, 30),
          delta: const Offset(30, 30),
          pressureMin: 0,
          pressure: .9,
        ),
      );
      await t.sendEventToBinding(
        PointerUpEvent(
          pointer: 90,
          kind: ui.PointerDeviceKind.stylus,
          position: p + const Offset(30, 30),
        ),
      );
      await t.pumpAndSettle();
      expect(ink(current).single['width'], chosen);
      final raw = ink(current).single['points'] as List;
      expect(raw.first[2], lessThan(raw.last[2]));
      await closeJournal(t);
    },
  );

  testWidgets(
    'Highlight Text affects only the selected range and can be cleared',
    (t) async {
      final current = await openJournal(t, layout: 'Book');
      await press(t, 'Type');
      await t.tapAt(t.getCenter(find.byType(PageView)));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), 'one two');
      await t.pumpAndSettle();
      final ctrl =
          t.widget<EditableText>(find.byType(EditableText)).controller
              as RunController;
      ctrl.selection = const TextSelection(baseOffset: 4, extentOffset: 7);
      await t.pump();
      await press(t, 'Highlight Text');
      await press(t, 'Ink #ffe12c');
      List<JournalMap> runs() =>
          readRuns((current().pages.last['elements'] as List).single['runs']);
      expect(markAt(runs(), 2)['markInk'], isNull);
      expect(markAt(runs(), 5)['markInk'], 0xffffe12c);
      await press(t, 'Highlight Text');
      await t.tap(find.text('Clear highlight'));
      await t.pumpAndSettle();
      expect(markAt(runs(), 5)['markInk'], 0);
      expect(ctrl.text, 'one two');
      await press(t, 'Done');
      await closeJournal(t);
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'Marker preserves contrasting ink on ${dark ? 'dark' : 'light'} paper',
      (t) async {
        final current = await openJournal(t, layout: 'Infinite', dark: dark);
        await press(t, 'Draw');
        await press(t, 'Ball Pen');
        final p = t.getCenter(find.byType(PageView));
        await t.dragFrom(p - const Offset(0, 50), const Offset(0, 100));
        await t.pumpAndSettle();
        await press(t, 'Highlighter');
        await t.dragFrom(p - const Offset(95, 0), const Offset(190, 0));
        await t.pumpAndSettle();
        expect(ink(current), hasLength(2));
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('screen')),
        );
        await t.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          int channel(int dx, int ch) => bytes!.getUint8(
            4 * (p.dy.floor() * image.width + p.dx.floor() + dx) + ch,
          );
          expect(channel(0, 2), dark ? greaterThan(210) : lessThan(69));
          expect(channel(40, 0) - channel(40, 2), greaterThan(60));
          image.dispose();
        });
        await closeJournal(t);
      },
    );
  }

  testWidgets(
    'Auto shape snaps and remains an editable object on the right page',
    (t) async {
      final current = await openJournal(t, layout: 'Book');
      await press(t, 'Draw');
      await press(t, 'Shapes');
      await press(t, 'Shapes settings');
      for (final label in ['Auto', 'Rectangle', 'Circle', 'Triangle', 'Insert preset shape']) {
        expect(find.text(label), findsNothing);
      }
      await t.ensureVisible(find.text('Full Fill'));
      await t.tap(find.text('Full Fill'));
      await t.pumpAndSettle();
      final opacity = find.byKey(const ValueKey('number-Fill opacity'));
      await t.ensureVisible(opacity);
      await t.enterText(opacity, '37.5');
      await t.pumpAndSettle();
      final outline = find.widgetWithText(SwitchListTile, 'Outline');
      await t.ensureVisible(outline);
      await t.tap(outline);
      await t.pumpAndSettle();
      await press(t, 'Close settings');
      final mid = t.getCenter(find.byType(PageView));
      final gesture = await t.startGesture(mid + const Offset(50, 0));
      for (var i = 1; i <= 40; i++) {
        await gesture.moveTo(mid + Offset.fromDirection(i * math.pi / 20, 50));
        await t.pump();
      }
      await gesture.up();
      await t.pumpAndSettle();
      expect(current().pages.first['elements'], isEmpty);
      final shape = (current().pages.last['elements'] as List).single;
      expect(shape['type'], 'shape');
      expect(shape['text'], 'Circle');
      expect(shape['solid'], isTrue);
      expect(shape['shapeOutline'], isFalse);
      expect(shape['shapeFillOpacity'], closeTo(.375, .0001));
      expect(shape['shapeOutlineColor'], isA<int>());
      expect(shape['w'], shape['h']);
      expect(find.byTooltip('Shapes settings'), findsOneWidget);
      await press(t, 'Object');
      await t.tap(find.byKey(ValueKey('element-${shape['id']}')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('handle-Move')), findsOneWidget);
      await press(t, 'Undo');
      expect(current().pages.last['elements'], isEmpty);
      await closeJournal(t);
    },
  );
  testWidgets(
    'Custom ink and recent colors stay available with the toolbar folded',
    (t) async {
      final current = await openJournal(t, layout: 'Infinite', width: 360);
      await press(t, 'Draw');
      await press(t, 'Ink');
      await t.tap(find.text('Custom color'));
      await t.pumpAndSettle();
      final plane = find.byKey(const ValueKey('color-plane'));
      await t.ensureVisible(plane);
      await t.pumpAndSettle();
      await t.tap(plane);
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('adjust-Hue')));
      await t.pumpAndSettle();
      await t.drag(
        find.byKey(const ValueKey('adjust-Hue')),
        const Offset(40, 0),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Apply color'));
      await t.pumpAndSettle();
      await t.tap(find.text('Apply color'));
      await t.pumpAndSettle();
      await press(t, 'Hide toolbar');
      await t.tapAt(t.getCenter(find.byType(PageView)));
      await t.pumpAndSettle();
      final chosen = ink(current).single['ink'] as int;
      await press(t, 'Fountain Pen settings');
      final inkButton = find.widgetWithText(TextButton, 'Ink');
      expect(inkButton, findsOneWidget);
      await t.ensureVisible(inkButton);
      await t.pumpAndSettle();
      expect(inkButton.hitTestable(), findsOneWidget);
      await t.tap(inkButton);
      await t.pumpAndSettle();
      final historyButton = find.widgetWithText(TextButton, 'History');
      await t.ensureVisible(historyButton);
      await t.pumpAndSettle();
      expect(historyButton.hitTestable(), findsOneWidget);
      await t.tap(historyButton);
      await t.pumpAndSettle();
      await press(t, 'Ink #${chosen.toRadixString(16).substring(2)}');
      await press(t, 'Close settings');
      expect(find.byTooltip('Show toolbar'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byTooltip('Hide toolbar'), findsOneWidget);
      expect(ink(current), hasLength(1));
      await closeJournal(t);
    },
  );
}
