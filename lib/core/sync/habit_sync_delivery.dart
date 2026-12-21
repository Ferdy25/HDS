import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';

import '../../features/auth/domain/server_identity.dart';
import '../database/hds_database.dart';
import '../database/workspace_key.dart';
import 'habit_sync_transport.dart';

/// V10 transport verification stage. Remote data is durably received but not
/// yet applied to the UI snapshot. Any unapplied remote change blocks pushes.
/// Only the debug opt-in host starts this service. No journal/device data.
class HabitSyncDelivery {
  HabitSyncDelivery(this.db, this.transport, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final HdsDatabase db;
  final HabitSyncTransport transport;
  final DateTime Function() _clock;
  final Random _random = Random.secure();
  bool _closed = false;
  Future<String>? _running;

  static Future<void> createTables(HdsDatabase db) async {
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS hds_sync_delivery (
        mutation_id TEXT PRIMARY KEY, record_key TEXT NOT NULL,
        request_json TEXT NOT NULL, failures INTEGER NOT NULL DEFAULT 0,
        retry_after INTEGER NOT NULL DEFAULT 0,
        blocked_reason TEXT
      )
    ''');
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS hds_sync_receipts (
        mutation_id TEXT PRIMARY KEY, record_key TEXT NOT NULL,
        request_json TEXT NOT NULL, version INTEGER NOT NULL, cursor INTEGER NOT NULL
      )
    ''');
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS hds_sync_versions (
        record_key TEXT PRIMARY KEY, version INTEGER NOT NULL
      )
    ''');
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS hds_sync_inbox (
        cursor INTEGER PRIMARY KEY, mutation_id TEXT NOT NULL UNIQUE,
        change_json TEXT NOT NULL
      )
    ''');
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS hds_sync_checkpoint (
        id INTEGER PRIMARY KEY CHECK (id = 1), cursor INTEGER NOT NULL
      )
    ''');
  }

  Future<String> run(
    ServerSession session, {
    required bool Function() isCurrent,
  }) {
    if (_closed ||
        db.workspaceKey == guestWorkspaceKey ||
        session.refreshPending ||
        db.workspaceKey != accountWorkspaceKey(session.account.id)) {
      return Future.value('inactive');
    }
    return _running ??= _execute(session.accessToken, isCurrent).whenComplete(
      () {
        _running = null;
      },
    );
  }

  Future<void> close() async {
    _closed = true;
    transport.close();
    await _running;
  }

  bool _allowed(bool Function() current) => !_closed && current();
  int get _now => _clock().toUtc().millisecondsSinceEpoch;

  Future<String> _execute(String access, bool Function() current) async {
    try {
      if (!_allowed(current)) {
        return 'inactive';
      }
      // Raw SQL tables do not require regeneration of Drift source.
      await db.transaction(() => createTables(db));
      if (await _hasRows('hds_habit_sync_blocker')) {
        return 'local_identity_blocked';
      }
      final pullResult = await _pull(access, current);
      if (pullResult != 'ready') {
        return pullResult;
      }
      if (await _hasRows('hds_sync_inbox')) {
        return 'remote_apply_pending';
      }
      var sent = 0;
      while (sent < 20 && _allowed(current)) {
        if (await _hasRows('hds_habit_sync_blocker')) {
          return 'local_identity_blocked';
        }
        final rows = await db
            .customSelect(
              'SELECT * FROM hds_habit_mutation_staging ORDER BY sequence LIMIT 1',
            )
            .get();
        if (rows.isEmpty) {
          return sent == 0 ? 'idle' : 'acknowledged_$sent';
        }
        final row = rows.single.data;
        final mutationId = row['mutation_id'] as String;
        final delivery = await _freeze(row);
        if (delivery['blocked_reason'] != null) {
          return 'mutation_blocked';
        }
        if ((delivery['retry_after'] as int) > _now) {
          return 'retry_scheduled';
        }
        if (!_allowed(current)) {
          return 'inactive';
        }
        final requestJson = delivery['request_json'] as String;
        final request = _map(jsonDecode(requestJson));
        final HabitSyncResponse response;
        try {
          response = await transport.push(access, requestJson);
        } catch (_) {
          if (_allowed(current)) {
            await _retry(mutationId, delivery['failures'] as int);
          }
          return 'retry_scheduled';
        }
        if (!_allowed(current)) {
          return 'inactive';
        }
        if (response.status == 401 || response.status == 403) {
          return 'authentication_required';
        }
        if (response.status == 409 ||
            response.status == 400 ||
            response.status == 413) {
          final code = response.body['error'];
          final reason = code == 'version_conflict'
              ? 'version_conflict:${response.body['server_version'] is int ? response.body['server_version'] : 'unknown'}'
              : 'rejected_${response.status}';
          await db.customStatement(
            'UPDATE hds_sync_delivery SET blocked_reason = ? WHERE mutation_id = ?',
            [reason, mutationId],
          );
          return 'mutation_blocked';
        }
        if (response.status != 200) {
          await _retry(mutationId, delivery['failures'] as int);
          return 'retry_scheduled';
        }
        try {
          await db.transaction(
            () => _ack(
              request,
              requestJson,
              row['record_key'] as String,
              response.body,
            ),
          );
        } catch (_) {
          await _retry(mutationId, delivery['failures'] as int);
          return 'ack_retry';
        }
        sent++;
      }
      return 'batch_complete_$sent';
    } catch (_) {
      // No credential, payload, exception text or personal data in logs.
      return 'transport_unavailable';
    }
  }

  Future<bool> _hasRows(String table) async =>
      (await db.customSelect('SELECT 1 FROM $table LIMIT 1').get()).isNotEmpty;

  static Map<String, dynamic> _map(dynamic value) =>
      Map<String, dynamic>.from(value as Map);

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

  static String entityType(String section) => switch (section) {
    'habitsByDate' || 'recurringHabits' => 'habit',
    'archivedHabits' ||
    'archivedRecurringHabits' ||
    'archivedOccurrences' => 'habit_archive',
    'completionOverrides' => 'habit_completion',
    'scheduleOverrides' => 'habit_schedule_override',
    'occurrenceExceptions' => 'habit_exception',
    _ => throw const FormatException('Unknown sync section'),
  };

  static Future<String> entityId(String key) async {
    final hash = await Sha256().hash(utf8.encode(key));
    return hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<Map<String, dynamic>> _freeze(Map<String, dynamic> row) async {
    final mutationId = row['mutation_id'] as String;
    final key = row['record_key'] as String;
    final id = await entityId(key);
    return db.transaction(() async {
      // Read the previously frozen bytes first: retries must not rebase.
      final old = await db
          .customSelect(
            'SELECT * FROM hds_sync_delivery WHERE mutation_id = ?',
            variables: [Variable<String>(mutationId)],
          )
          .getSingleOrNull();
      if (old != null) {
        return old.data;
      }
      final storedVersion = await db
          .customSelect(
            'SELECT version FROM hds_sync_versions WHERE record_key = ?',
            variables: [Variable<String>(key)],
          )
          .getSingleOrNull();
      final version = storedVersion?.read<int>('version') ?? 0;
      final section = row['section'] as String;
      final operation = row['operation'] as String;
      final request = <String, dynamic>{
        'mutation_id': mutationId,
        'entity_type': entityType(section),
        'entity_id': id,
        'base_version': version,
        'operation': operation,
        if (operation == 'upsert')
          'payload': {
            'section': section,
            'record_id': row['record_id'],
            'record': jsonDecode(row['payload_json'] as String),
          },
      };
      final body = jsonEncode(request);
      await db.customStatement(
        'INSERT INTO hds_sync_delivery (mutation_id, record_key, request_json) VALUES (?, ?, ?)',
        [mutationId, key, body],
      );
      return {
        'request_json': body,
        'failures': 0,
        'retry_after': 0,
        'blocked_reason': null,
      };
    });
  }

  Future<void> _retry(String id, int failures) async {
    final exponent = min(failures, 6);
    final delay = min(300, 5 * (1 << exponent)) + _random.nextInt(5);
    await db.customStatement(
      'UPDATE hds_sync_delivery SET failures = ?, retry_after = ? WHERE mutation_id = ?',
      [failures + 1, _now + delay * 1000, id],
    );
  }

  Future<void> _ack(
    Map<String, dynamic> request,
    String body,
    String key,
    Map<String, dynamic> response,
  ) async {
    final id = request['mutation_id'] as String;
    final version = response['version'];
    final cursor = response['cursor'];
    if (response['mutation_id'] != id ||
        version is! int ||
        cursor is! int ||
        version != (request['base_version'] as int) + 1 ||
        cursor <= 0) {
      throw const FormatException('Invalid durable acknowledgement');
    }
    await db.customStatement(
      'INSERT INTO hds_sync_receipts (mutation_id, record_key, request_json, version, cursor) VALUES (?, ?, ?, ?, ?)',
      [id, key, body, version, cursor],
    );
    await db.customStatement(
      'INSERT INTO hds_sync_versions (record_key, version) VALUES (?, ?) ON CONFLICT(record_key) DO UPDATE SET version = excluded.version',
      [key, version],
    );
    await db.customStatement(
      'DELETE FROM hds_habit_mutation_staging WHERE mutation_id = ?',
      [id],
    );
    await db.customStatement(
      'DELETE FROM hds_sync_delivery WHERE mutation_id = ?',
      [id],
    );
  }

  Future<String> _pull(String access, bool Function() current) async {
    for (var page = 0; page < 5; page++) {
      if (!_allowed(current)) {
        return 'inactive';
      }
      final checkpoint = await db
          .customSelect('SELECT cursor FROM hds_sync_checkpoint WHERE id = 1')
          .getSingleOrNull();
      final cursor = checkpoint?.read<int>('cursor') ?? 0;
      final response = await transport.pull(access, cursor);
      if (!_allowed(current)) {
        return 'inactive';
      }
      if (response.status == 401 || response.status == 403) {
        return 'authentication_required';
      }
      if (response.status != 200) {
        return 'pull_unavailable';
      }
      final changes = response.body['changes'];
      final next = response.body['next_cursor'];
      final more = response.body['has_more'];
      if (changes is! List ||
          changes.length > 20 ||
          next is! int ||
          more is! bool ||
          (more && changes.isEmpty)) {
        throw const FormatException('Invalid pull page');
      }
      await db.transaction(() async {
        var previous = cursor;
        for (final raw in changes) {
          final change = _map(raw);
          final position = change['cursor'];
          final id = change['mutation_id'];
          final version = change['version'];
          if (position is! int ||
              position != previous + 1 ||
              id is! String ||
              version is! int ||
              version <= 0 ||
              change['entity_id'] is! String ||
              change['entity_type'] is! String ||
              !['upsert', 'delete'].contains(change['operation'])) {
            throw const FormatException('Invalid change');
          }
          final receipt = await db
              .customSelect(
                'SELECT * FROM hds_sync_receipts WHERE mutation_id = ?',
                variables: [Variable<String>(id)],
              )
              .getSingleOrNull();
          final delivery = await db
              .customSelect(
                'SELECT * FROM hds_sync_delivery WHERE mutation_id = ?',
                variables: [Variable<String>(id)],
              )
              .getSingleOrNull();
          final known = receipt ?? delivery;
          if (known != null) {
            final requestJson = known.read<String>('request_json');
            final request = _map(jsonDecode(requestJson));
            if (request['entity_id'] != change['entity_id'] ||
                request['entity_type'] != change['entity_type'] ||
                request['operation'] != change['operation'] ||
                (request['base_version'] as int) + 1 != version ||
                jsonEncode(_canonical(request['payload'])) !=
                    jsonEncode(_canonical(change['payload']))) {
              throw const FormatException('Unexpected own mutation echo');
            }
            if (receipt != null) {
              if (receipt.read<int>('cursor') != position ||
                  receipt.read<int>('version') != version) {
                throw const FormatException('Unexpected receipt cursor');
              }
            } else {
              // A previous push committed but the HTTP acknowledgement was lost.
              // The exact durable server log entry is also proof of commit.
              await _ack(
                request,
                requestJson,
                known.read<String>('record_key'),
                change,
              );
            }
          } else {
            await db.customStatement(
              'INSERT INTO hds_sync_inbox (cursor, mutation_id, change_json) VALUES (?, ?, ?)',
              [position, id, jsonEncode(change)],
            );
          }
          previous = position;
        }
        if (next != previous) {
          throw const FormatException('Invalid next cursor');
        }
        await db.customStatement(
          'INSERT INTO hds_sync_checkpoint (id, cursor) VALUES (1, ?) ON CONFLICT(id) DO UPDATE SET cursor = excluded.cursor',
          [next],
        );
      });
      if (!more) {
        return 'ready';
      }
    }
    return 'pull_page_limit';
  }
}
