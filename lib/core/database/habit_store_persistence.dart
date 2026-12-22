import 'compact_payload.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../features/habits/data/habit_store.dart';
import 'hds_database.dart';
import 'habit_mutation_staging.dart';

class HabitStorePersistence {
  HabitStorePersistence._(this.db, this.store);

  final HdsDatabase db;
  final HabitStore store;

  bool _hydrating = false;
  bool _coordinating = false;
  bool _closing = false;
  Completer<void>? _projection;

  Future<void> _writeQueue = Future<void>.value();

  static Future<HabitStorePersistence> attach({
    required HdsDatabase db,
    required HabitStore store,
  }) async {
    final adapter = HabitStorePersistence._(db, store);

    await adapter._hydrate();
    store.addListener(adapter._onStoreChanged);

    return adapter;
  }

  Future<void> _hydrate() async {
    _hydrating = true;

    try {
      final row = await (db.select(
        db.habitStoreSnapshots,
      )..where((t) => t.id.equals('habit-store-v1'))).getSingleOrNull();

      if (row != null) {
        final payload = unpackHabit(row.payloadJson);
        final decoded = jsonDecode(payload);

        if (decoded is Map<String, dynamic>) {
          store.restorePersistenceSnapshot(decoded);
          // Backfill existing account records (also called after Guest import).
          await db.transaction(() => HabitMutationStaging.stage(db, payload));
        }
      }
    } finally {
      _hydrating = false;
    }
  }

  Future<void> _saveSnapshot(String payload) async {
    final compact = payload.length >= 65536
        ? await compute(packHabit, payload)
        : packHabit(payload);
    await db.transaction(() async {
      await db
          .into(db.habitStoreSnapshots)
          .insertOnConflictUpdate(
            HabitStoreSnapshotsCompanion.insert(
              id: 'habit-store-v1',
              payloadJson: compact,
              updatedAt: DateTime.now(),
            ),
          );
      await HabitMutationStaging.stage(db, payload);
    });
  }

  void _onStoreChanged() {
    if (_hydrating || _closing) return;

    final payload = jsonEncode(store.compactPersistenceSnapshot());

    _writeQueue = _writeQueue
        .catchError((Object error, StackTrace stack) {
          debugPrint('Previous persistence write failed: $error');
        })
        .then((_) => _saveSnapshot(payload));

    unawaited(
      _writeQueue.catchError((Object error, StackTrace stack) {
        debugPrint('Habit persistence failed: $error');
      }),
    );
  }

  Future<bool> commitProjection({
    required Future<bool> Function(Future<void> Function()) write,
    required bool Function() apply,
  }) async {
    if (_coordinating || _closing) return false;

    _coordinating = true;
    _projection = Completer<void>();

    try {
      try {
        await _writeQueue;
      } catch (error) {
        debugPrint('Retrying persistence after failure: $error');
      }

      final before = jsonDecode(
        jsonEncode(store.exportPersistenceSnapshot()),
      ) as Map<String, dynamic>;

      _hydrating = true;

      try {
        return await write(() async {
          if (!apply()) {
            throw StateError('Habit projection rejected');
          }

          await _saveSnapshot(jsonEncode(store.compactPersistenceSnapshot()));
        });
      } catch (_) {
        store.restorePersistenceSnapshot(before);
        rethrow;
      } finally {
        _hydrating = false;
      }
    } finally {
      _coordinating = false;
      _projection?.complete();
      _projection = null;
    }
  }

  // Only called before the account workspace is mounted, after local import.
  Future<void> reloadAfterImport() async {
    if (_closing || _coordinating) {
      throw StateError('Cannot reload a busy or closed workspace');
    }
    await flush();
    await _hydrate();
  }

  Future<void> flush() => _writeQueue;

  Future<void> shutdown() async {
    _closing = true;
    store.removeListener(_onStoreChanged);
    await _projection?.future;
    await flush();
  }

  void dispose() {
    store.removeListener(_onStoreChanged);
  }
}
