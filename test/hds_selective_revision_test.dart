import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/presentation/creative_library.dart';
import 'package:hds/core/database/habit_store_persistence.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/habits/data/habit_store.dart';
import 'package:hds/features/habits/presentation/widgets/habit_form_revision.dart';

import 'journal_studio_test.dart' show example, isolated;

void main() {
  test(
    'description creates, updates and reloads without changing ID',
    () async {
      final db = HdsDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final store = HabitStore(seed: false);
      addTearDown(store.dispose);
      final persistence = await HabitStorePersistence.attach(
        db: db,
        store: store,
      );
      final date = DateTime(2027, 1, 3);
      expect(
        store.applyScheduleTransaction(
          date: date,
          targetTitle: 'Reading',
          targetDescription: 'Ten pages',
          targetCategory: 'Learning',
          targetDuration: 15,
          targetStartMinutes: 600,
          targetPriority: 'Low',
          proposals: [],
        ),
        isTrue,
      );
      final habit = store.habitsForDate(date).single;
      expect(habit['description'], 'Ten pages');
      expect(
        store.applyEditScheduleTransaction(
          date: date,
          targetHabit: {...habit, 'description': 'Twenty pages'},
          targetStartMinutes: 600,
          proposals: [],
        ),
        isTrue,
      );
      await persistence.flush();
      await persistence.shutdown();
      final restored = HabitStore(seed: false);
      addTearDown(restored.dispose);
      final adapter = await HabitStorePersistence.attach(
        db: db,
        store: restored,
      );
      addTearDown(adapter.shutdown);
      expect(restored.habitsForDate(date).single['id'], habit['id']);
      expect(
        restored.habitsForDate(date).single['description'],
        'Twenty pages',
      );
    },
  );

  test(
    'folder grouping removal keeps notebook pages, assets and history',
    () async {
      final repo = isolated();
      final other = isolated();
      final original = example();
      final doc = original.withData({...original.data, 'folder': 'halo'});
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      final asset = await repo.putAsset(doc.id, bytes);
      await repo.save(
        doc,
        history: {
          'undo': [1],
          'redo': [2],
        },
      );
      await other.save(doc);
      final different = example();
      await repo.save(
        different.withData({...different.data, 'folder': 'test'}),
      );
      await repo.removeFolder('halo');
      final current = await repo.watch().first;
      final updated = current.singleWhere((d) => d.id == doc.id);
      expect(updated.data['folder'], '');
      expect(updated.pages, doc.pages);
      expect(updated.title, doc.title);
      expect(await repo.readAsset(doc.id, asset), bytes);
      expect((await repo.loadHistory(updated))?['undo'], [1]);
      expect(
        current.singleWhere((d) => d.id == different.id).data['folder'],
        'test',
      );
      expect((await other.watch().first).single.data['folder'], 'halo');
      expect(() => repo.removeFolder(''), throwsArgumentError);
    },
  );

  testWidgets('Library long press cancel and confirm preserve notebook', (
    t,
  ) async {
    final repo = isolated();
    final original = example();
    final doc = original.withData({...original.data, 'folder': 'halo'});
    await t.runAsync(() => repo.save(doc));
    await t.pumpWidget(
      ProviderScope(
        overrides: [creativeRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: Scaffold(body: CreativeShelf(notes: false)),
        ),
      ),
    );
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 60; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 50));
        if (finder.evaluate().isNotEmpty) return;
      }
      expect(finder, findsWidgets);
    }

    await waitFor(find.text('halo'));
    await t.longPress(find.text('All'));
    await t.pumpAndSettle();
    expect(find.text('Delete folder'), findsNothing);
    await t.tap(find.text('halo'));
    await t.pump();
    await t.longPress(find.text('halo'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete folder'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(find.text('halo'), findsOneWidget);
    await t.longPress(find.text('halo'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete folder'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    for (var i = 0; i < 60; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 50));
      if (find.text('halo').evaluate().isEmpty) break;
    }
    expect(find.text('halo'), findsNothing);
    expect((await t.runAsync(() => repo.watch().first))!.single.id, doc.id);
    expect(find.text(doc.title), findsWidgets);
    await t.pumpWidget(const SizedBox());
    // Drift schedules a zero-delay cache cleanup after stream cancellation.
    // Advance the widget test clock so the real repository can finish cleanup.
    await t.pump(const Duration(milliseconds: 1));
  });

  for (final width in [390.0, 1024.0]) {
    testWidgets(
      'form controls accept description, category and priority at $width',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 844);
        addTearDown(t.view.reset);
        final field = TextEditingController();
        addTearDown(field.dispose);
        var category = 'Learning';
        var high = false;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (c, setState) => Column(
                  children: [
                    HabitFormText(controller: field, description: true),
                    HabitCategoryRow(
                      value: category,
                      categories: const ['Learning', 'Health'],
                      onChanged: (v) => setState(() => category = v),
                    ),
                    HabitPrioritySwitch(
                      high: high,
                      onChanged: (v) => setState(() => high = v),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await t.enterText(
          find.byKey(const ValueKey('habit-description')),
          'Practice',
        );
        expect(field.text, 'Practice');
        await t.tap(find.byTooltip('Category'));
        await t.pumpAndSettle();
        await t.tap(find.text('Health'));
        await t.pumpAndSettle();
        expect(category, 'Health');
        await t.tap(find.byType(Switch));
        await t.pumpAndSettle();
        expect(high, isTrue);
        expect(t.takeException(), isNull);
      },
    );
  }
}
