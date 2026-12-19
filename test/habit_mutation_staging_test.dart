import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/habit_store_persistence.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/database/habit_mutation_staging.dart';
import 'package:hds/core/database/workspace_key.dart';
import 'package:hds/features/habits/data/habit_store.dart';

Map<String, dynamic> snapshot(String a, {bool includeB = true}) => {
  'habitsByDate': {
    '2026-12-16': [
      {'id': 'a', 'title': a},
      if (includeB) {'id': 'b', 'title': 'B'},
      {'id': 'r__2026-12-16', 'isOccurrence': true, 'masterId': 'r'},
    ],
  },
  'recurringHabits': [
    {'id': 'r', 'title': 'Recurring'},
  ],
};

Future<List<Map<String, dynamic>>> pending(HdsDatabase db) async =>
    (await db
            .customSelect(
              'SELECT * FROM hds_habit_mutation_staging ORDER BY sequence',
            )
            .get())
        .map((row) => row.data)
        .toList();

void main() {
  test(
    'only changed habit is staged; delete is recorded; derived cache excluded',
    () async {
      final db = HdsDatabase.forTesting(
        NativeDatabase.memory(),
        workspaceKey: accountWorkspaceKey('a'),
      );
      addTearDown(db.close);
      final store = HabitStore(seed: false);
      addTearDown(store.dispose);
      final persistence = await HabitStorePersistence.attach(
        db: db,
        store: store,
      );
      addTearDown(persistence.shutdown);
      store.restorePersistenceSnapshot(snapshot('A'));
      await persistence.flush();
      expect(await pending(db), hasLength(3));
      store.restorePersistenceSnapshot(snapshot('A changed'));
      await persistence.flush();
      final updated = await pending(db);
      expect(updated, hasLength(4));
      expect(updated.last['record_id'], 'a');
      expect(updated.last['operation'], 'upsert');
      store.restorePersistenceSnapshot(snapshot('A changed', includeB: false));
      await persistence.flush();
      final deleted = await pending(db);
      expect(deleted, hasLength(5));
      expect(deleted.last['record_id'], 'b');
      expect(deleted.last['operation'], 'delete');
      expect(deleted.last['payload_json'], isNull);
      store.restorePersistenceSnapshot(snapshot('A changed', includeB: false));
      await persistence.flush();
      expect(await pending(db), hasLength(5));
    },
  );

  test('backfill and reattach do not duplicate pending rows', () async {
    final db = HdsDatabase.forTesting(
      NativeDatabase.memory(),
      workspaceKey: accountWorkspaceKey('a'),
    );
    addTearDown(db.close);
    await db
        .into(db.habitStoreSnapshots)
        .insert(
          HabitStoreSnapshotsCompanion.insert(
            id: 'habit-store-v1',
            payloadJson: jsonEncode(snapshot('Old')),
            updatedAt: DateTime.now(),
          ),
        );
    final a = HabitStore(seed: false);
    final first = await HabitStorePersistence.attach(db: db, store: a);
    await first.shutdown();
    a.dispose();
    final b = HabitStore(seed: false);
    addTearDown(b.dispose);
    final second = await HabitStorePersistence.attach(db: db, store: b);
    addTearDown(second.shutdown);
    expect(await pending(db), hasLength(3));
    expect(b.habitsByDate['2026-12-16']!.first['title'], 'Old');
  });

  test('guest never stages; account index is independent', () async {
    final guest = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(guest.close);
    final account = HdsDatabase.forTesting(
      NativeDatabase.memory(),
      workspaceKey: accountWorkspaceKey('a'),
    );
    addTearDown(account.close);
    final payload = jsonEncode(snapshot('Guest'));
    await guest.transaction(() => HabitMutationStaging.stage(guest, payload));
    expect(await pending(guest), isEmpty);
    expect(await pending(account), isEmpty);
    await account.transaction(
      () => HabitMutationStaging.stage(account, payload),
    );
    expect(await pending(account), hasLength(3));
    expect(await pending(guest), isEmpty);
  });

  test(
    'legacy record without identity retains snapshot and blocks staging',
    () async {
      final db = HdsDatabase.forTesting(
        NativeDatabase.memory(),
        workspaceKey: accountWorkspaceKey('a'),
      );
      addTearDown(db.close);
      final store = HabitStore(seed: false);
      addTearDown(store.dispose);
      final persistence = await HabitStorePersistence.attach(
        db: db,
        store: store,
      );
      addTearDown(persistence.shutdown);
      store.restorePersistenceSnapshot({
        'archivedHabits': [
          {'title': 'Legacy archive'},
        ],
      });
      await persistence.flush();
      expect(await pending(db), isEmpty);
      expect(
        await db.customSelect('SELECT * FROM hds_habit_sync_blocker').get(),
        hasLength(1),
      );
      final saved = (await db.select(db.habitStoreSnapshots).get()).single;
      expect(
        jsonDecode(saved.payloadJson)['archivedHabits'][0]['title'],
        'Legacy archive',
      );
    },
  );

  test('outbox failure rolls back the snapshot and index', () async {
    final db = HdsDatabase.forTesting(
      NativeDatabase.memory(),
      workspaceKey: accountWorkspaceKey('a'),
    );
    addTearDown(db.close);
    final store = HabitStore(seed: false);
    addTearDown(store.dispose);
    final persistence = await HabitStorePersistence.attach(
      db: db,
      store: store,
    );
    // Intentionally do not call shutdown after failed flush: it rethrows the
    // queued error. dispose removes the listener; no writes are outstanding.
    addTearDown(persistence.dispose);
    store.restorePersistenceSnapshot(snapshot('Before'));
    await persistence.flush();
    await db.customStatement(
      "CREATE TRIGGER reject_staging BEFORE INSERT ON hds_habit_mutation_staging BEGIN SELECT RAISE(ABORT, 'test failure'); END",
    );
    store.restorePersistenceSnapshot(snapshot('After'));
    await expectLater(persistence.flush(), throwsA(anything));
    final row = (await db.select(db.habitStoreSnapshots).get()).single;
    expect(
      jsonDecode(row.payloadJson)['habitsByDate']['2026-12-16'][0]['title'],
      'Before',
    );
    expect(await pending(db), hasLength(3));
    await db.customStatement('DROP TRIGGER reject_staging');
    store.restorePersistenceSnapshot(snapshot('Retry'));
    await persistence.flush();
    expect(await pending(db), hasLength(4));
  });
}
