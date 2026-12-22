import '../database/compact_payload.dart';

import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';

import '../../features/habits/domain/habit_execution_scope.dart';
import '../database/hds_database.dart';
import '../database/workspace_key.dart';
import 'habit_sync_delivery.dart';

/// Apply only while the workspace is not mounted and all local writers are
/// drained. Never overwrite a pending local mutation or silently rebase it.
class HabitRemoteApply {
  static const listSections = {
    'recurringHabits',
    'archivedHabits',
    'archivedRecurringHabits',
    'archivedOccurrences',
  };
  static const mapSections = {
    'completionOverrides',
    'scheduleOverrides',
    'occurrenceExceptions',
  };

  static Map<String, dynamic> _map(Object? value) =>
      Map<String, dynamic>.from(value as Map);

  static dynamic canonical(dynamic value) {
    if (value is Map) {
      final keys = value.keys.cast<String>().toList()..sort();
      return {for (final key in keys) key: canonical(value[key])};
    }
    if (value is List) {
      return value.map(canonical).toList();
    }
    return value;
  }

  static Map<String, dynamic> mergePolicy(
    Map<String, dynamic> remote,
    Map<String, dynamic>? local, {
    bool override = false,
    bool approveSharedExecution = false,
    bool webDataOnly = false,
  }) {
    final result = Map<String, dynamic>.from(remote);
    for (final entry in HabitExecutionScope.keys.entries) {
      final feature = entry.key;
      final scope = entry.value;
      if (remote[scope] == HabitExecutionScope.all && remote[feature] is bool) {
        continue;
      }
      if (remote.containsKey(feature) || remote.containsKey(scope)) {
        throw const FormatException('Invalid shared execution policy');
      }
      if (local != null &&
          HabitExecutionScope.read(local, feature) ==
              HabitExecutionScope.device &&
          local.containsKey(feature)) {
        result[feature] = local[feature];
        result[scope] = HabitExecutionScope.device;
      } else if (!override) {
        // Missing reminderEnabled would otherwise default to true in HabitStore.
        // Removal of an all-device policy must not enable native execution.
        result[feature] =
            local != null &&
            HabitExecutionScope.read(local, feature) ==
                HabitExecutionScope.device &&
            feature == 'reminderEnabled' &&
            local[feature] != false;
        result[scope] = HabitExecutionScope.device;
      }
    }
    // V12.5: mandatory flags are derived at execution time. Preserve explicit
    // old shared booleans verbatim so remote apply never creates a sync echo.
    // New High habits and newly enabled shared execution require local review.
    final high = result['priority'] == 'High';
    final newlyShared =
        ['focusEnabled', 'appLockEnabled', 'antiInterventionEnabled'].any(
          (key) =>
              remote[key] == true &&
              (local?[key] != true ||
                  local?[HabitExecutionScope.keys[key]] !=
                      HabitExecutionScope.all),
        );
    if ((high && local?['priority'] != 'High' || newlyShared) &&
        !approveSharedExecution &&
        !webDataOnly) {
      throw const FormatException('Execution policy requires local review');
    }
    if (high && !override) {
      for (final key in HabitExecutionScope.keys.keys) {
        if (!remote.containsKey(HabitExecutionScope.keys[key])) {
          result[key] = true;
          result[HabitExecutionScope.keys[key]!] = HabitExecutionScope.device;
        }
      }
    } else if (!override && result['priority'] == 'Low') {
      for (final key in ['focusEnabled', 'antiInterventionEnabled']) {
        if (!remote.containsKey(HabitExecutionScope.keys[key])) {
          result[key] = true;
          result[HabitExecutionScope.keys[key]!] = HabitExecutionScope.device;
        }
      }
    }
    return result;
  }

  // This table is local to a browser account. It never enters a sync payload.
  static Future<void> _ensureReviewTable(HdsDatabase db) => db.customStatement(
    'CREATE TABLE IF NOT EXISTS hds_web_focus_review (record_key TEXT PRIMARY KEY, habit_id TEXT NOT NULL)',
  );

  static Future<Set<String>> pendingWebFocus(HdsDatabase db) async {
    if (db.workspaceKey == guestWorkspaceKey) {
      return <String>{};
    }
    await _ensureReviewTable(db);
    final rows = await db
        .customSelect('SELECT DISTINCT habit_id FROM hds_web_focus_review')
        .get();
    return rows.map((row) => row.read<String>('habit_id')).toSet();
  }

