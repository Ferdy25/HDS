import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/habits/data/habit_store.dart';
import 'package:hds/features/habits/presentation/widgets/habit_time_panel.dart';
import 'package:hds/features/journal/presentation/creative_editor.dart';

void main() {
  test('Compact snapshot reproduces generated days and preserves edits', () {
    final store = HabitStore(seed: false);
    final first = DateTime(2027, 1, 1);
    store.addHabit(
      title: 'Read',
      category: 'Learning',
      duration: 15,
      startHour: 9,
      startMinute: 0,
      date: first,
      repeat: 'Daily',
    );
    for (var i = 1; i <= 30; i++) {
      store.habitsForDate(DateTime(2027, 1, i));
    }
    store.habitsForDate(first).single['title'] = 'Local change';
    final compact = store.compactPersistenceSnapshot();
    expect(
      jsonEncode(compact).length,
      lessThan(jsonEncode(store.exportPersistenceSnapshot()).length),
    );
    final copy = HabitStore(seed: false)..restorePersistenceSnapshot(compact);
    for (var i = 1; i <= 30; i++) {
      final date = DateTime(2027, 1, i);
      expect(copy.habitsForDate(date), store.habitsForDate(date));
    }
    copy.dispose();
    store.dispose();
  });
  test('Note list styles replace one another without stacking', () {
    final list = formatNoteLines('Read\nWrite', 'number');
    expect(list, '1. Read\n2. Write');
    expect(formatNoteLines(list, 'bullet'), '• Read\n• Write');
    expect(formatNoteLines(list, 'plain'), 'Read\nWrite');
    expect(readableNoteInk(0xFFFFFFFF, 0xFFFFFFFF), Colors.black);
  });
  testWidgets('Time picker uses a draft until Apply', (tester) async {
    int? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HabitTimePanel(
            start: 384,
            minutes: 30,
            mode: 'Duration',
            onApply: (start, minutes, mode) {
              saved = minutes;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15m'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.textContaining('06:39'), findsOneWidget);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(saved, 15);
  });
}
