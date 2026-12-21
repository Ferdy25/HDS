import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/database/habit_store_persistence.dart';
import 'package:hds/core/database/workspace_key.dart';
import 'package:hds/features/habits/data/habit_store.dart';
import 'package:hds/features/habits/domain/habit_execution_scope.dart';
import 'package:hds/features/habits/presentation/widgets/habit_execution_settings.dart';

void main() {
  test(
    'legacy and invalid scope fail closed, existing feature defaults remain',
    () {
      final settings = normalizeHabitSettings({
        'appLockScope': 'unknown',
      }, 'High');
      for (final key in HabitExecutionScope.keys.values) {
        expect(settings[key], HabitExecutionScope.device);
      }
      expect(settings['focusEnabled'], true);
      expect(settings['appLockEnabled'], true);
      expect(settings['antiInterventionEnabled'], true);
      expect(settings['reminderEnabled'], true);
      expect(HabitExecutionScope.sharedFields(settings), isEmpty);
    },
  );
  test('four scopes are independent; explicit all false is preserved', () {
    final values = normalizeHabitSettings({
      'reminderEnabled': false,
      'reminderScope': 'all',
      'focusEnabled': true,
      'focusScope': 'device',
      'appLockEnabled': true,
      'appLockScope': 'all',
      'antiInterventionScope': 'device',
    }, 'Low');
    expect(HabitExecutionScope.sharedFields(values), {
      'reminderScope': 'all',
      'reminderEnabled': false,
      'appLockScope': 'all',
      'appLockEnabled': true,
    });
  });
  test('scope survives local HabitStore read and snapshot roundtrip', () {
    final store = HabitStore(seed: false);
    addTearDown(store.dispose);
    store.restorePersistenceSnapshot({
      'habitsByDate': {
        '2026-12-16': [
          {
            'id': 'a',
            'priority': 'Low',
            'focusEnabled': true,
            'focusScope': 'all',
            'antiInterventionScope': 'all',
          },
        ],
      },
    });
    final habit = store.habitsByDate['2026-12-16']!.single;
    expect(store.executionSettingsFor(habit)['focusScope'], 'all');
    expect(store.executionSettingsFor(habit)['antiInterventionScope'], 'all');
    expect(store.executionSettingsFor(habit)['appLockScope'], 'device');
    final copy = HabitStore(seed: false);
    addTearDown(copy.dispose);
    copy.restorePersistenceSnapshot(
      jsonDecode(jsonEncode(store.exportPersistenceSnapshot()))
          as Map<String, dynamic>,
    );
    expect(
      copy.executionSettingsFor(
        copy.habitsByDate['2026-12-16']!.single,
      )['focusScope'],
      'all',
    );
  });
  test('device-only changes stay local, shared scope change enters staging', () async {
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
    Map<String, dynamic> snapshot(bool reminder, String scope) => {
      'habitsByDate': {
        '2026-12-16': [
          {
            'id': 'a',
            'title': 'A',
            'reminderEnabled': reminder,
            'reminderScope': scope,
          },
        ],
      },
    };
    Future<List<Map<String, dynamic>>> rows() async =>
        (await db
                .customSelect(
                  'SELECT * FROM hds_habit_mutation_staging ORDER BY sequence',
                )
                .get())
            .map((r) => r.data)
            .toList();
    store.restorePersistenceSnapshot(snapshot(true, 'device'));
    await persistence.flush();
    expect(await rows(), hasLength(1));
    expect(
      jsonDecode((await rows()).single['payload_json'] as String)['habit'],
      {'id': 'a', 'title': 'A'},
    );
    store.restorePersistenceSnapshot(snapshot(false, 'device'));
    await persistence.flush();
    expect(await rows(), hasLength(1));
    final saved = (await db.select(db.habitStoreSnapshots).get()).single;
    expect(
      jsonDecode(
        saved.payloadJson,
      )['habitsByDate']['2026-12-16'][0]['reminderEnabled'],
      false,
    );
    store.restorePersistenceSnapshot(snapshot(false, 'all'));
    await persistence.flush();
    expect(await rows(), hasLength(2));
    expect(
      jsonDecode(
        (await rows()).last['payload_json'] as String,
      )['habit']['reminderScope'],
      'all',
    );
    store.restorePersistenceSnapshot(snapshot(false, 'device'));
    await persistence.flush();
    expect(await rows(), hasLength(3));
    expect(jsonDecode((await rows()).last['payload_json'] as String)['habit'], {
      'id': 'a',
      'title': 'A',
    });
  });
}
