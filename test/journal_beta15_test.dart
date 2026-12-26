import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/journal/presentation/creative_editor.dart';
import 'package:hds/features/journal/presentation/creative_view_model.dart';
import 'package:hds/features/journal/presentation/note_canvas.dart';

import 'journal_studio_test.dart' show example, isolated;
import 'journal_ink_test.dart' show openJournal, press, closeJournal, ink;
import 'journal_garden_test.dart' show openDevice;

const channel = MethodChannel('hds/journal/input');
const handwriting = MethodChannel('hds/journal/ink');

void bridge(
  MethodChannel source,
  Future<dynamic> Function(MethodCall) respond,
) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(source, respond);
  addTearDown(() => messenger.setMockMethodCallHandler(source, null));
}

Uint8List get pixel => base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIW2P4//8/AwAI/AL+KDvuoQAAAABJRU5ErkJggg==',
);

class _PdfRepo extends CreativeRepository {
  _PdfRepo() : super(isolated().db);
  final pending = <String>{};
  @override
  Future<String> putAsset(String owner, Uint8List bytes) async {
    final id = journalId();
    pending.add(id);
    return id;
  }

  @override
  Future<Uint8List> readAsset(String owner, String id) async => pixel;
  @override
  Future<void> discardUnpublishedAssets(String owner, List<String> ids) async {
    pending.removeAll(ids);
  }

  @override
  Future<JournalMap?> loadHistory(CreativeDocument document) async => null;
  @override
  Future<void> save(CreativeDocument document, {JournalMap? history}) async {}
}

