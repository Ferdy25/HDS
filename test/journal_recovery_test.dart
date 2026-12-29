import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/edit_history.dart';

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/journal/presentation/creative_editor.dart';
import 'package:hds/features/journal/presentation/journal_media.dart';

import 'journal_garden_test.dart' show openDevice;
import 'journal_studio_test.dart' show example;
import 'journal_ink_test.dart' show press, closeJournal;

void main() {
  test(
    'Heavy V12.14 journals decrypt, reopen and share old eraser geometry',
    () async {
      final cipher = JournalCipher(await AesGcm.with256bits().newSecretKey());
      final line = [
        for (int i = 0; i < 6500; i++) [i * .2, (i % 33) * 1.0],
      ];
      final doc = <String, dynamic>{
        'pages': [
          {
            'strokes': [
              for (int i = 0; i < 6; i++)
                {
                  'id': 'ink$i',
                  'points': [
                    [4, 8],
                    [120, 130],
                  ],
                  'cuts': [
                    {'r': 9, 'points': line},
                  ],
                },
            ],
          },
        ],
      };
      final bytes = await cipher.seal('legacy', doc);
      final read = await cipher.open('legacy', bytes);
      final ink = read['pages'].first['strokes'];
      expect(
        identical(
          ink.first['cuts'][0]['points'],
          ink.last['cuts'][0]['points'],
        ),
        isTrue,
      );
      expect(jsonEncode(read), jsonEncode(doc));
      final history = EditHistory();
      final changed = copyJournalMap(read);
      changed['pages'][0]['strokes'][0]['cuts'].add({
        'r': 8,
        'points': [
          [72, 9],
        ],
      });
      history.record(read, changed);
      final reverted = history.apply(changed, forward: false);
      expect(reverted['pages'][0]['strokes'][0]['cuts'], hasLength(1));
      expect(changed['pages'][0]['strokes'][0]['cuts'], hasLength(2));
      expect(
        jsonEncode(history.apply(reverted, forward: true)),
        jsonEncode(changed),
      );
    },
  );
  testWidgets(
    'When 12pt is selected after opening the text box, Done keeps line spacing',
    (t) async {
      final current = await openDevice(t, lined: false);
      await press(t, 'Type');
      await t.tapAt(const Offset(60, 340));
      await t.pumpAndSettle();
      await t.tap(find.text('23'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('number-Font size')), '12');
      await t.pump();
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), 'aaaa\nbbbb\ncccc');
      await t.pumpAndSettle();
      final e = (current().pages.last['elements'] as List).single;
      expect(e['runs'].first['style']['size'], 12);
      final editor = t.renderObject<RenderEditable>(
        find
            .byElementPredicate(
              (e) =>
                  e is RenderObjectElement && e.renderObject is RenderEditable,
            )
            .first,
      );
      double before(int i) =>
          editor.getLocalRectForCaret(TextPosition(offset: i)).top;
      final pitch = before(5) - before(0);
      await press(t, 'Done');
      final text = t.renderObject<RenderParagraph>(
        find
            .byWidgetPredicate(
              (w) =>
                  w is RichText && w.text.toPlainText() == 'aaaa\nbbbb\ncccc',
            )
            .first,
      );
      double after(int i) =>
          text.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dy;
      expect(after(5) - after(0), closeTo(pitch, 1.1));
      expect(after(10) - after(5), closeTo(pitch, 1.1));
      await closeJournal(t);
    },
  );

  test('Clip timestamps clamp to the movie without duplicating media', () {
    expect(videoBounds(30000, 1800, 21100), (1800, 21100));
    expect(videoBounds(30000, -4, 50000), (0, 30000));
    expect(videoBounds(30000, 51000, 45000), (29850, 30000));
    expect(videoBounds(80, 20, 40), (0, 80));
  });
  testWidgets('Legacy self-intersecting cuts preview and reopen safely', (
    t,
  ) async {
    final d = example();
    final page = newJournalPage();
    final path = [
      for (var i = 0; i < 7500; i++) [100.0 + i % 84, 100.0 + (i * 31) % 130],
    ];
    page['strokes'] = [
      for (int i = 0; i < 10; i++)
        {
          'id': 's$i',
          'tool': 'Highlighter',
          'width': 12.0,
          'ink': 0xffffa101,
          'opacity': .52,
          'points': [
            [18.0, 99.0 + i * 10],
            [404.0, 99.0 + i * 10],
          ],
          'cuts': [
            {'points': path, 'r': 11.0},
            null,
            {
              'points': [
                [1],
              ],
              'r': 4.0,
            },
          ],
        },
    ];
    for (int i = 0; i < 2; i++) {
      await t.pumpWidget(MaterialApp(home: PagePreview(d, page)));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    }
  });
  testWidgets(
    '12 pt on ruled paper keeps the same baselines when Done is pressed',
    (t) async {
      final current = await openDevice(t);
      await press(t, 'Type');
      await t.tap(find.text('23'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('number-Font size')), '12');
      await t.pump();
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(70, 355));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), 'aaaa\nbbbb\ncccc');
      await t.pumpAndSettle();
      final e = (current().pages.last['elements'] as List).single;
      expect(e['fontSize'], 12);
      final editor = t.renderObject<RenderEditable>(
        find
            .byElementPredicate(
              (e) =>
                  e is RenderObjectElement && e.renderObject is RenderEditable,
            )
            .first,
      );
      double before(int i) =>
          editor.getLocalRectForCaret(TextPosition(offset: i)).top;
      final pitch = before(5) - before(0);
      expect(pitch, closeTo(28, 1.1));
      await press(t, 'Done');
      final text = t.renderObject<RenderParagraph>(
        find
            .byWidgetPredicate(
              (w) =>
                  w is RichText && w.text.toPlainText() == 'aaaa\nbbbb\ncccc',
            )
            .first,
      );
      double after(int i) =>
          text.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dy;
      expect(after(5) - after(0), closeTo(pitch, 1.1));
      expect(after(10) - after(5), closeTo(pitch, 1.1));
      expect(e['h'], greaterThanOrEqualTo(84));
      await closeJournal(t);
    },
  );
  testWidgets('Fine brush, ball and fountain pens have different footprints', (
    t,
  ) async {
    Future<Uint8List> render(String tool) async {
      final page = newJournalPage()
        ..['strokes'] = [
          {
            'id': '1',
            'tool': tool,
            'nibVersion': 2,
            'width': 1.6,
            'ink': 0xff171717,
            'flatness': .26,
            'points': [
              [15.0, 110.0],
              [402.0, 110.0],
            ],
          },
        ];
      await t.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: const ValueKey('pen-test'),
            child: PagePreview(example(), page),
          ),
        ),
      );
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('pen-test')),
      );
      return (await t.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        return bytes!.buffer.asUint8List();
      }))!;
    }

    final a = await render('Ball Pen'),
        b = await render('Fountain Pen'),
        c = await render('Brush Pen');
    expect(a, isNot(orderedEquals(b)));
    expect(b, isNot(orderedEquals(c)));
    expect(a, isNot(orderedEquals(c)));
  });
}
