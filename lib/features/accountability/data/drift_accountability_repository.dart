import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/hds_database.dart';
import '../domain/accountability.dart';

class DriftAccountabilityRepository implements AccountabilityRepository {
  final HdsDatabase db;

  DriftAccountabilityRepository(this.db);

  Future<HabitOccurrence?> _find(String id) {
    return (db.select(
      db.habitOccurrences,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  @override
  Stream<AccountabilityStatus?> watchStatus(String occurrenceId) {
    return (db.select(
      db.habitOccurrences,
    )..where((t) => t.id.equals(occurrenceId))).watchSingleOrNull().map(
      (row) =>
          row == null ? null : AccountabilityStatus.values.byName(row.status),
    );
  }

  @override
  Stream<Map<String, AccountabilityStatus>> watchStatuses() {
    return db
        .select(db.habitOccurrences)
        .watch()
        .map(
          (rows) => {
            for (final row in rows)
              row.id: AccountabilityStatus.values.byName(row.status),
          },
        );
  }

  @override
  Future<AccountabilityStatus> readStatus(AccountabilityTarget target) async {
    final row = await _find(target.occurrenceId);

    if (row != null) {
      return AccountabilityStatus.values.byName(row.status);
    }

    return target.legacyCompleted
        ? AccountabilityStatus.completed
        : AccountabilityStatus.scheduled;
  }

  @override
  Future<DateTime?> readScanDate() async {
    final row = await (db.select(
      db.habitStoreSnapshots,
    )..where((t) => t.id.equals('accountability-scan-v1'))).getSingleOrNull();

    if (row == null) return null;

    final value = jsonDecode(row.payloadJson);
    return value is String ? DateTime.tryParse(value) : null;
  }

  @override
  Future<void> saveScanDate(DateTime date) async {
    await db
        .into(db.habitStoreSnapshots)
        .insertOnConflictUpdate(
          HabitStoreSnapshotsCompanion.insert(
            id: 'accountability-scan-v1',
            payloadJson: jsonEncode(date.toIso8601String()),
            updatedAt: DateTime.now(),
          ),
        );
  }

  @override
  Future<bool> transition(
    AccountabilityTarget target,
    AccountabilityAction action, {
    Map<String, dynamic>? previousSnapshot,
    Future<void> Function()? writeProjection,
  }) {
    return db.transaction(() async {
      final existing = await _find(target.occurrenceId);

      final current = existing != null
          ? AccountabilityStatus.values.byName(existing.status)
          : target.legacyCompleted
          ? AccountabilityStatus.completed
          : AccountabilityStatus.scheduled;

      final next = AccountabilityPolicy.nextStatus(current, action);

      if (next == null) return false;

      final now = DateTime.now();

      await db
          .into(db.habitOccurrences)
          .insertOnConflictUpdate(
            HabitOccurrencesCompanion.insert(
              id: target.occurrenceId,
              habitId: target.habitId,
              occurrenceDate: target.date,
              status: Value(next.name),
              snapshotJson: Value(jsonEncode(target.snapshot)),
              createdAt: existing?.createdAt ?? now,
              updatedAt: now,
            ),
          );

      final eventName = switch (action) {
        AccountabilityAction.markMissed => 'habit_missed',
        AccountabilityAction.recover => 'habit_recovery_started',
        _ => 'habit_${action.name}',
      };

      await db
          .into(db.habitEvents)
          .insert(
            HabitEventsCompanion.insert(
              id: '${target.occurrenceId}:${action.name}:${now.microsecondsSinceEpoch}',
              habitId: target.habitId,
              eventType: eventName,
              occurredAt: now,
              payloadJson: Value(
                jsonEncode({
                  'occurrenceId': target.occurrenceId,
                  'occurrenceDate': target.date.toIso8601String(),
                  'previousStatus': current.name,
                  'newStatus': next.name,
                  'habit': target.snapshot,
                  if (previousSnapshot != null)
                    'previousHabit': previousSnapshot,
                }),
              ),
            ),
          );

      if (next == AccountabilityStatus.completed) {
        await db
            .into(db.habitCompletions)
            .insertOnConflictUpdate(
              HabitCompletionsCompanion.insert(
                id: '${target.occurrenceId}:completed',
                habitId: target.habitId,
                occurrenceId: Value(target.occurrenceId),
                occurrenceDate: target.date,
                completionStatus: 'completed',
                completedAt: Value(now),
                createdAt: now,
              ),
            );
      }

      if (writeProjection != null) {
        await writeProjection();
      }

      return true;
    });
  }
}