Future<CreativeDocument Function()> open(
  WidgetTester t,
  CreativeRepository store, {
  bool quick = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(360, 760);
  addTearDown(t.view.reset);
  final doc = CreativeDocument.create(
    note: quick,
    title: 'Test',
    color: 0xffffee99,
  );
  await t.pumpWidget(
    ProviderScope(
      overrides: [creativeRepositoryProvider.overrideWithValue(store)],
      child: MaterialApp(home: CreativeEditorScreen(document: doc)),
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
  test(
    'Block formatting updates existing runs but preserves other attributes',
    () {
      final c = RunController('Satu\nDua', {});
      addTearDown(c.dispose);
      c.selection = const TextSelection(baseOffset: 4, extentOffset: 0);
      c.formatBlock('bold', true);
      c.selection = const TextSelection.collapsed(offset: 2);
      c.formatBlock('font', 'HdsBook');
      expect(c.selection.extentOffset, 2);
      expect(markAt(c.runs, 0), {'bold': true, 'font': 'HdsBook'});
      expect(markAt(c.runs, 6), {'font': 'HdsBook'});
      c.selection = const TextSelection(baseOffset: 5, extentOffset: 8);
      c.formatBlock('font', 'HdsModern');
      expect(markAt(c.runs, 6)['font'], 'HdsModern');
      expect(markAt(c.runs, 3)['font'], 'HdsBook');
      c.selection = const TextSelection.collapsed(offset: 6);
      c.formatBlock('ink', 16, paragraph: true);
      expect(markAt(c.runs, 6)['ink'], 16);
      expect(markAt(c.runs, 3)['ink'], isNull);
    },
  );

  test(
    'Dictation respects selection, adjacent words, punctuation and cancel',
    () {
      const old = TextEditingValue(
        text: 'Halo dia!',
        selection: TextSelection(baseOffset: 8, extentOffset: 5),
      );
      expect(insertSpeech(old, ' saya ').text, 'Halo saya!');
      expect(insertSpeech(old, '  '), old);
      expect(
        insertSpeech(const TextEditingValue(text: 'Hari ini'), 'senang').text,
        'Hari ini senang',
      );
      expect(
        insertSpeech(
          const TextEditingValue(
            text: 'aku kamu',
            selection: TextSelection.collapsed(offset: 4),
          ),
          'dan',
        ).text,
        'aku dan kamu',
      );
    },
  );

  testWidgets('Object only font change, partial selection, reopen and undo', (
    t,
  ) async {
    final get = await openDevice(t, lined: false);
    await press(t, 'Type');
    await t.tapAt(const Offset(60, 340));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'ayo belajar');
    await t.pumpAndSettle();
    await press(t, 'Done');
    await press(t, 'Font');
    await t.tap(find.text('Open Sans'));
    await t.pumpAndSettle();
    JournalMap block() => get().pages.last['elements'].single;
    expect(block()['font'], 'HdsModern');
    await press(t, 'Edit');
    final c = t.widget<TextFormField>(find.byType(TextFormField)).controller!;
    c.selection = const TextSelection(baseOffset: 4, extentOffset: 11);
    await t.pump();
    await press(t, 'Font');
    await t.tap(find.text('Mono (Courier-style)'));
    await t.pumpAndSettle();
    expect(markAt(readRuns(block()['runs']), 0)['font'], 'HdsModern');
    expect(markAt(readRuns(block()['runs']), 5)['font'], 'HdsMono');
    await press(t, 'Done');
    await press(t, 'Undo');
    expect(markAt(readRuns(block()['runs']), 5)['font'], 'HdsModern');
    await press(t, 'Redo');
    expect(markAt(readRuns(block()['runs']), 5)['font'], 'HdsMono');
    await closeJournal(t);
  });

  for (final layout in ['Vertical', 'Book', 'Infinite']) {
    testWidgets('Zoom and paper coordinates survive undo and redo in $layout', (
      t,
    ) async {
      final get = await openJournal(t, layout: layout);
      await press(t, 'Draw');
      final frame = find.byKey(const ValueKey('journal-ink'));
      final center = t.getCenter(find.byType(PageView));
      final a = await t.startGesture(center - const Offset(60, 0));
      final b = await t.startGesture(center + const Offset(60, 0));
      await a.moveBy(const Offset(-15, -20));
      await b.moveBy(const Offset(75, -20));
      await a.up();
      await b.up();
      await t.pumpAndSettle();
      Offset anchor() => t
          .renderObject<RenderBox>(frame)
          .localToGlobal(const Offset(100, 100));
      final here = anchor();
      final zoom = t.widget<Text>(find.textContaining('%').last).data!;
      expect(zoom, '175%');
      await t.dragFrom(center, const Offset(36, 22));
      await t.pumpAndSettle();
      expect(ink(get), hasLength(1));
      await press(t, 'Undo');
      expect(ink(get), isEmpty);
      expect(find.text(zoom), findsOneWidget);
      expect((here - anchor()).distance, lessThan(.01));
      await press(t, 'Redo');
      expect(ink(get), hasLength(1));
      expect((here - anchor()).distance, lessThan(.01));
      await closeJournal(t);
    });
  }

  testWidgets(
    'Quick Note dictates into the selected range, can undo and cancel',
    (t) async {
      var called = 0;
      bridge(channel, (call) async {
        expect(call.method, 'speak');
        expect(call.arguments['lang'], 'id-ID');
        return ++called == 1 ? 'aku' : null;
      });
      final get = await open(t, _PdfRepo(), quick: true);
      final body = find.byWidgetPredicate(
        (w) => w is TextField && w.controller is StyledNoteController,
      );
      await t.enterText(body, 'Halo kamu!');
      await t.pumpAndSettle();
      t.widget<TextField>(body).controller!.selection = const TextSelection(
        baseOffset: 5,
        extentOffset: 9,
      );
      await t.pump();
      await press(t, 'Voice to text');
      await t.tap(find.text('Bahasa Indonesia'));
      await t.pumpAndSettle();
      expect(get().body, 'Halo aku!');
      await press(t, 'Undo');
      expect(get().body, 'Halo kamu!');
      await press(t, 'Voice to text');
      await t.tap(find.text('Bahasa Indonesia'));
      await t.pumpAndSettle();
      expect(get().body, 'Halo kamu!');
      await closeJournal(t);
    },
  );

  testWidgets(
    'Journal dictation creates one editable block on the current page and replaces a selection',
    (t) async {
      var called = 0;
      bridge(channel, (call) async {
        expect(call.arguments['lang'], 'en-US');
        return ++called == 1 ? 'Hello world' : 'HDS';
      });
      final get = await openDevice(t);
      await press(t, 'Voice to text');
      await t.tap(find.text('English'));
      await t.pumpAndSettle();
      expect(get().pages.first['elements'], isEmpty);
      expect(get().pages.last['elements'].single['text'], 'Hello world');
      await press(t, 'Edit');
      t
          .widget<TextFormField>(find.byType(TextFormField))
          .controller!
          .selection = const TextSelection(
        baseOffset: 6,
        extentOffset: 11,
      );
      await t.pump();
      await press(t, 'Voice to text');
      await t.tap(find.text('English'));
      await t.pumpAndSettle();
      expect(get().pages.last['elements'].single['text'], 'Hello HDS');
      await press(t, 'Done');
      await press(t, 'Undo');
      expect(get().pages.last['elements'].single['text'], 'Hello world');
      await closeJournal(t);
    },
  );

  testWidgets(
    'Two written lines recognized separately with alternatives and undo',
    (t) async {
      int reads = 0;
      bridge(handwriting, (call) async {
        if (call.method == 'prepare') return true;
        expect(call.arguments['lines'], hasLength(1));
        return ++reads == 1 ? ['tes', 'teks'] : ['dua'];
      });
      final get = await openDevice(t);
      await press(t, 'Handwriting');
      await press(t, 'Autocorrect');
      await t.dragFrom(const Offset(60, 340), const Offset(60, 20));
      await t.pump(const Duration(milliseconds: 100));
      await t.dragFrom(const Offset(60, 435), const Offset(50, 20));
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(reads, 2);
      expect(get().pages.last['elements'], hasLength(2));
      await press(t, 'Other readings');
      await t.tap(find.text('teks'));
      await t.pumpAndSettle();
      expect(get().pages.last['elements'].first['text'], 'teks');
      await press(t, 'Undo');
      await press(t, 'Undo');
      expect(ink(get), hasLength(2));
      await closeJournal(t);
    },
  );

  testWidgets('Recognition failure preserves ink and lets the user retry', (
    t,
  ) async {
    var calls = 0;
    bridge(handwriting, (call) async {
      if (call.method == 'prepare') return true;
      return ++calls == 1 ? <String>[] : ['ok'];
    });
    final get = await openDevice(t);
    await press(t, 'Handwriting');
    await press(t, 'Autocorrect');
    await t.dragFrom(const Offset(60, 340), const Offset(50, 25));
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(ink(get), hasLength(1));
    await press(t, 'Retry');
    expect(get().pages.last['elements'].single['text'], 'ok');
    await closeJournal(t);
  });

  testWidgets('Graphite stores stylus pressure and redraws after redo', (
    t,
  ) async {
    final get = await openDevice(t);
    await press(t, 'Pencil');
    final p = t.getCenter(find.byType(PageView));
    await t.sendEventToBinding(
      PointerDownEvent(
        pointer: 84,
        kind: ui.PointerDeviceKind.stylus,
        position: p,
        pressureMin: 0,
        pressure: .12,
      ),
    );
    await t.sendEventToBinding(
      PointerMoveEvent(
        pointer: 84,
        kind: ui.PointerDeviceKind.stylus,
        position: p + const Offset(46, 5),
        delta: const Offset(46, 5),
        pressureMin: 0,
        pressure: .9,
      ),
    );
    await t.sendEventToBinding(
      PointerUpEvent(
        pointer: 84,
        kind: ui.PointerDeviceKind.stylus,
        position: p + const Offset(46, 5),
      ),
    );
    await t.pumpAndSettle();
    final stroke = ink(get).single;
    expect(stroke['graphite'], 1);
    expect(stroke['points'][0][2], lessThan(stroke['points'][1][2]));
    await press(t, 'Undo');
    await press(t, 'Redo');
    expect(ink(get).single, stroke);
    await closeJournal(t);
  });

  test('PDF aspect ratio matches media in both orientations', () {
    for (final size in [(595, 842), (1000, 300), (600, 600)]) {
      final page = importedPdfPage(1, size.$1, size.$2, 'id');
      final image = page['elements'].single;
      expect(image['locked'], true);
      expect(sheetSize(page).aspectRatio, closeTo(size.$1 / size.$2, .0001));
      expect(image['w'], closeTo(sheetSize(page).width, .0001));
      expect(image['h'], closeTo(sheetSize(page).height, .0001));
    }
  });

  test(
    'PDF cleanup only removes newly staged assets from its own document',
    () async {
      final repo = isolated();
      final first = example().id, second = example().id;
      final original = await repo.putAsset(first, pixel);
      final incoming = await repo.putAsset(first, Uint8List(530000));
      final foreign = await repo.putAsset(second, pixel);
      await repo.discardUnpublishedAssets(first, [incoming, foreign]);
      expect(await repo.readAsset(first, original), pixel);
      expect(await repo.readAsset(second, foreign), pixel);
      await expectLater(repo.readAsset(first, incoming), throwsStateError);
      final rows = await repo.db
          .customSelect('SELECT * FROM creative_assets_v1')
          .get();
      expect(rows, hasLength(2));
    },
  );

  testWidgets(
    'Cancelling during the second PDF page discards only staged content',
    (t) async {
      final store = _PdfRepo();
      final get = await open(t, store);
      final waiting = Completer<void>();
      bool closed = false;
      bridge(channel, (call) async {
        if (call.method == 'pickPdf') return {'id': 9, 'count': 2};
        if (call.method == 'closePdf') {
          closed = true;
          return null;
        }
        if (call.arguments['index'] == 1) await waiting.future;
        return {'width': 500, 'height': 720, 'bytes': pixel};
      });
      await press(t, 'Import PDF');
      await t.tap(find.text('Import 2 pages'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(store.pending, hasLength(1));
      await t.tap(find.text('Cancel'));
      await t.pump();
      waiting.complete();
      await t.pumpAndSettle();
      expect(closed, isTrue);
      expect(store.pending, isEmpty);
      expect(get().pages, hasLength(1));
      await closeJournal(t);
    },
  );

  for (final fail in [false, true]) {
    testWidgets(
      'PDF page range, sequential rendering, rollback and close, fail=$fail',
      (t) async {
        final store = _PdfRepo();
        final get = await open(t, store);
        final rendered = <int>[];
        var closed = false;
        bridge(channel, (call) async {
          if (call.method == 'pickPdf') return {'id': 8, 'count': 3};
          if (call.method == 'closePdf') {
            closed = true;
            return null;
          }
          expect(call.method, 'page');
          if (!call.arguments['thumbnail']) {
            rendered.add(call.arguments['index']);
            if (fail && rendered.length == 2) {
              throw PlatformException(code: 'pdf');
            }
          }
          return {'width': 842, 'height': 595, 'bytes': pixel};
        });
        await press(t, 'Import PDF');
        await t.enterText(find.byType(TextFormField).first, '2');
        await t.pump(const Duration(milliseconds: 400));
        await t.pumpAndSettle();
        await t.tap(find.text('Import 2 pages'));
        await t.pumpAndSettle();
        expect(rendered, [1, 2]);
        expect(closed, true);
        expect(store.pending, hasLength(fail ? 0 : 2));
        expect(get().pages, hasLength(fail ? 1 : 3));
        if (!fail) {
          expect(get().pages[1]['elements'].single['pdfPage'], 2);
          await press(t, 'Undo');
          expect(get().pages, hasLength(1));
          await press(t, 'Redo');
          expect(get().pages, hasLength(3));
        }
        await closeJournal(t);
      },
    );
  }
}
