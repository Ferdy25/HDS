import 'workspace_key.dart';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'hds_tables.dart';
import 'habit_mutation_staging.dart';

part 'hds_database.g.dart';

@DriftDatabase(
  tables: [
    Habits,
    HabitOccurrences,
    HabitCompletions,
    HabitScheduleOverrides,
    HabitExceptions,
    HabitArchives,
    Journals,
    HabitEvents,
    HabitStoreSnapshots,
  ],
)
class HdsDatabase extends _$HdsDatabase {
  HdsDatabase({this.workspaceKey = guestWorkspaceKey})
    : super(
        driftDatabase(
          web: DriftWebOptions(
            sqlite3Wasm: Uri.parse("sqlite3.wasm"),
            driftWorker: Uri.parse("drift_worker.dart.js"),
          ),
          name: workspaceKey == guestWorkspaceKey
              ? 'hds_local_database'
              : 'hds_$workspaceKey',
        ),
      );

  final String workspaceKey;

  HdsDatabase.forTesting(
    super.executor, {
    this.workspaceKey = guestWorkspaceKey,
  });

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await HabitMutationStaging.createTables(this);
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(habitStoreSnapshots);
      }
      if (from < 3) {
        await HabitMutationStaging.createTables(this);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // Limits recycled journals only. Do not change durability, clear data
      // or force truncation while a reader is active.
      await customSelect('PRAGMA journal_size_limit = 1048576').get();
      await customSelect('PRAGMA wal_autocheckpoint = 256').get();
    },
  );
}
