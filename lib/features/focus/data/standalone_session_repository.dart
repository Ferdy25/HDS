import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/hds_database.dart';
import '../../../core/providers/database_providers.dart';
import '../domain/standalone_session.dart';

/// Stored as a local-only auxiliary snapshot, never as a habit or cloud record.
class StandaloneFocusRepository {
  StandaloneFocusRepository(this.db);
  final HdsDatabase db;
  static const _id = 'standalone-focus-v1';

  Stream<StandaloneSession?> watch() =>
      (db.select(
        db.habitStoreSnapshots,
      )..where((row) => row.id.equals(_id))).watchSingleOrNull().map((row) {
        if (row == null) return null;
        try {
          final data = jsonDecode(row.payloadJson) as Map<String, dynamic>;
          return StandaloneSession.fromEpoch(
            data['start'] as int,
            data['end'] as int,
          );
        } catch (_) {
          return null;
        }
      });

  Future<void> save(StandaloneSession? session) async {
    await db
        .into(db.habitStoreSnapshots)
        .insertOnConflictUpdate(
          HabitStoreSnapshotsCompanion.insert(
            id: _id,
            payloadJson: jsonEncode({
              'start': session?.start.millisecondsSinceEpoch ?? 0,
              'end': session?.end?.millisecondsSinceEpoch ?? 0,
            }),
            updatedAt: DateTime.now(),
          ),
        );
  }
}

final standaloneFocusRepositoryProvider = Provider<StandaloneFocusRepository>(
  (ref) => StandaloneFocusRepository(ref.watch(hdsDatabaseProvider)),
  dependencies: [hdsDatabaseProvider],
);
final standaloneFocusProvider = StreamProvider<StandaloneSession?>(
  (ref) => ref.watch(standaloneFocusRepositoryProvider).watch(),
  dependencies: [standaloneFocusRepositoryProvider],
);
