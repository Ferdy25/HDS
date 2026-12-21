import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/habit_mutation_staging.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/database/workspace_key.dart';
import 'package:hds/core/sync/habit_remote_apply.dart';
import 'package:hds/core/sync/habit_sync_delivery.dart';

void main() {
  late HdsDatabase db;
  final key = jsonEncode(['habitsByDate', 'habit-a']);
  setUp(() async {
    db = HdsDatabase.forTesting(
      NativeDatabase.memory(),
      workspaceKey: accountWorkspaceKey('a'),
    );
    await HabitSyncDelivery.createTables(db);
  });
  tearDown(() async {
    await db.close();
  });

  Future<void> receive(
    int version, {
    bool deleted = false,
    String priority = 'Low',
  }) async {
    final change = {
      'cursor': version,
      'mutation_id': 'remote-$version',
      'entity_type': 'habit',
      'entity_id': await HabitSyncDelivery.entityId(key),
      'operation': deleted ? 'delete' : 'upsert',
      'version': version,
      if (!deleted)
        'payload': {
          'section': 'habitsByDate',
          'record_id': 'habit-a',
          'record': {
            'date': '2026-12-16',
            'habit': {
              'id': 'habit-a',
              'title': 'Habit $version',
              'duration': 30,
              'startHour': 9,
              'startMinute': 0,
              'priority': priority,
            },
          },
        },
    };
    await db.customStatement(
      'INSERT INTO hds_sync_inbox (cursor, mutation_id, change_json) VALUES (?, ?, ?)',
      [version, 'remote-$version', jsonEncode(change)],
    );
  }

  Future<int> count(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
          .read<int>('n');
  Future<Map<String, dynamic>> snapshot() async => jsonDecode(
    (await db.select(db.habitStoreSnapshots).getSingle()).payloadJson,
  ) as Map<String, dynamic>;

  test(
    'High priority inbox waits for consent then applies without sync echo',
    () async {
      await receive(1, priority: 'High');
      expect(
        await HabitRemoteApply.apply(db, isCurrent: () => true),
        'remote_review_required',
      );
      expect(await count('hds_sync_inbox'), 1);
      expect(await count('hds_sync_versions'), 0);
      expect(
        await HabitRemoteApply.apply(
          db,
          isCurrent: () => true,
          approveSharedExecution: true,
        ),
        'applied_1',
      );
      final data = await snapshot();
      final habit = (data['habitsByDate']['2026-12-16'] as List).single as Map;
      expect(habit['priority'], 'High');
      expect(habit['focusScope'], 'device');
      expect(habit['appLockScope'], 'device');
      expect(habit['reminderEnabled'], true);
      expect(await count('hds_sync_inbox'), 0);
      await db.transaction(
        () => HabitMutationStaging.stage(db, jsonEncode(data)),
      );
      expect(await count('hds_habit_mutation_staging'), 0);
      // Ordinary edits to an already reviewed High habit do not demand
      // repeated approval and do not prevent later inbox records.
      await receive(2, priority: 'High');
      expect(
        await HabitRemoteApply.apply(db, isCurrent: () => true),
        'applied_1',
      );
      expect(await count('hds_sync_inbox'), 0);
    },
  );

  test('apply create, edit and delete without staging remote echoes', () async {
    for (var version = 1; version <= 3; version++) {
      await receive(version, deleted: version == 3);
      expect(
        await HabitRemoteApply.apply(db, isCurrent: () => true),
        'applied_1',
      );
      final data = await snapshot();
      final habits = data['habitsByDate']['2026-12-16'] as List;
      if (version == 3) {
        expect(habits, isEmpty);
      } else {
        expect(habits.single['title'], 'Habit $version');
        expect(habits.single['reminderEnabled'], false);
      }
      await db.transaction(
        () => HabitMutationStaging.stage(db, jsonEncode(data)),
      );
      expect(await count('hds_habit_mutation_staging'), 0);
      expect(await count('hds_sync_inbox'), 0);
    }
  });

  test(
    'pending local mutation blocks remote change and preserves inbox',
    () async {
      await db.transaction(
        () => HabitMutationStaging.stage(
          db,
          jsonEncode({
            'habitsByDate': {
              '2026-12-16': [
                {'id': 'habit-a', 'title': 'local'},
              ],
            },
          }),
        ),
      );
      await receive(1);
      expect(
        await HabitRemoteApply.apply(db, isCurrent: () => true),
        'version_conflict_pending',
      );
      expect(await count('hds_habit_mutation_staging'), 1);
      expect(await count('hds_sync_inbox'), 1);
      expect(await count('hds_sync_versions'), 0);
    },
  );

  test(
    'explicit local rebase keeps a simple edit and assigns a new mutation ID',
    () async {
      await receive(1);
      expect(
        await HabitRemoteApply.apply(db, isCurrent: () => true),
        'applied_1',
      );
      final data = await snapshot();
      data['habitsByDate']['2026-12-16'][0]['title'] = 'Local edit';
      await db
          .into(db.habitStoreSnapshots)
          .insertOnConflictUpdate(
            HabitStoreSnapshotsCompanion.insert(
              id: 'habit-store-v1',
              payloadJson: jsonEncode(data),
              updatedAt: DateTime.now(),
            ),
          );
      await db.transaction(
        () => HabitMutationStaging.stage(db, jsonEncode(data)),
      );
      final before =
          (await db
                  .customSelect(
                    'SELECT mutation_id FROM hds_habit_mutation_staging',
                  )
                  .getSingle())
              .read<String>('mutation_id');
      await receive(2);
      expect(
        await HabitRemoteApply.apply(db, isCurrent: () => true),
        'version_conflict_pending',
      );
      expect(
        await HabitRemoteApply.apply(
          db,
          isCurrent: () => true,
          keepLocal: true,
        ),
        'applied_1',
      );
      expect(
        (await snapshot())['habitsByDate']['2026-12-16'][0]['title'],
        'Local edit',
      );
      expect(
        (await db
                .customSelect('SELECT version FROM hds_sync_versions')
                .getSingle())
            .read<int>('version'),
        2,
      );
      expect(
        (await db
                .customSelect(
                  'SELECT mutation_id FROM hds_habit_mutation_staging',
                )
                .getSingle())
            .read<String>('mutation_id'),
        isNot(before),
      );
      expect(await count('hds_sync_inbox'), 0);
    },
  );

  test('explicit local rebase does not resurrect remote deletions', () async {
    await receive(1);
    expect(
      await HabitRemoteApply.apply(db, isCurrent: () => true),
      'applied_1',
    );
    final data = await snapshot();
    data['habitsByDate']['2026-12-16'][0]['title'] = 'Local edit';
    await db.transaction(
      () => HabitMutationStaging.stage(db, jsonEncode(data)),
    );
    await receive(2, deleted: true);
    expect(
      await HabitRemoteApply.apply(db, isCurrent: () => true, keepLocal: true),
      'version_conflict_pending',
    );
    expect(await count('hds_habit_mutation_staging'), 1);
    expect(await count('hds_sync_inbox'), 1);
  });

  test('explicit local rebase retains an uncertain frozen delivery', () async {
    await receive(1);
    expect(
      await HabitRemoteApply.apply(db, isCurrent: () => true),
      'applied_1',
    );
    final data = await snapshot();
    data['habitsByDate']['2026-12-16'][0]['title'] = 'Local edit';
    await db.transaction(
      () => HabitMutationStaging.stage(db, jsonEncode(data)),
    );
    final mutation =
        (await db
                .customSelect(
                  'SELECT mutation_id FROM hds_habit_mutation_staging',
                )
                .getSingle())
            .read<String>('mutation_id');
    await db.customStatement(
      'INSERT INTO hds_sync_delivery (mutation_id, record_key, request_json) VALUES (?, ?, ?)',
      [mutation, key, '{}'],
    );
    await receive(2);
    expect(
      await HabitRemoteApply.apply(db, isCurrent: () => true, keepLocal: true),
      'version_conflict_pending',
    );
    expect(await count('hds_sync_delivery'), 1);
    expect(await count('hds_sync_inbox'), 1);
  });

  test(
    'shared execution requires explicit approval and retains legacy raw policy',
    () {
      final remote = <String, dynamic>{
        'priority': 'Low',
        'focusEnabled': true,
        'focusScope': 'all',
        'antiInterventionEnabled': true,
        'antiInterventionScope': 'all',
        'appLockEnabled': true,
        'appLockScope': 'all',
      };
      expect(
        () => HabitRemoteApply.mergePolicy(remote, null),
        throwsFormatException,
      );
      final approved = HabitRemoteApply.mergePolicy(
        remote,
        null,
        approveSharedExecution: true,
      );
      expect(approved['focusEnabled'], true);
      expect(approved['appLockScope'], 'all');
      expect(approved['antiInterventionEnabled'], true);
      expect(approved['reminderEnabled'], false);
      // Older partial shared policy records remain valid: runtime derives
      // mandatory features without modifying the shared raw values.
      expect(
        HabitRemoteApply.mergePolicy(
          {'focusEnabled': true, 'focusScope': 'all'},
          null,
          approveSharedExecution: true,
        )['focusEnabled'],
        true,
      );
      final localHigh = HabitRemoteApply.mergePolicy(
        {'priority': 'High'},
        null,
        approveSharedExecution: true,
      );
      expect(localHigh['priority'], 'High');
      expect(localHigh['focusEnabled'], true);
      expect(localHigh['appLockEnabled'], true);
      expect(localHigh['antiInterventionEnabled'], true);
      expect(localHigh['focusScope'], 'device');
      expect(localHigh['appLockScope'], 'device');
      expect(localHigh['antiInterventionScope'], 'device');
      expect(
        HabitRemoteApply.mergePolicy(
          {'priority': 'High', 'focusScope': 'all', 'focusEnabled': false},
          null,
          approveSharedExecution: true,
        )['focusEnabled'],
        false,
      );
      expect(
        HabitRemoteApply.mergePolicy(
          {...remote, 'priority': 'High'},
          null,
          approveSharedExecution: true,
        )['priority'],
        'High',
      );
    },
  );

  test('shared focus can retain an existing local intervention preference', () {
    final merged = HabitRemoteApply.mergePolicy(
      {'focusEnabled': true, 'focusScope': 'all'},
      {
        'antiInterventionEnabled': true,
        'antiInterventionScope': 'device',
        'appLockEnabled': false,
        'appLockScope': 'device',
      },
      approveSharedExecution: true,
    );
    expect(merged['antiInterventionScope'], 'device');
    expect(merged['antiInterventionEnabled'], true);
    expect(merged['appLockEnabled'], false);
  });

  test(
    'device-only settings survive remote edit; absent remote reminder is off',
    () {
      final merged = HabitRemoteApply.mergePolicy(
        {'title': 'remote'},
        {'reminderEnabled': true, 'reminderScope': 'device'},
      );
      expect(merged['reminderEnabled'], true);
      expect(merged['reminderScope'], 'device');
      expect(
        HabitRemoteApply.mergePolicy({'title': 'new'}, null)['reminderEnabled'],
        false,
      );
      expect(
        HabitRemoteApply.mergePolicy({
          'reminderEnabled': true,
          'reminderScope': 'all',
        }, null)['reminderScope'],
        'all',
      );
      expect(
        () => HabitRemoteApply.mergePolicy({'priority': 'High'}, null),
        throwsFormatException,
      );
    },
  );
}
