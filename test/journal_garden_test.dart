import 'dart:convert';
import 'dart:ui' as ui;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/journal/domain/edit_history.dart';
import 'package:hds/features/journal/presentation/creative_editor.dart';
import 'package:hds/features/journal/presentation/creative_view_model.dart';
import 'package:hds/features/focus/presentation/focus_garden.dart';
import 'package:hds/features/focus/data/standalone_session_repository.dart';
import 'package:hds/features/focus/domain/standalone_session.dart';
import 'package:hds/features/focus/presentation/standalone_tool_screen.dart';

import 'journal_studio_test.dart' show example, isolated;
import 'journal_ink_test.dart' show openJournal, closeJournal, press, ink;

Future<CreativeDocument Function()> openDevice(
  WidgetTester t, {
  bool lined = true,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(390, 810);
  addTearDown(t.view.reset);
  final src = example();
  final doc = src.withData({
    ...src.data,
    'layout': 'Vertical',
    'pages': [
      newJournalPage(),
      {
        ...newJournalPage(),
        'paper': lined ? 'Lined' : 'Grid',
        'autoLines': true,
        'size': 'Device',
        'longSide': 1200.0,
        'tint': 0xffffffff,
      },
    ],
  });
  await t.pumpWidget(
    ProviderScope(
      overrides: [creativeRepositoryProvider.overrideWithValue(isolated())],
      child: MaterialApp(
        home: CreativeEditorScreen(document: doc, initialPage: 1),
      ),
    ),
  );
  await t.pumpAndSettle();
  final c = ProviderScope.containerOf(
    t.element(find.byType(CreativeEditorScreen)),
    listen: false,
  );
  return () => c.read(creativeEditorProvider(doc)).document;
}

void main() {
  for (final board in [true, false]) {
    test('Encrypted local history reopens with redo, board=$board', () async {
      final db = isolated().db;
      final key = await AesGcm.with256bits().newSecretKey();
      CreativeRepository repo() =>
          CreativeRepository(db, keyLoader: () async => key);
      var store = repo();
      var doc = example(infinite: board);
      final id = doc.id;
      Future<CreativeDocument> edit(
        void Function(CreativeEditorViewModel) run,
      ) async {
        final container = ProviderContainer(
          overrides: [creativeRepositoryProvider.overrideWithValue(store)],
        );
        final provider = creativeEditorProvider(doc);
        container.listen(provider, (_, _) {});
        final editor = container.read(provider.notifier);
        await editor.historyReady;
        run(editor);
        expect(await editor.flush(), isTrue);
        container.dispose();
        await store.flush();
        store = repo();
        return store.watch().first.then((docs) => docs.single);
      }

      doc = await edit((editor) {
        editor.change((d) => d['title'] = 'private draft');
        editor.change((d) => d['title'] = 'second edit');
        editor.undo();
      });
      expect(doc.title, 'private draft');
      expect(doc.data.containsKey('history'), isFalse);
      final encrypted =
          (await db
                  .customSelect('SELECT payload FROM creative_history')
                  .getSingle())
              .read<String>('payload');
      expect(encrypted, isNot(contains('private draft')));
      doc = await edit((editor) {
        editor.redo();
      });
      expect(doc.title, 'second edit');
      doc = await edit((editor) {
        editor.undo();
      });
      expect(doc.title, 'private draft');
      expect(
        await store.loadHistory(
          doc.withData({...doc.data, 'title': 'changed on tablet'}),
        ),
        isNull,
      );
      await store.delete(id);
      expect(
        await db.customSelect('SELECT payload FROM creative_history').get(),
        isEmpty,
      );
    });
  }

  test(
    'Bounded reversible history skips unchanged media and invalidates redo',
    () {
      final h = EditHistory();
      JournalMap frame(int n) => {
        'pages': [
          {
            'elements': [
              {'asset': 'unchanged media', 'x': n},
            ],
          },
        ],
      };
      for (var i = 0; i < 250; i++) {
        h.record(frame(i), frame(i + 1));
      }
      expect(h.export()['past'], hasLength(200));
      expect(jsonEncode(h.export()), isNot(contains('unchanged media')));
      expect(h.apply(frame(250), forward: false), frame(249));
      h.record(frame(249), frame(10));
      expect(h.canRedo, isFalse);
    },
  );

  testWidgets(
    'Partial eraser removes pixels only inside the sweep. Undo restores ink',
    (t) async {
      final current = await openJournal(t, layout: 'Vertical', width: 390);
      await press(t, 'Draw');
      await press(t, 'Highlighter');
      final c = t.getCenter(find.byType(PageView));
      await t.dragFrom(c - const Offset(115, 0), const Offset(230, 0));
      await t.pumpAndSettle();
      Future<List<int>> sample() async {
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('screen')),
        );
        return (await t.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final data = [
            for (final dx in [-60, 0, 60])
              bytes.getUint32(
                (c.dy.floor() * image.width + c.dx.floor() + dx) * 4,
              ),
          ];
          image.dispose();
          return data;
        }))!;
      }

      await press(t, 'Eraser');
      final original = await sample();
      await t.dragFrom(c - const Offset(0, 47), const Offset(0, 94));
      await t.pumpAndSettle();
      final after = await sample();
      expect(after.first, original.first);
      expect(after.last, original.last);
      expect(after[1], isNot(original[1]));
      expect(ink(current).single['cuts'], hasLength(1));
      await press(t, 'Undo');
      expect(await sample(), original);
      await press(t, 'Redo');
      expect(ink(current).single['cuts'], hasLength(1));
      await closeJournal(t);
    },
  );

  testWidgets(
    'Device follows viewport in portrait, full screen and tablet without changing page data',
    (t) async {
      final current = await openDevice(t);
      final before = current().data;
      Rect paper() => t.getRect(find.byKey(const ValueKey('journal-ink')));
      expect(paper().bottom, closeTo(810, .1));
      await press(t, 'Hide toolbar');
      expect(paper().top, closeTo(0, .1));
      expect(paper().width, closeTo(390, .1));
      t.view.physicalSize = const Size(1120, 760);
      await t.pumpAndSettle();
      expect(paper().width, closeTo(1120, .1));
      expect(paper().height, closeTo(760, .1));
      expect(current().data, before);
      await closeJournal(t);
    },
  );

  testWidgets(
    'Device page controls update the badge and close after navigation',
    (t) async {
      await openDevice(t);
      await t.tap(find.text('2 / 2'));
      await t.pumpAndSettle();
      await press(t, 'Previous page');
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      await press(t, 'Next page');
      expect(find.text('2 / 2'), findsOneWidget);
      await closeJournal(t);
    },
  );

  testWidgets('Lined paper supports aligned text and clean typing on page 2', (
    t,
  ) async {
    final current = await openDevice(t);
    await press(t, 'Type');
    expect(find.byTooltip('Auto layout on lines'), findsOneWidget);
    expect(find.text('Tap the page to start writing'), findsNothing);
    await t.tapAt(const Offset(77, 402));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'Aku\nbelajar');
    await t.pumpAndSettle();
    expect(current().pages.first['elements'], isEmpty);
    final text = (current().pages.last['elements'] as List).single;
    expect((text['y'] + 6) % 28, 0);
    expect(text['fontSize'] * text['lineHeight'], closeTo(28, .01));
    await press(t, 'Done');
    await closeJournal(t);
  });

  testWidgets(
    'Ruler snaps a diagonal drag and rotates, grid has no auto layout',
    (t) async {
      final current = await openDevice(t, lined: false);
      await press(t, 'Type');
      expect(find.byTooltip('Auto layout on lines'), findsNothing);
      await press(t, 'Ruler');
      final c = t.getCenter(find.byType(PageView));
      await t.dragFrom(c - const Offset(110, 48), const Offset(220, 47));
      await t.pumpAndSettle();
      final p = ink(current).single['points'] as List;
      expect(p.first[1], closeTo(p.last[1], .01));
      await t.tap(find.byKey(const ValueKey('rotate-ruler')));
      await t.pumpAndSettle();
      expect(find.textContaining('90°'), findsOneWidget);
      await closeJournal(t);
    },
  );

  testWidgets(
    'Android ink input batches strokes, applies the chosen size and supports Undo',
    (t) async {
      const bridge = MethodChannel('hds/journal/ink');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(bridge, (call) async {
        if (call.method == 'prepare') return true;
        expect(call.arguments['language'], 'id');
        expect(call.arguments['lines'], hasLength(2));
        return ['aku'];
      });
      addTearDown(() => messenger.setMockMethodCallHandler(bridge, null));
      final current = await openDevice(t);
      await press(t, 'Handwriting');
      await t.tap(find.text('Aa'));
      await t.pumpAndSettle();
      await t.tap(find.text('Open Sans'));
      await t.pumpAndSettle();
      await t.tap(find.text('23'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('number-Font size')), '32');
      await t.pump();
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      await press(t, 'Autocorrect');
      await t.dragFrom(const Offset(80, 380), const Offset(45, 30));
      await t.pump(const Duration(milliseconds: 150));
      await t.dragFrom(const Offset(130, 380), const Offset(30, -40));
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      final element = (current().pages.last['elements'] as List).single;
      expect(element['text'], 'aku');
      expect(element['fontSize'], 32);
      expect(element['font'], 'HdsModern');
      expect(ink(current), isEmpty);
      await press(t, 'Undo');
      expect(ink(current), isEmpty);
      expect(current().pages.last['elements'], isEmpty);
      await press(t, 'Redo');
      expect(ink(current), isEmpty);
      expect(current().pages.last['elements'].single['text'], 'aku');
      await closeJournal(t);
    },
  );

  test('Garden decays while away, freezes on breaks and regrows', () {
    final g = GardenProgress()..bind('habit', .4);
    g.update(.6, present: false);
    expect(g.level, closeTo(.6, .001));
    g.update(.7, present: true);
    expect(g.level, closeTo(.5, .001));
    g.update(.7, present: true);
    expect(g.level, closeTo(.5, .001));
    g.update(.9, present: true);
    expect(g.level, closeTo(.7, .001));
  });
  for (final timed in [false, true]) {
    testWidgets('Standalone focus, fixed duration = $timed', (t) async {
      final now = DateTime.now();
      final session = StandaloneSession(
        now.subtract(const Duration(minutes: 13)),
        timed ? now.add(const Duration(minutes: 7)) : null,
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            standaloneFocusProvider.overrideWith(
              (ref) => Stream.value(session),
            ),
          ],
          child: const MaterialApp(home: StandaloneToolScreen(appLock: false)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Flowers'), timed ? findsOneWidget : findsNothing);
      if (timed) {
        await t.tap(find.text('Flowers'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 380));
        expect(find.byType(FocusGarden), findsOneWidget);
        await t.tap(find.text('Timer'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 380));
        expect(find.byType(FocusGarden), findsNothing);
      }
      await t.pumpWidget(const SizedBox());
    });
  }
}
