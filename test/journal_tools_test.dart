import 'package:hds/features/journal/presentation/note_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/journal/presentation/creative_editor.dart';
import 'package:hds/features/journal/presentation/creative_library.dart';

import 'package:hds/features/journal/presentation/book_page_turn.dart';
import 'package:hds/features/journal/presentation/journal_fonts.dart';

import 'journal_studio_test.dart' show example, isolated;

void main() {
  test('Legacy fonts map to identical bundled assets across platforms', () {
    expect(journalFont('Times New Roman'), 'HdsSerif');
    expect(journalFont('cursive'), 'HdsHand');
    expect(journalFont('HdsHand'), 'HdsHand');
  });
  test('Code mode only changes new characters, existing snippets persist', () {
    final c = StyledNoteController('print(1)', {'code': true});
    c.selection = const TextSelection.collapsed(offset: 8);
    c.mark('code', false);
    c.value = const TextEditingValue(
      text: 'print(1) normal',
      selection: TextSelection.collapsed(offset: 15),
    );
    expect(markAt(c.runs, 2)['code'], isTrue);
    expect(markAt(c.runs, 11)['code'], isFalse);
    final saved = StyledNoteController(c.text, {'runs': c.runs, 'code': false});
    expect(markAt(saved.runs, 2)['code'], isTrue);
    expect(markAt(saved.runs, 11)['code'], isFalse);
    c.dispose();
    saved.dispose();
  });
  test('Fold crease follows all four corners and reflects dragged corner', () {
    for (final corner in [
      Offset.zero,
      const Offset(300, 0),
      const Offset(0, 500),
      const Offset(300, 500),
    ]) {
      const finger = Offset(150, 210);
      final f = PaperFold(const Size(300, 500), corner, finger);
      expect((f.reflect(corner) - finger).distance, lessThan(.0001));
      expect(f.front().getBounds().isEmpty, isFalse);
      expect(f.back().getBounds().isEmpty, isFalse);
    }
  });

  testWidgets(
    'Book folds from touched corner and commits only deliberate drags',
    (t) async {
      t.view.physicalSize = const Size(390, 820);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final original = example();
      final doc = original.withData({...original.data, 'layout': 'Book'});
      await t.pumpWidget(
        ProviderScope(
          overrides: [creativeRepositoryProvider.overrideWithValue(isolated())],
          child: MaterialApp(
            home: CreativeEditorScreen(document: doc, initialPage: 1),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      final edge = find.byKey(const ValueKey('edge-true-true'));
      expect(edge, findsOneWidget);
      await t.drag(edge, const Offset(-8, 0));
      await t.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      await t.drag(edge, const Offset(-210, -30));
      await t.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      await t.drag(
        find.byKey(const ValueKey('edge-false-false')),
        const Offset(210, 30),
      );
      await t.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  test('Fonts follow insertion, selection, deletion and save/reload', () {
    for (final c in [
      RunController('aku', {}),
      StyledNoteController('aku', {}),
    ]) {
      c.selection = const TextSelection.collapsed(offset: 3);
      c.mark('font', 'Times New Roman');
      c.value = const TextEditingValue(
        text: 'aku mau',
        selection: TextSelection.collapsed(offset: 7),
      );
      expect(markAt(c.runs, 2)['font'], isNull);
      expect(markAt(c.runs, 4)['font'], 'Times New Roman');
      c.selection = const TextSelection(baseOffset: 1, extentOffset: 5);
      c.mark('bold', true);
      expect(markAt(c.runs, 1)['font'], isNull);
      expect(markAt(c.runs, 4)['font'], 'Times New Roman');
      c.value = const TextEditingValue(
        text: 'aau',
        selection: TextSelection.collapsed(offset: 1),
      );
      final d = RunController(c.text, {'runs': c.runs});
      expect(markAt(d.runs, 1)['font'], 'Times New Roman');
      expect(markAt(d.runs, 0)['font'], isNull);
      d.dispose();
      c.dispose();
    }
  });
  testWidgets(
    'Whiteboard can pan far past the first page and pinch zoom in Object mode',
    (t) async {
      t.view.physicalSize = const Size(390, 820);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final doc = example(infinite: true);
      final page = newJournalPage()..['infinite'] = true;
      final board = doc.withData({
        ...doc.data,
        'pages': [page],
      });
      await t.pumpWidget(
        ProviderScope(
          overrides: [creativeRepositoryProvider.overrideWithValue(isolated())],
          child: MaterialApp(home: CreativeEditorScreen(document: board)),
        ),
      );
      await t.pumpAndSettle();
      final center = t.getCenter(find.byType(PageView));
      final a = await t.startGesture(center - const Offset(50, 0));
      final b = await t.startGesture(center + const Offset(50, 0));
      for (var i = 0; i < 5; i++) {
        await a.moveBy(const Offset(-16, 0));
        await b.moveBy(const Offset(16, 0));
        await t.pump();
      }
      await a.up();
      await b.up();
      await t.pumpAndSettle();
      expect(find.text('100%'), findsNothing);
      await t.dragFrom(center, const Offset(1200, -1200));
      await t.pumpAndSettle();
      await t.tap(find.text('Type'));
      await t.pumpAndSettle();
      await t.tapAt(t.getCenter(find.byType(PageView)));
      await t.pumpAndSettle();
      expect(find.byType(TextFormField), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Short text can be pulled from every side and turned from a corner',
    (t) async {
      t.view.physicalSize = const Size(360, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final doc = example(infinite: true);
      final board = doc.withData({
        ...doc.data,
        'pages': [newJournalPage()..['infinite'] = true],
      });
      await t.pumpWidget(
        ProviderScope(
          overrides: [creativeRepositoryProvider.overrideWithValue(isolated())],
          child: MaterialApp(home: CreativeEditorScreen(document: board)),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Type'));
      await t.pumpAndSettle();
      await t.tapAt(t.getCenter(find.byType(PageView)));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), 'hi');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Done'));
      await t.pumpAndSettle();
      Finder grip(String k) => find.byKey(ValueKey('handle-$k'));
      for (final k in [
        'Width',
        'Height',
        'Top',
        'Left',
        'Scale',
        'ScaleNW',
        'ScaleNE',
        'ScaleSW',
        'Rotate',
      ]) {
        expect(grip(k).hitTestable(), findsOneWidget, reason: k);
      }
      final start = t.getCenter(grip('Left'));
      await t.drag(grip('Left'), const Offset(-66, 0));
      await t.pumpAndSettle();
      expect(t.getCenter(grip('Left')).dx, lessThan(start.dx - 30));
      final prev = t.getCenter(grip('Rotate'));
      await t.drag(grip('ScaleNE'), const Offset(35, 35));
      await t.pumpAndSettle();
      expect((t.getCenter(grip('Rotate')) - prev).distance, greaterThan(10));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Quick Note is inline and handles move, scale and rotate on a vertical page',
    (t) async {
      t.view.physicalSize = const Size(390, 820);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final doc = example();
      expect((doc.pages.first['elements'] as List).last['type'], 'text');
      await t.pumpWidget(
        ProviderScope(
          overrides: [creativeRepositoryProvider.overrideWithValue(isolated())],
          child: MaterialApp(
            home: CreativeEditorScreen(document: doc, initialPage: 2),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Tools'));
      await t.pumpAndSettle();
      expect(find.text('Code Note'), findsOneWidget);
      expect(find.text('Import PDF'), findsOneWidget);
      await t.ensureVisible(find.text('Quick Note'));
      await t.pumpAndSettle();
      await t.tap(find.text('Quick Note'));
      await t.pumpAndSettle();
      final field = find.byType(TextFormField);
      expect(field, findsOneWidget);
      await t.enterText(field, 'Note on paper');
      await t.pump();
      Finder grip(String key) => find.byKey(ValueKey('handle-$key'));
      Offset point(String key) => t.getCenter(grip(key));
      final start = point('Move');
      await t.drag(grip('Move'), const Offset(65, 95));
      await t.pumpAndSettle();
      expect(point('Move').dy, greaterThan(start.dy + 32));
      final size = (point('Scale') - point('Move')).distance;
      await t.drag(grip('Scale'), const Offset(56, 60));
      await t.pumpAndSettle();
      expect((point('Scale') - point('Move')).distance, greaterThan(size + 20));
      final before = point('Rotate');
      await t.drag(grip('Rotate'), const Offset(72, -40));
      await t.pumpAndSettle();
      expect((point('Rotate') - before).distance, greaterThan(15));
      await t.tap(find.byTooltip('Done'));
      await t.pumpAndSettle();
      expect(find.text('Note on paper'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Home note follows the chosen family and first paragraph format',
    (t) async {
      final d = CreativeDocument.create(
        note: true,
        title: 'Sample',
        color: 0xffffe070,
      );
      final value = d.withData({
        ...d.data,
        'font': 'Serif',
        'body': 'Body line',
        'paragraphs': [12],
      });
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            creativeLibraryProvider.overrideWith(
              (ref) => Stream.value([value]),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: HomeQuickNotesBoard())),
        ),
      );
      await t.pumpAndSettle();
      final text = t.widget<Text>(
        find.byWidgetPredicate(
          (w) => w is Text && w.textSpan?.toPlainText() == 'Body line',
        ),
      );
      expect(text.textSpan?.style?.fontFamily, 'HdsSerif');
      final para = (text.textSpan! as TextSpan).children!.first as TextSpan;
      final line = para.children!.first as TextSpan;
      expect(line.style?.fontStyle, FontStyle.italic);
      expect(t.takeException(), isNull);
    },
  );
}
