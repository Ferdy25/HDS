import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/hds_database.dart';
import '../../features/accountability/domain/accountability.dart';
import 'habit_sync_transport.dart';

typedef LiveData = Map<String, dynamic>;

class HabitLive {
  HabitLive(this.db, this.access, {HttpHabitSyncTransport? client})
    : http = client ?? HttpHabitSyncTransport();
  final HdsDatabase db;
  final Future<String?> Function() access;
  final HttpHabitSyncTransport http;
  Future<void>? _pending;
  bool stopped = false, ready = false;
  Object? lastError;
  static const fields = {
    'title',
    'category',
    'priority',
    'duration',
    'startHour',
    'startMinute',
    'focusStartedAt',
    'focusEndsAt',
    'focusBreakUntil',
    'focusBreakDurationMs',
    'sessionDurationMinutes',
    'originalDurationMinutes',
    'creditedMinutes',
    'actualDurationMinutes',
    'completionType',
    'smallStepMinutes',
    'recoveryFromStatus',
  };
  static Future<void> _ensure(HdsDatabase db) => db.customStatement(
    'CREATE TABLE IF NOT EXISTS hds_live_queue(id TEXT PRIMARY KEY,stamp INTEGER NOT NULL, dirty INTEGER NOT NULL)',
  );
  static Future<void> stage(HdsDatabase db, String id, DateTime now) async {
    await _ensure(db);
    await db.customStatement(
      'INSERT INTO hds_live_queue VALUES(?,?,1) ON CONFLICT(id) DO UPDATE SET stamp=max(stamp+1,excluded.stamp),dirty=1',
      [id, now.microsecondsSinceEpoch],
    );
  }

  Future<void> close() async {
    stopped = true;
    http.close();
    await _pending?.catchError((Object _) {});
  }

  Future<void> sync() async {
    if (stopped) return;
    if (_pending != null) {
      await _pending?.catchError((Object _) {});
      return;
    }
    try {
      _pending = _exchange();
      await _pending;
      lastError = null;
    } catch (e) {
      lastError = e;
    } finally {
      _pending = null;
    }
  }

  Future<void> _exchange() async {
    final token = await access();
    if (token == null || stopped) return;
    if (!ready) {
      await db.transaction(() async {
        await _ensure(db);
        await db.customStatement(
          'CREATE TABLE IF NOT EXISTS hds_live_position(k INTEGER PRIMARY KEY, cursor INTEGER NOT NULL)',
        );
        await db.customStatement(
          'INSERT OR IGNORE INTO hds_live_position VALUES(1,0)',
        );
        await db.customStatement(
          'INSERT OR IGNORE INTO hds_live_queue SELECT id,updated_at*1000000,1 FROM habit_occurrences',
        );
      });
      ready = true;
    }
    for (int pass = 0; pass < 8 && !stopped; pass++) {
      final after =
          (await db
                  .customSelect(
                    'SELECT cursor FROM hds_live_position WHERE k=1',
                  )
                  .getSingle())
              .read<int>('cursor');
      final rows = await db
          .customSelect(
            'SELECT q.stamp,h.* FROM hds_live_queue q JOIN habit_occurrences h ON q.id=h.id WHERE q.dirty=1 ORDER BY q.stamp DESC LIMIT 24',
          )
          .get();
      final changes = <LiveData>[];
      for (final row in rows) {
        final value = db.habitOccurrences.map(row.data);
        final source = jsonDecode(value.snapshotJson ?? '{}') as LiveData;
        final data = <String, dynamic>{
          for (final k in fields)
            if (source[k] != null) k: source[k],
        };
        for (final key in [
          'focusStartedAt',
          'focusEndsAt',
          'focusBreakUntil',
        ]) {
          if (data[key] != null) {
            data[key] = DateTime.parse(data[key]).toUtc().toIso8601String();
          }
        }
        changes.add({
          'id': value.id,
          'habit': value.habitId,
          'day': value.occurrenceDate.toIso8601String().split('T').first,
          'state': value.status,
          'stamp': row.read<int>('stamp'),
          'data': data,
        });
      }
      if (stopped) return;
      final response = await http.live(token, {
        'after': after,
        'changes': changes,
      });
      if (stopped) return;
      if (response.status != 200) {
        throw StateError('Status service ${response.status}');
      }
      final ack = (response.body['ack'] as List).cast<LiveData>();
      final incoming = (response.body['updates'] as List).cast<LiveData>();
      final cursor = response.body['after'] as int;
      if (ack.length != changes.length || cursor < after) {
        throw const FormatException();
      }
      if (ack.isEmpty && incoming.isEmpty) return;
      await db.transaction(() async {
        for (int i = 0; i < ack.length; i++) {
          if (ack[i]['id'] != changes[i]['id']) throw const FormatException();
          await db.customStatement(
            'UPDATE hds_live_queue SET dirty=0 WHERE id=? AND stamp=?',
            [changes[i]['id'], changes[i]['stamp']],
          );
        }
        for (final v in {
          ...{for (final item in ack) item['id']: item},
          for (final item in incoming) item['id']: item,
        }.values) {
          await _apply(v);
        }
        await db.customStatement(
          'UPDATE hds_live_position SET cursor=? WHERE k=1',
          [cursor],
        );
      });
      if (changes.length < 24 && incoming.length < 60) return;
    }
  }

  Future<void> _apply(LiveData v) async {
    final id = v['id'] as String,
        stamp = v['stamp'] as int,
        habit = v['habit'] as String;
    final state = AccountabilityStatus.values.byName(v['state']);
    final local = await db
        .customSelect(
          'SELECT dirty,stamp FROM hds_live_queue WHERE id=?',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    if (local?.read<int>('dirty') == 1) return;
    final existing = await (db.select(
      db.habitOccurrences,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    if (existing != null &&
        existing.status == state.name &&
        local?.read<int>('stamp') == stamp) {
      return;
    }
    if (existing?.status == 'completed' &&
        state != AccountabilityStatus.completed) {
      return;
    }
    final now = DateTime.fromMicrosecondsSinceEpoch(stamp);
    final day = DateTime.parse(v['day']);
    final data = Map<String, dynamic>.from(v['data'])
      ..removeWhere((key, _) => !fields.contains(key));
    if (AccountabilityPolicy.isActive(state)) {
      // A mirror cannot claim the native focus lease or enable another device's lock.
      data['remoteView'] = true;
    }
    await db
        .into(db.habitOccurrences)
        .insertOnConflictUpdate(
          HabitOccurrencesCompanion.insert(
            id: id,
            habitId: habit,
            occurrenceDate: day,
            status: Value(state.name),
            snapshotJson: Value(jsonEncode(data)),
            createdAt: existing?.createdAt ?? now,
            updatedAt: now,
          ),
        );
    if (state == AccountabilityStatus.completed) {
      await db
          .into(db.habitCompletions)
          .insertOnConflictUpdate(
            HabitCompletionsCompanion.insert(
              id: '$id:completed',
              habitId: habit,
              occurrenceId: Value(id),
              occurrenceDate: day,
              completionStatus: 'completed',
              completedAt: Value(now),
              createdAt: now,
            ),
          );
    }
    await db.customStatement(
      'INSERT OR REPLACE INTO hds_live_queue VALUES(?,?,0)',
      [id, stamp],
    );
  }
}
