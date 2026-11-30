import 'dart:convert';

import 'package:drift/drift.dart';

import '../../features/habits/data/habit_store.dart';
import 'hds_database.dart';

/// DB-2 Stage 1 bridge: hydrates HabitStore and serializes subsequent changes.
/// It intentionally preserves the existing synchronous HabitStore API.
class HabitStorePersistence {
  HabitStorePersistence._(this.db, this.store);

  final HdsDatabase db;
  final HabitStore store;
  bool _hydrating = false;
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
      final row = await (db.select(db.habitStoreSnapshots)
        ..where((t) => t.id.equals('habit-store-v1'))).getSingleOrNull();
      if (row != null) {
        final decoded = jsonDecode(row.payloadJson);
        if (decoded is Map<String, dynamic>) {
          store.restorePersistenceSnapshot(decoded);
        }
      }
    } finally {
      _hydrating = false;
    }
  }

  void _onStoreChanged() {
    if (_hydrating) return;
    final payload = jsonEncode(store.exportPersistenceSnapshot());
    _writeQueue = _writeQueue.then((_) async {
      await db.into(db.habitStoreSnapshots).insertOnConflictUpdate(
        HabitStoreSnapshotsCompanion.insert(
          id: 'habit-store-v1',
          payloadJson: payload,
          updatedAt: DateTime.now(),
        ),
      );
    });
  }

  Future<void> flush() => _writeQueue;

  void dispose() {
    store.removeListener(_onStoreChanged);
  }
}
