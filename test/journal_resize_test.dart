import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/journal/domain/edit_history.dart';

import 'journal_garden_test.dart' show openDevice;
import 'journal_ink_test.dart' show closeJournal, ink, press;

void main() {
  test('History restores resized legacy cut maps without touching other pages', () {
    final untouched = <String, dynamic>{'id': 'other-page'};
    JournalMap frame(double factor) => {
      'pages': [
        {
          'strokes': [
            {
              'id': 'ink',
              'width': 4.0 * factor,
              'points': [
                [8.0 * factor, 12.0 * factor, .65],
                [20.0 * factor, 25.0 * factor, .8],
              ],
              'cuts': [
                <dynamic, dynamic>{
                  'r': 5.0 * factor,
                  'points': [
                    [6.0 * factor, 7.0 * factor],
                    [15.0 * factor, 17.0 * factor],
                  ],
                },
              ],
            },
          ],
        },
        untouched,
      ],
    };
    final before = frame(1);
    final resized = frame(2);
    final history = EditHistory()..record(before, resized);
    final reopened = EditHistory()..restore(history.export());
    final undone = reopened.apply(resized, forward: false);
    expect(undone, equals(before));
    expect(resized, equals(frame(2)));
    expect(identical(undone['pages'][1], untouched), isTrue);
    expect(undone['pages'][0]['strokes'][0]['cuts'][0], isA<JournalMap>());

    final redone = reopened.apply(undone, forward: true);
    expect(redone, equals(resized));
    expect(undone, equals(before));
    expect(redone['pages'][0]['strokes'][0]['points'][0][2], .65);
    expect(redone['pages'][0]['strokes'][0]['cuts'][0], isA<JournalMap>());
    expect(identical(redone['pages'][1], untouched), isTrue);
  });

  testWidgets('Width reflows text without changing explicit Enter or font', (t) async {
    final get = await openDevice(t, lined: false);
    await press(t, 'Type');
    final center = t.getCenter(find.byType(PageView));
    await t.tapAt(Offset(46, center.dy - 100));
    await t.pumpAndSettle();
    const text = 'Satu dua tiga empat lima enam tujuh\nBaris tetap';
    await t.enterText(find.byType(TextFormField), text);
    await t.pumpAndSettle();
    await press(t, 'Done');
    JournalMap item() => get().pages.last['elements'].single as JournalMap;
    final before = copyJournalMap(item());
    final left = find.byKey(const ValueKey('handle-Left'));
    await t.drag(left, const Offset(115, 0));
    await t.pumpAndSettle();
    final narrow = copyJournalMap(item());
    expect(narrow['w'], lessThan(before['w'] as num));
    expect(narrow['h'], greaterThan(before['h'] as num));
    expect(narrow['text'], text);
    expect(narrow['fontSize'], before['fontSize']);
    await t.drag(left, const Offset(-100, 0));
    await t.pumpAndSettle();
    expect(item()['h'], lessThan(narrow['h'] as num));
    expect(item()['text'], text);
    await press(t, 'Undo');
    expect(item()['w'], narrow['w']);
    expect(item()['h'], narrow['h']);
    await press(t, 'Redo');
    expect(item()['h'], lessThan(narrow['h'] as num));
    expect(item()['text'], text);
    await closeJournal(t);
  });

  testWidgets('Resize ink keeps the erased path, pressure and undo together', (t) async {
    final get = await openDevice(t, lined: false);
    await press(t, 'Draw');
    final center = t.getCenter(find.byType(PageView));
    await t.dragFrom(center - const Offset(65, 0), const Offset(130, 0));
    await t.pumpAndSettle();
    await press(t, 'Eraser');
    await t.dragFrom(center - const Offset(0, 20), const Offset(0, 40));
    await t.pumpAndSettle();
    final before = copyJournalMap(ink(get).single);
    expect(before['cuts'], isNotEmpty);
    await press(t, 'Object');
    await t.tapAt(center - const Offset(45, 0));
    await t.pumpAndSettle();
    final handle = find.byKey(const ValueKey('ink-scale-SE'));
    expect(handle.hitTestable(), findsOneWidget);
    await t.drag(handle, const Offset(35, 24));
    await t.pumpAndSettle();
    expect(ink(get).single['cuts'], everyElement(isA<JournalMap>()));
    final large = copyJournalMap(ink(get).single);
    expect(large['width'], greaterThan(before['width'] as num));
    expect(large['points'], isNot(equals(before['points'])));
    expect(large['cuts'], isNot(equals(before['cuts'])));
    expect((large['points'] as List).length, (before['points'] as List).length);
    final oldCut = (before['cuts'] as List).first as Map;
    final largeCut = (large['cuts'] as List).first as Map;
    expect(largeCut['r'], greaterThan(oldCut['r'] as num));
    await t.drag(handle, const Offset(-24, -14));
    await t.pumpAndSettle();
    expect(ink(get).single['width'], lessThan(large['width'] as num));
    await press(t, 'Undo');
    expect(ink(get).single, equals(large));
    await press(t, 'Undo');
    expect(ink(get).single, equals(before));
    await press(t, 'Redo');
    expect(ink(get).single, equals(large));
    expect(ink(get).single['cuts'], everyElement(isA<JournalMap>()));
    await closeJournal(t);
  });
}
