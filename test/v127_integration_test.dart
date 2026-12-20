import 'dart:convert';

import 'package:drift/native.dart';
import 'package:hds/core/database/habit_mutation_staging.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/database/workspace_key.dart';
import 'package:hds/core/sync/habit_remote_apply.dart';
import 'package:hds/core/sync/habit_sync_delivery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/home/presentation/widgets/weekly_date_selector.dart';
import 'package:hds/features/habits/data/habit_store.dart';
import 'package:hds/features/journal/presentation/note_canvas.dart';
import 'package:hds/features/habits/presentation/widgets/habit_time_panel.dart';

void main() {
  test('Enter continues a list and exits an empty marker', () {
    TextEditingValue input(String s) => TextEditingValue(
      text: s,
      selection: TextSelection.collapsed(offset: s.length),
    );
    String enter(String s) =>
        NoteListInput().formatEditUpdate(input(s), input('$s\n')).text;
    expect(enter('9. Test'), '9. Test\n10. ');
    expect(enter('• Test'), '• Test\n• ');
    expect(enter('- Test'), '- Test\n- ');
    expect(enter('- Test\n- '), '- Test\n');
    expect(enter('Other'), 'Other\n');
  });
  testWidgets('Both arrows travel five dates even across months', (
    tester,
  ) async {
    DateTime? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeeklyDateSelector(
            selectedDate: DateTime(2027, 1, 30),
            onDateSelected: (value) => result = value,
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Next five days'));
    await tester.pumpAndSettle();
    expect(result, DateTime(2027, 2, 4));
    await tester.tap(find.byTooltip('Previous five days'));
    await tester.pumpAndSettle();
    expect(result, DateTime(2027, 1, 30));
  });
  testWidgets('Habit and focus sheets expose linked start, end and duration', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HabitTimePanel(
            start: 510,
            minutes: 30,
            mode: 'Duration',
            onApply: (a, b, c) {},
          ),
        ),
      ),
    );
    expect(find.text('08:30 – 09:00'), findsOneWidget);
    await tester.tap(find.text('Time'));
    await tester.pumpAndSettle();
    expect(find.text('Start time'), findsOneWidget);
    expect(find.text('End time'), findsOneWidget);
    // The time range remains visible on the form behind the sheet.
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('30 min · 08:30 – 09:00'),
      ),
      findsOneWidget,
    );
  });
  test(
    'Custom single-date edit survives compact persistence and keeps the series',
    () {
      final first = DateTime(2028, 1, 1);
      final store = HabitStore(seed: false)
        ..addHabit(
          title: 'Read',
          category: 'Learning',
          duration: 20,
          startHour: 9,
          startMinute: 0,
          date: first,
          startDate: first,
          repeat: 'Custom',
          weekdays: [1, 2, 3, 4, 5, 6, 7],
        );
      final id = store.recurringHabits.single['id'].toString();
      expect(
        store.applyRecurringEditScopeTransaction(
          habitId: id,
          selectedDate: first,
          scope: 'thisOccurrence',
          editedHabit: {'title': 'Read today', 'startHour': 10},
        ),
        isTrue,
      );
      final saved = store.compactPersistenceSnapshot();
      final restored = HabitStore(seed: false)
        ..restorePersistenceSnapshot(saved);
      expect(restored.habitsForDate(first).single['title'], 'Read today');
      expect(
        restored.habitsForDate(DateTime(2028, 1, 2)).single['title'],
        'Read',
      );
      expect(restored.recurringHabits.single['repeat'], 'Custom');
      restored.dispose();
      store.dispose();
    },
  );

  test(
    'Two account databases preserve edits, archives and deletion exceptions',
    () async {
      HdsDatabase open() => HdsDatabase.forTesting(
        NativeDatabase.memory(),
        workspaceKey: accountWorkspaceKey('a'),
      );
      final source = open();
      final target = open();
      addTearDown(source.close);
      addTearDown(target.close);
      await HabitSyncDelivery.createTables(target);
      await HabitMutationStaging.createTables(source);
      final a = HabitStore(seed: false);
      final b = HabitStore(seed: false);
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      final versions = <String, int>{};
      var cursor = 0;
      Future<void> replicate() async {
        await source.transaction(
          () => HabitMutationStaging.stage(
            source,
            jsonEncode(a.compactPersistenceSnapshot()),
          ),
        );
        final changes = await source
            .customSelect(
              'SELECT * FROM hds_habit_mutation_staging ORDER BY sequence',
            )
            .get();
        expect(changes, isNotEmpty);
        for (final change in changes) {
          final row = change.data;
          final key = row['record_key'] as String;
          final id = await HabitSyncDelivery.entityId(key);
          final section = row['section'] as String;
          final version = versions.update(id, (v) => v + 1, ifAbsent: () => 1);
          final data = {
            'entity_id': id,
            'entity_type': HabitSyncDelivery.entityType(section),
            'mutation_id': row['mutation_id'],
            'cursor': ++cursor,
            'version': version,
            'operation': row['operation'],
            if (row['operation'] == 'upsert')
              'payload': {
                'section': section,
                'record_id': row['record_id'],
                'record': jsonDecode(row['payload_json'] as String),
              },
          };
          await target.customStatement(
            'INSERT INTO hds_sync_inbox (cursor,mutation_id,change_json) VALUES (?,?,?)',
            [cursor, row['mutation_id'], jsonEncode(data)],
          );
        }
        expect(
          await HabitRemoteApply.apply(
            target,
            isCurrent: () => true,
            approveSharedExecution: true,
          ),
          'applied_${changes.length}',
        );
        final snapshot = await target
            .select(target.habitStoreSnapshots)
            .getSingle();
        b.restorePersistenceSnapshot(
          jsonDecode(snapshot.payloadJson) as Map<String, dynamic>,
        );
        await source.customStatement('DELETE FROM hds_habit_mutation_staging');
      }

      final day = DateTime(2028, 1, 1);
      final tomorrow = DateTime(2028, 1, 2);
      a.addHabit(
        title: 'Study',
        category: 'Learning',
        duration: 15,
        startHour: 9,
        startMinute: 0,
        date: day,
        startDate: day,
        repeat: 'Custom',
        weekdays: [1, 2, 3, 4, 5, 6, 7],
      );
      await replicate();
      expect(b.habitsForDate(day).single['title'], 'Study');
      expect(
        a.applyRecurringEditScopeTransaction(
          habitId: a.recurringHabits.single['id'] as String,
          scope: 'thisOccurrence',
          selectedDate: day,
          editedHabit: {'title': 'Review'},
        ),
        isTrue,
      );
      await replicate();
      expect(b.habitsForDate(day).single['title'], 'Review');
      expect(b.habitsForDate(tomorrow).single['title'], 'Study');
      a.archiveHabit(a.habitsForDate(day).single, day);
      await replicate();
      expect(b.habitsForDate(day), isEmpty);
      a.deleteHabit(a.habitsForDate(tomorrow).single, date: tomorrow);
      await replicate();
      expect(b.habitsForDate(tomorrow), isEmpty);
      expect(b.habitsForDate(DateTime(2028, 1, 3)).single['title'], 'Study');
    },
  );
}
