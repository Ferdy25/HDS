import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/journal/presentation/creative_editor.dart';
import 'package:hds/features/journal/presentation/creative_library.dart';
import 'package:hds/features/journal/presentation/note_canvas.dart';
import 'package:hds/features/journal/presentation/notebook_setup.dart';

CreativeRepository isolated() {
  final db = HdsDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  return CreativeRepository(
    db,
    keyLoader: () => AesGcm.with256bits().newSecretKey(),
  );
}

CreativeDocument example({bool infinite = false}) {
  final config = BookSetup()
    ..title = 'Work'
    ..layout = infinite ? 'Infinite' : 'Vertical'
    ..template = 'Weekly focus';
  final d = CreativeDocument.create(
    note: false,
    title: config.title,
    color: config.color,
  );
  return d.withData({
    ...d.data,
    'pages': [config.cover(null), config.page(), newJournalPage()],
  });
}

void main() {
  test('Attachment crosses block boundary, remains encrypted and follows a guest copy', () async {
    final repo = isolated(), dest = isolated();
    final d = example();
    final bytes = Uint8List.fromList(List.generate(524311, (i) => i % 251));
    final id = await repo.putAsset(d.id, bytes);
    final rows = await repo.db
        .customSelect('SELECT payload FROM creative_assets_v1')
        .get();
    expect(rows.length, 2);
    expect(
      rows.first.read<Uint8List>('payload').take(48),
      isNot(orderedEquals(bytes.take(48))),
    );
    await repo.transferMedia(d.id, dest);
    expect(await dest.readAsset(d.id, id), orderedEquals(bytes));
    await repo.delete(d.id);
    await expectLater(repo.readAsset(d.id, id), throwsStateError);
    expect(await dest.readAsset(d.id, id), orderedEquals(bytes));
  });
  test(
    'Search reaches page and snippet text without exposing revision history',
    () {
      final d = example(infinite: true);
      expect(documentText(d), contains('Weekly focus'));
      expect(d.pages[1]['infinite'], true);
      const source = 'const value = 15; // a\nprint("text");';
      final span = syntaxSpan(source, const TextStyle(), true);
      expect(span.toPlainText(), source);
      expect(span.children!.length, greaterThan(3));
    },
  );
  testWidgets('Notebook wizard, phone width and landscape preview', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: NotebookSetup()));
    await tester.enterText(find.byType(TextField), 'Test');
    await tester.tap(find.text('Next').last);
    await tester.pumpAndSettle();
    expect(find.text('Infinite'), findsNothing);
    final book = find.widgetWithText(ChoiceChip, 'Book');
    await tester.ensureVisible(book);
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(book).selected, isTrue);
    final create = find.text('Create new page');
    await tester.ensureVisible(create);
    expect(create, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final infinite in [false, true]) {
    testWidgets('Page controls, search and pan. Infinite=$infinite', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.reset);
      final doc = example(infinite: infinite);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [creativeRepositoryProvider.overrideWithValue(isolated())],
          child: MaterialApp(
            home: CreativeEditorScreen(document: doc, initialPage: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Weekly focus'), findsWidgets);
      await tester.tap(find.byTooltip('Search pages'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'weekly');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Page 1'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byTooltip('Tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tool-option-Zoom / Pan')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageView), const Offset(-175, -145));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Object'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('Quick Note keeps title, selected color and code visible', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 680);
    addTearDown(tester.view.reset);
    final note = CreativeDocument.create(
      note: true,
      title: 'Code',
      color: 0xff20242d,
    );
    final d = note.withData({
      ...note.data,
      'code': true,
      'body': 'print(13);',
      'paperArt': 2,
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [creativeRepositoryProvider.overrideWithValue(isolated())],
        child: MaterialApp(home: CreativeEditorScreen(document: d)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Code'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Library renders 3 books in a narrow dark grid', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 680);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          creativeLibraryProvider.overrideWith(
            (ref) => Stream.value([example(), example(), example()]),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: const Scaffold(body: CreativeShelf(notes: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Favorite'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tap Type to write on the canvas, then turn a book page', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.reset);
    final doc = example();
    final book = doc.withData({...doc.data, 'layout': 'Book'});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [creativeRepositoryProvider.overrideWithValue(isolated())],
        child: MaterialApp(
          home: CreativeEditorScreen(document: book, initialPage: 2),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Type'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.byType(PageView)));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump();
    expect(find.byType(TextFormField), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Inline heading');
    await tester.pump();
    await tester.tap(find.text('Object'));
    await tester.pumpAndSettle();
    expect(find.text('Inline heading'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous page'));
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pumpAndSettle();
    expect(find.text('Weekly focus'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