  static Future<String> apply(
    HdsDatabase db, {
    required bool Function() isCurrent,
    bool keepLocal = false,
    bool webDataOnly = false,
    Set<String> approvedWebIds = const <String>{},
    bool approveSharedExecution = false,
  }) async {
    if (db.workspaceKey == guestWorkspaceKey || !isCurrent()) {
      return 'inactive';
    }
    await HabitSyncDelivery.createTables(db);
    try {
      return await db.transaction(() async {
        if (webDataOnly) {
          await _ensureReviewTable(db);
          // Approve the previous visible batch only, never new arrivals.
          for (final id in approvedWebIds) {
            await db.customStatement(
              'DELETE FROM hds_web_focus_review WHERE habit_id = ?',
              [id],
            );
          }
          if (!isCurrent()) {
            throw StateError('Workspace changed');
          }
        }
        final inbox = await db
            .customSelect('SELECT * FROM hds_sync_inbox ORDER BY cursor')
            .get();
        if (inbox.isEmpty) {
          return 'idle';
        }
        if ((await db
                .customSelect('SELECT 1 FROM hds_habit_sync_blocker LIMIT 1')
                .get())
            .isNotEmpty) {
          return 'local_identity_blocked';
        }
        final row = await (db.select(
          db.habitStoreSnapshots,
        )..where((t) => t.id.equals('habit-store-v1'))).getSingleOrNull();
        final snapshot = row == null
            ? <String, dynamic>{}
            : _map(jsonDecode(unpackHabit(row.payloadJson)));
        final keys = <String, String>{};
        for (final row
            in await db
                .customSelect(
                  'SELECT record_key FROM hds_habit_record_index UNION SELECT record_key FROM hds_sync_versions UNION SELECT record_key FROM hds_habit_mutation_staging',
                )
                .get()) {
          final key = row.read<String>('record_key');
          keys[await HabitSyncDelivery.entityId(key)] = key;
        }
        var applied = 0;
        final rebased = <String>{};
        for (final row in inbox) {
          if (!isCurrent()) {
            throw StateError('Workspace changed');
          }
          final change = _map(jsonDecode(row.read<String>('change_json')));
          final id = change['entity_id'] as String;
          final version = change['version'] as int;
          final operation = change['operation'];
          if (operation != 'upsert' && operation != 'delete') {
            throw const FormatException('Invalid operation');
          }
          final Map<String, dynamic>? payload = operation == 'upsert'
              ? _map(change['payload'])
              : null;
          final key = payload == null
              ? keys[id]
              : jsonEncode([payload['section'], payload['record_id']]);
          if (key == null || await HabitSyncDelivery.entityId(key) != id) {
            throw const FormatException('Unknown remote record identity');
          }
          final parts = jsonDecode(key) as List;
          final section = parts[0] as String;
          final recordId = parts[1] as String;
          if (recordId.isEmpty ||
              HabitSyncDelivery.entityType(section) != change['entity_type']) {
            throw const FormatException('Invalid remote record identity');
          }
          final pending =
              (await db
                      .customSelect(
                        'SELECT 1 FROM hds_habit_mutation_staging WHERE record_key = ? LIMIT 1',
                        variables: [Variable<String>(key)],
                      )
                      .get())
                  .isNotEmpty;
          if (pending && !keepLocal) {
            throw const _RemoteConflict();
          }
          final stored = await db
              .customSelect(
                'SELECT version FROM hds_sync_versions WHERE record_key = ?',
                variables: [Variable<String>(key)],
              )
              .getSingleOrNull();
          if (version != (stored?.read<int>('version') ?? 0) + 1) {
            throw const _RemoteConflict();
          }
          final record = payload == null ? null : _map(payload['record']);
          if (pending) {
            if (section != 'habitsByDate' || record == null) {
              throw const _RemoteConflict();
            }
            await _validateLocalRebase(db, key, recordId, record);
            rebased.add(key);
          } else {
            _applyRecord(
              snapshot,
              section,
              recordId,
              record,
              approveSharedExecution: approveSharedExecution,
              webDataOnly: webDataOnly,
            );
            if (webDataOnly &&
                const {
                  'habitsByDate',
                  'recurringHabits',
                  'scheduleOverrides',
                }.contains(section)) {
              final data = switch (section) {
                'habitsByDate' => record?['habit'],
                'scheduleOverrides' => record?['value'],
                _ => record,
              };
              if (data is Map && data['priority'] == 'High') {
                // Preserve an existing approval across ordinary title/time edits.
                final previous = await db
                    .customSelect(
                      'SELECT payload_json FROM hds_habit_record_index WHERE record_key = ?',
                      variables: [Variable<String>(key)],
                    )
                    .getSingleOrNull();
                final old = previous == null
                    ? null
                    : _map(jsonDecode(previous.read<String>('payload_json')));
                final prior = switch (section) {
                  'habitsByDate' => old?['habit'],
                  'scheduleOverrides' => old?['value'],
                  _ => old,
                };
                if (prior is! Map || prior['priority'] != 'High') {
                  await db.customStatement(
                    'INSERT OR IGNORE INTO hds_web_focus_review(record_key,habit_id) VALUES (?,?)',
                    [key, recordId],
                  );
                }
              } else {
                await db.customStatement(
                  'DELETE FROM hds_web_focus_review WHERE record_key = ?',
                  [key],
                );
              }
            }
          }
          if (!pending && record == null) {
            await db.customStatement(
              'DELETE FROM hds_habit_record_index WHERE record_key = ?',
              [key],
            );
          } else if (!pending && record != null) {
            await db.customStatement(
              'INSERT INTO hds_habit_record_index (record_key, section, record_id, payload_json) VALUES (?, ?, ?, ?) ON CONFLICT(record_key) DO UPDATE SET payload_json = excluded.payload_json',
              [key, section, recordId, jsonEncode(canonical(record))],
            );
          }
          await db.customStatement(
            'INSERT INTO hds_sync_versions (record_key, version) VALUES (?, ?) ON CONFLICT(record_key) DO UPDATE SET version = excluded.version',
            [key, version],
          );
          await db.customStatement(
            'DELETE FROM hds_sync_inbox WHERE cursor = ?',
            [row.read<int>('cursor')],
          );
          keys[id] = key;
          applied++;
        }
        for (final key in rebased) {
          final random = Random.secure();
          final newId = List.generate(
            16,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join();
          await db.customStatement(
            'DELETE FROM hds_sync_delivery WHERE record_key = ?',
            [key],
          );
          await db.customStatement(
            'UPDATE hds_habit_mutation_staging SET mutation_id = ? WHERE record_key = ?',
            [newId, key],
          );
        }
        // Generated occurrences are a cache; regenerate from the current master
        // and explicit overrides, rather than retaining stale cached instances.
        final dates = _map(snapshot['habitsByDate'] ?? {});
        for (final entry in dates.entries) {
          (entry.value as List).removeWhere(
            (dynamic item) => item['isOccurrence'] == true,
          );
        }
        snapshot['habitsByDate'] = dates;
        if (!isCurrent()) {
          throw StateError('Workspace changed');
        }
        await db
            .into(db.habitStoreSnapshots)
            .insertOnConflictUpdate(
              HabitStoreSnapshotsCompanion.insert(
                id: 'habit-store-v1',
                payloadJson: packHabit(jsonEncode(snapshot)),
                updatedAt: DateTime.now(),
              ),
            );
        return 'applied_$applied';
      });
    } on _RemoteConflict {
      return 'version_conflict_pending';
    } on FormatException catch (error) {
      // Return fixed diagnostic codes only; never log a habit or raw payload.
      if (error.message == 'Execution policy requires local review') {
        return 'remote_review_required';
      }
      if (error.message == 'Execution policy conflicts with local rules' ||
          error.message == 'Invalid shared execution policy') {
        return 'remote_policy_incompatible';
      }
      return 'remote_record_invalid';
    } catch (_) {
      return 'remote_apply_failed';
    }
  }

  // Only a single ordinary Low habit upsert can be rebased. Unknown delivery
  // outcome, tombstones, recurrence, archive and shared policies stay blocked.
  static Future<void> _validateLocalRebase(
    HdsDatabase db,
    String key,
    String id,
    Map<String, dynamic> remote,
  ) async {
    final pending = await db
        .customSelect(
          'SELECT s.*, d.blocked_reason, d.mutation_id AS frozen_id '
          'FROM hds_habit_mutation_staging s LEFT JOIN hds_sync_delivery d '
          'ON s.mutation_id = d.mutation_id WHERE s.record_key = ?',
          variables: [Variable<String>(key)],
        )
        .get();
    if (pending.length != 1 ||
        pending.single.read<String>('operation') != 'upsert') {
      throw const _RemoteConflict();
    }
    final row = pending.single.data;
    final reason = row['blocked_reason'];
    if (row['frozen_id'] != null &&
        (reason is! String || !reason.startsWith('version_conflict:'))) {
      throw const _RemoteConflict();
    }
    final local = _map(jsonDecode(row['payload_json'] as String));
    final indexed = await db
        .customSelect(
          'SELECT payload_json FROM hds_habit_record_index WHERE record_key = ?',
          variables: [Variable<String>(key)],
        )
        .getSingleOrNull();
    if (indexed?.read<String>('payload_json') != row['payload_json']) {
      throw const _RemoteConflict();
    }
    for (final record in [local, remote]) {
      final habit = _map(record['habit']);
      if (habit['id'] != id ||
          habit['priority'] != 'Low' ||
          habit['isOccurrence'] == true ||
          HabitExecutionScope.keys.values.any(habit.containsKey)) {
        throw const _RemoteConflict();
      }
      // Validate the ordinary habit using the same reducer, without applying it.
      _applyRecord(<String, dynamic>{}, 'habitsByDate', id, record);
    }
  }

  static void _applyRecord(
    Map<String, dynamic> snapshot,
    String section,
    String id,
    Map<String, dynamic>? record, {
    bool approveSharedExecution = false,
    bool webDataOnly = false,
  }) {
    if (section == 'habitsByDate') {
      final dates = _map(snapshot[section] ?? {});
      Map<String, dynamic>? local;
      for (final entry in dates.entries) {
        final items = entry.value as List;
        for (final item in items) {
          if (item['id'] == id && item['isOccurrence'] != true) {
            local = _map(item);
          }
        }
        items.removeWhere(
          (dynamic item) => item['id'] == id && item['isOccurrence'] != true,
        );
      }
      if (record != null) {
        final habit = _map(record['habit']);
        if (habit['title'] is! String ||
            habit['duration'] is! int ||
            habit['startHour'] is! int ||
            habit['startMinute'] is! int) {
          throw const FormatException('Invalid habit fields');
        }
        final date = record['date'] as String;
        if (habit['id'] != id ||
            habit['isOccurrence'] == true ||
            !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
            DateTime.tryParse(date) == null) {
          throw const FormatException('Invalid habit record');
        }
        (dates.putIfAbsent(date, () => <dynamic>[]) as List).add(
          mergePolicy(
            habit,
            local,
            approveSharedExecution: approveSharedExecution,
            webDataOnly: webDataOnly,
          ),
        );
      }
      snapshot[section] = dates;
      return;
    }
    if (listSections.contains(section)) {
      final items = List<dynamic>.from(snapshot[section] as List? ?? []);
      Map<String, dynamic>? local;
      for (final item in items) {
        if (item['id'] == id) {
          local = _map(item);
        }
      }
      items.removeWhere((dynamic item) => item['id'] == id);
      if (record != null) {
        if (record['id'] != id) {
          throw const FormatException('Invalid list record');
        }
        items.add(
          mergePolicy(
            record,
            local,
            approveSharedExecution: approveSharedExecution,
            webDataOnly: webDataOnly,
          ),
        );
      }
      snapshot[section] = items;
      return;
    }
    if (!mapSections.contains(section)) {
      throw const FormatException('Unknown remote section');
    }
    final values = _map(snapshot[section] ?? {});
    if (section == 'scheduleOverrides') {
      final local = values[id] == null ? null : _map(values[id]);
      final merged = mergePolicy(
        record == null ? {} : _map(record['value']),
        local,
        override: true,
        approveSharedExecution: approveSharedExecution,
        webDataOnly: webDataOnly,
      );
      if (merged.isEmpty) {
        values.remove(id);
      } else {
        values[id] = merged;
      }
    } else if (record == null) {
      values.remove(id);
    } else {
      final value = record['value'];
      if ((section == 'completionOverrides' && value is! bool) ||
          (section == 'occurrenceExceptions' && value is! String)) {
        throw const FormatException('Invalid override');
      }
      values[id] = value;
    }
    snapshot[section] = values;
  }
}

class _RemoteConflict implements Exception {
  const _RemoteConflict();
}
