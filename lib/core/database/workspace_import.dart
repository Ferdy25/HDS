import 'dart:convert';

import '../../features/journal/data/creative_repository.dart';
import '../../features/habits/data/habit_store.dart';
import 'hds_database.dart';
import 'workspace_key.dart';

/// Local migration only. Guest stays intact. Existing account rows are never
/// overwritten. The marker lives in the same transaction as the copied rows.
class WorkspaceImport {
  static const marker = 'workspace-entry-v1';
  static const imported = 'guest-copied';
  static const fresh = 'fresh';
  static const complete = 'guest-import-complete';

  static const tables = [
    'habits',
    'habit_occurrences',
    'habit_completions',
    'habit_schedule_overrides',
    'habit_exceptions',
    'habit_archives',
    'journals',
    'habit_events',
    'habit_store_snapshots',
  ];

  static Future<String?> decision(HdsDatabase db) async {
    final row = await (db.select(
      db.habitStoreSnapshots,
    )..where((t) => t.id.equals(marker))).getSingleOrNull();
    return row?.payloadJson;
  }

  static Future<void> mark(HdsDatabase db, String value) async {
    await db
        .into(db.habitStoreSnapshots)
        .insertOnConflictUpdate(
          HabitStoreSnapshotsCompanion.insert(
            id: marker,
            payloadJson: value,
            updatedAt: DateTime.now(),
          ),
        );
  }

  static Future<bool> hasData(HdsDatabase db) async {
    for (final table in tables) {
      final rows = await db.customSelect('SELECT * FROM "$table"').get();
      if (rows.any(
        (r) => table != 'habit_store_snapshots' || r.data['id'] != marker,
      )) {
        return true;
      }
    }
    return false;
  }

  static Future<void> copyGuest({
    required HdsDatabase guest,
    required HdsDatabase target,
    required CreativeRepository guestJournal,
    required CreativeRepository accountJournal,
    required HabitStore guestStore,
  }) async {
    if (guest.workspaceKey != guestWorkspaceKey ||
        target.workspaceKey == guestWorkspaceKey ||
        identical(guest, target)) {
      throw StateError('Invalid workspace import');
    }
    final previous = await decision(target);
    if (previous == imported || previous == complete) {
      return;
    }
    if (previous != null || await hasData(target)) {
      throw StateError(
        'Account already has data; automatic merge is disabled.',
      );
    }

    // Read a consistent local snapshot with Guest inactive.
    final copies = await guest.transaction(() async {
      final result = <String, List<Map<String, dynamic>>>{};
      for (final table in tables) {
        result[table] =
            (await guest.customSelect('SELECT * FROM "$table"').get())
                .where(
                  (r) =>
                      table != 'habit_store_snapshots' ||
                      r.data['id'] != marker,
                )
                .map((r) => Map<String, dynamic>.from(r.data))
                .toList();
      }
      return result;
    });
    final snapshots = copies['habit_store_snapshots']!;
    if (!snapshots.any((row) => row['id'] == 'habit-store-v1')) {
      // Preserve the actual Guest projection, including recurring definitions.
      snapshots.add({
        'id': 'habit-store-v1',
        'payload_json': jsonEncode(guestStore.exportPersistenceSnapshot()),
        'updated_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      });
    }
    for (final row in copies['journals']!) {
      final id = row['id'] as String;
      if (!isCreativeId(id)) {
        continue;
      }
      final source = await guestJournal.cipherForTransfer();
      final destination = await accountJournal.cipherForTransfer();
      final data = await source.open(id, row['content'] as String);
      final sealed = await destination.seal(id, data);
      final verified = await destination.open(id, sealed);
      if (jsonEncode(data) != jsonEncode(verified)) {
        throw StateError('Journal transfer verification failed');
      }
      row['content'] = sealed;
    }

    await target.transaction(() async {
      if (await decision(target) != null || await hasData(target)) {
        throw StateError('Account changed before import');
      }
      for (final row in copies['journals']!) {
        final id = row['id'] as String;
        if (isCreativeId(id)) {
          await guestJournal.transferMedia(id, accountJournal);
        }
      }
      for (final table in tables) {
        final rows = copies[table]!;
        for (final row in rows) {
          final columns = row.keys.map((key) => '"$key"').join(', ');
          final values = List.filled(row.length, '?').join(', ');
          await target.customStatement(
            'INSERT INTO "$table" ($columns) VALUES ($values)',
            row.values.toList(),
          );
        }
        final check = await target.customSelect('SELECT * FROM "$table"').get();
        if (check.length != rows.length) {
          throw StateError('Workspace import verification failed');
        }
        final expected = {for (final row in rows) row['id']: row};
        for (final row in check) {
          final original = expected[row.data['id']];
          if (original == null ||
              original.length != row.data.length ||
              original.entries.any((e) => row.data[e.key] != e.value)) {
            throw StateError('Workspace import verification failed');
          }
        }
      }
      await mark(target, imported);
    });
  }
}
