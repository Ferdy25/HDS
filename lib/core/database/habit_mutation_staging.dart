import 'dart:convert';
import 'dart:math';

import '../../features/habits/domain/habit_execution_scope.dart';
import 'hds_database.dart';
import 'workspace_key.dart';

/// Local staging only. Never sends data or assigns a server base version.
/// The existing snapshot remains the local UI source of truth.
class HabitMutationStaging {
  static final _random = Random.secure();

  static Future<void> createTables(HdsDatabase db) async {
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS hds_habit_record_index (
        record_key TEXT PRIMARY KEY NOT NULL,
        section TEXT NOT NULL,
        record_id TEXT NOT NULL,
        payload_json TEXT NOT NULL
      )
    ''');
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS hds_habit_mutation_staging (
        sequence INTEGER PRIMARY KEY AUTOINCREMENT,
        mutation_id TEXT NOT NULL UNIQUE,
        record_key TEXT NOT NULL,
        section TEXT NOT NULL,
        record_id TEXT NOT NULL,
        operation TEXT NOT NULL CHECK (operation IN ('upsert', 'delete')),
        payload_json TEXT,
        status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status = 'PENDING'),
        created_at TEXT NOT NULL,
        CHECK ((operation = 'delete' AND payload_json IS NULL) OR
               (operation = 'upsert' AND payload_json IS NOT NULL))
      )
    ''');
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS hds_habit_sync_blocker (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        reason TEXT NOT NULL
      )
    ''');
  }

  static String _mutationId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  static dynamic _canonical(dynamic value) {
    if (value is Map) {
      final keys = value.keys.cast<String>().toList()..sort();
      return {for (final key in keys) key: _canonical(value[key])};
    }
    if (value is List) {
      return value.map(_canonical).toList();
    }
    return value;
  }

  static Map<String, _Record> _records(Map<String, dynamic> snapshot) {
    final result = <String, _Record>{};
    void add(String section, String id, Map<String, dynamic> value) {
      if (id.isEmpty) {
        throw const FormatException('Habit record has no identity');
      }
      final key = jsonEncode([section, id]);
      if (result.containsKey(key)) {
        throw const FormatException('Duplicate local habit record identity');
      }
      result[key] = _Record(section, id, jsonEncode(_canonical(value)));
    }

    String idOf(Map<String, dynamic> row) => row['id']?.toString() ?? '';
    final dates = snapshot['habitsByDate'] as Map? ?? {};
    for (final entry in dates.entries) {
      for (final raw in entry.value as List) {
        final row = Map<String, dynamic>.from(raw as Map);
        // Generated recurring occurrences are a local cache. Their explicit
        // completion, schedule and exception overrides are recorded below.
        if (row['isOccurrence'] == true) {
          continue;
        }
        add('habitsByDate', idOf(row), {
          'date': entry.key.toString(),
          'habit': HabitExecutionScope.sharedFields(row),
        });
      }
    }
    for (final section in [
      'recurringHabits',
      'archivedHabits',
      'archivedRecurringHabits',
      'archivedOccurrences',
    ]) {
      for (final raw in snapshot[section] as List? ?? []) {
        final row = Map<String, dynamic>.from(raw as Map);
        add(section, idOf(row), HabitExecutionScope.sharedFields(row));
      }
    }
    for (final section in [
      'completionOverrides',
      'scheduleOverrides',
      'occurrenceExceptions',
    ]) {
      final values = snapshot[section] as Map? ?? {};
      for (final entry in values.entries) {
        final value = section == 'scheduleOverrides' && entry.value is Map
            ? HabitExecutionScope.sharedFields(
                Map<String, dynamic>.from(entry.value as Map),
              )
            : entry.value;
        if (section == 'scheduleOverrides' && value is Map && value.isEmpty) {
          continue;
        }
        add(section, entry.key.toString(), {'value': value});
      }
    }
    return result;
  }

  /// Must be called inside the same transaction as the snapshot write, or
  /// inside a backfill transaction for a snapshot already persisted on disk.
  static Future<void> stage(HdsDatabase db, String payload) async {
    if (db.workspaceKey == guestWorkspaceKey) {
      return;
    }
    final Map<String, _Record> next;
    try {
      next = _records(jsonDecode(payload) as Map<String, dynamic>);
    } on FormatException {
      // Some legacy archives can lack a stable ID. Keep the local snapshot
      // readable and block future network sync until identities are repaired.
      // Do not invent IDs, discard records or emit a partial delta.
      await db.customStatement(
        'INSERT INTO hds_habit_sync_blocker (id, reason) VALUES (1, ?) '
        'ON CONFLICT(id) DO UPDATE SET reason = excluded.reason',
        ['invalid_or_duplicate_record_identity'],
      );
      return;
    }
    await db.customStatement('DELETE FROM hds_habit_sync_blocker WHERE id = 1');
    final previous = <String, _Record>{};
    final rows = await db
        .customSelect('SELECT * FROM hds_habit_record_index')
        .get();
    for (final row in rows) {
      previous[row.read<String>('record_key')] = _Record(
        row.read<String>('section'),
        row.read<String>('record_id'),
        row.read<String>('payload_json'),
      );
    }
    final keys = {...previous.keys, ...next.keys}.toList()..sort();
    for (final key in keys) {
      final before = previous[key];
      final after = next[key];
      if (before?.payload == after?.payload) {
        continue;
      }
      final record = after ?? before!;
      await db.customStatement(
        'INSERT INTO hds_habit_mutation_staging '
        '(mutation_id, record_key, section, record_id, operation, payload_json, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          _mutationId(),
          key,
          record.section,
          record.id,
          after == null ? 'delete' : 'upsert',
          after?.payload,
          DateTime.now().toUtc().toIso8601String(),
        ],
      );
      if (after == null) {
        await db.customStatement(
          'DELETE FROM hds_habit_record_index WHERE record_key = ?',
          [key],
        );
      } else {
        await db.customStatement(
          'INSERT INTO hds_habit_record_index '
          '(record_key, section, record_id, payload_json) VALUES (?, ?, ?, ?) '
          'ON CONFLICT(record_key) DO UPDATE SET payload_json = excluded.payload_json',
          [key, after.section, after.id, after.payload],
        );
      }
    }
  }
}

class _Record {
  const _Record(this.section, this.id, this.payload);
  final String section;
  final String id;
  final String payload;
}
