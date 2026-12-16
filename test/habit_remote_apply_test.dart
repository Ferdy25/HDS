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

  Future<void> receive(int version, {bool deleted = false}) async {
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
              'priority': 'Low',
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
