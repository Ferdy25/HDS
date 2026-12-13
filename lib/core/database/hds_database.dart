import 'workspace_key.dart';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'hds_tables.dart';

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
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(habitStoreSnapshots);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
