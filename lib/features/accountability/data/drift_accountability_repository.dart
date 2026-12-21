import 'dart:convert';

import '../../../core/sync/habit_live.dart';

import 'package:drift/drift.dart';

import '../../../core/database/hds_database.dart';
import '../domain/accountability.dart';

class DriftAccountabilityRepository implements AccountabilityRepository {
  final HdsDatabase db;
  final DateTime Function() clock;
  DriftAccountabilityRepository(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  Future<HabitOccurrence?> _find(String id) => (db.select(
    db.habitOccurrences,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  Map<String, dynamic> _snapshot(HabitOccurrence? row) {
    final decoded = jsonDecode(row?.snapshotJson ?? '{}');
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  @override
  Stream<AccountabilityStatus?> watchStatus(String id) =>
      (db.select(
        db.habitOccurrences,
      )..where((t) => t.id.equals(id))).watchSingleOrNull().map(
        (r) => r == null ? null : AccountabilityStatus.values.byName(r.status),
      );
  @override
  Stream<Map<String, AccountabilityStatus>> watchStatuses() => db
      .select(db.habitOccurrences)
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            row.id: AccountabilityStatus.values.byName(row.status),
        },
      );
  @override
  Future<AccountabilityStatus> readStatus(AccountabilityTarget target) async {
    final row = await _find(target.occurrenceId);
    return row != null
        ? AccountabilityStatus.values.byName(row.status)
        : target.legacyCompleted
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
            updatedAt: clock(),
          ),
        );
  }

  @override
  Future<bool> transition(
    AccountabilityTarget target,
    AccountabilityAction action, {
    Map<String, dynamic>? previousSnapshot,
    Future<void> Function()? writeProjection,
    DateTime? breakUntil,
    DateTime? pausedAt,
    DateTime? verifiedNativeEnd,
  }) => db.transaction(() async {
    final existing = await _find(target.occurrenceId);
    final current = existing != null
        ? AccountabilityStatus.values.byName(existing.status)
        : target.legacyCompleted
        ? AccountabilityStatus.completed
        : AccountabilityStatus.scheduled;
    final now = clock();
    final old = _snapshot(existing);
    if (old['remoteView'] == true && AccountabilityPolicy.isActive(current)) {
      return false;
    }
    final snapshot = <String, dynamic>{...target.snapshot};
    final high =
        (AccountabilityPolicy.isActive(current)
            ? old['priority']
            : snapshot['priority']) ==
        'High';
    final starting =
        action == AccountabilityAction.start ||
        action == AccountabilityAction.recover;
    final original = snapshot['duration'];
    final prior = old['actualDurationMinutes'] is int
        ? old['actualDurationMinutes'] as int
        : 0;
    final carry =
        starting &&
        current == AccountabilityStatus.completed &&
        old['completionType'] == 'small_step' &&
        original is int &&
        prior > 0 &&
        prior < original;
    final requested =
        snapshot['sessionDurationMinutes'] ?? snapshot['smallStepMinutes'];
    final custom = starting && requested != null;
    final preserveDone =
        action == AccountabilityAction.cancelSession &&
        AccountabilityPolicy.isActive(current) &&
        (old['creditedMinutes'] as int? ?? 0) > 0;
    final next = preserveDone
        ? AccountabilityStatus.completed
        : (custom &&
              action == AccountabilityAction.recover &&
              (current == AccountabilityStatus.skipped || carry))
        ? AccountabilityStatus.recovery
        : AccountabilityPolicy.nextStatus(current, action);
    if (next == null) return false;
    if (custom) {
      if (high ||
          original is! int ||
          requested is! int ||
          requested <= 0 ||
          requested > original - (carry ? prior : 0) ||
          !AccountabilityPolicy.sameDay(target.date, now) ||
          target.startAt == null ||
          now.isBefore(target.startAt!) ||
          now
              .add(Duration(minutes: requested))
              .isAfter(DateTime(now.year, now.month, now.day + 1))) {
        return false;
      }
      if (!carry && (![5, 10].contains(requested) || requested >= original)) {
        return false;
      }
      snapshot['originalDurationMinutes'] = original;
      snapshot['creditedMinutes'] = carry ? prior : 0;
      snapshot['sessionDurationMinutes'] = requested;
      snapshot['focusEnabled'] = true;
      snapshot['antiInterventionEnabled'] = true;
      snapshot['recoveryFromStatus'] = current.name;
      if (carry) {
        snapshot['actualDurationMinutes'] = prior;
        snapshot['completionType'] = 'small_step';
      }
      if (requested < original - (carry ? prior : 0)) {
        snapshot['smallStepMinutes'] = requested;
      } else {
        snapshot.remove('smallStepMinutes');
      }
    }
    if (action == AccountabilityAction.rescheduleFocus &&
        (old['creditedMinutes'] as int? ?? 0) > 0) {
      return false;
    }
    if (high &&
        [
          AccountabilityAction.completeDirect,
          AccountabilityAction.skip,
          AccountabilityAction.reschedule,
          AccountabilityAction.rescheduleFocus,
          AccountabilityAction.pauseFocus,
          AccountabilityAction.resumeFocus,
        ].contains(action)) {
      return false;
    }
    if (high &&
        (action == AccountabilityAction.start ||
            action == AccountabilityAction.recover)) {
      snapshot['focusEnabled'] = true;
      snapshot['appLockEnabled'] = true;
      snapshot['antiInterventionEnabled'] = true;
      snapshot['reminderEnabled'] = true;
      // A High session uses the scheduled deadline, not a new full duration.
      final nativeFinished =
          verifiedNativeEnd != null &&
          verifiedNativeEnd == target.endAt &&
          !now.isBefore(verifiedNativeEnd);
      if (action != AccountabilityAction.start ||
          (!AccountabilityPolicy.shouldAutoStart(target, now) &&
              !nativeFinished)) {
        return false;
      }
    }
    if (action == AccountabilityAction.start ||
        action == AccountabilityAction.recover) {
      final active =
          await (db.select(db.habitOccurrences)
                ..where((t) => t.status.isIn(['inProgress', 'recovery']))
                ..limit(1))
              .getSingleOrNull();
      if (active != null) return false;
      snapshot['focusEnabled'] = true;
      snapshot['antiInterventionEnabled'] = true;
      snapshot['focusStartedAt'] = (high ? target.startAt! : now)
          .toIso8601String();
      snapshot['focusEndsAt'] =
          (high
                  ? target.endAt!
                  : now.add(
                      Duration(
                        minutes: AccountabilityPolicy.focusDuration(snapshot),
                      ),
                    ))
              .toIso8601String();
      snapshot.remove('focusBreakUntil');
    }
    if (action == AccountabilityAction.completeDirect &&
        snapshot['priority'] != null) {
      return false;
    }
    if (action == AccountabilityAction.completeDirect &&
        (!AccountabilityPolicy.sameDay(target.date, now) ||
            (current == AccountabilityStatus.missed &&
                !AccountabilityPolicy.canRecover(target, now)))) {
      return false;
    }
    if (AccountabilityPolicy.isActive(current)) {
      if (existing == null) return false;
      final deadline = AccountabilityPolicy.focusDeadline(
        old,
        existing.updatedAt,
      );
      final expired = !now.isBefore(deadline);
      if (action == AccountabilityAction.complete && !expired) return false;
      if (action != AccountabilityAction.complete && expired) return false;
      if (action == AccountabilityAction.pauseFocus) {
        final priorBreak = DateTime.tryParse(
          old['focusBreakUntil']?.toString() ?? '',
        );
        final stopped = pausedAt ?? now;
        if (breakUntil == null ||
            stopped.isAfter(now) ||
            stopped.isBefore(
              AccountabilityPolicy.focusStartedAt(old, existing.updatedAt),
            ) ||
            !stopped.isBefore(deadline) ||
            !breakUntil.isAfter(now) ||
            (priorBreak != null && stopped.isBefore(priorBreak))) {
          return false;
        }
        final length = breakUntil.difference(stopped);
        if (![
          const Duration(minutes: 1),
          const Duration(minutes: 5),
          const Duration(minutes: 7),
        ].contains(length)) {
          return false;
        }
        snapshot.addAll(old);
        snapshot['focusStartedAt'] = AccountabilityPolicy.focusStartedAt(
          old,
          existing.updatedAt,
        ).toIso8601String();
        snapshot['focusEndsAt'] = deadline
            .add(breakUntil.difference(stopped))
            .toIso8601String();
        snapshot['focusBreakUntil'] = breakUntil.toIso8601String();
        snapshot['focusBreakDurationMs'] = length.inMilliseconds;
      } else if (action == AccountabilityAction.resumeFocus) {
        final until = DateTime.tryParse(
          old['focusBreakUntil']?.toString() ?? '',
        );
        if (until == null || !now.isBefore(until)) return false;
        // Return unused break time, retaining the exact remaining focus time.
        snapshot.addAll(old);
        snapshot['focusEndsAt'] = deadline
            .subtract(until.difference(now))
            .toIso8601String();
        snapshot.remove('focusBreakUntil');
        snapshot.remove('focusBreakDurationMs');
      } else if (action == AccountabilityAction.complete ||
          action == AccountabilityAction.cancelSession) {
        snapshot.addAll(old);
      }
    }
    if (next == AccountabilityStatus.completed) {
      final planned =
          snapshot['originalDurationMinutes'] ?? snapshot['duration'];
      snapshot['originalDurationMinutes'] = planned;
      if (preserveDone) {
        snapshot['actualDurationMinutes'] = old['creditedMinutes'];
        snapshot['completionType'] = 'small_step';
      } else if (action == AccountabilityAction.completeDirect) {
        snapshot['completionType'] = 'manual';
        snapshot['actualDurationMinutes'] = null;
      } else {
        final cumulative =
            (snapshot['creditedMinutes'] as int? ?? 0) +
            AccountabilityPolicy.focusDuration(snapshot);
        snapshot['actualDurationMinutes'] = cumulative;
        snapshot['completionType'] = planned is int && cumulative < planned
            ? 'small_step'
            : 'full';
      }
    }
    await db
        .into(db.habitOccurrences)
        .insertOnConflictUpdate(
          HabitOccurrencesCompanion.insert(
            id: target.occurrenceId,
            habitId: target.habitId,
            occurrenceDate: target.date,
            status: Value(next.name),
            snapshotJson: Value(jsonEncode(snapshot)),
            createdAt: existing?.createdAt ?? now,
            updatedAt: now,
          ),
        );
    await HabitLive.stage(db, target.occurrenceId, now);
    final eventName = switch (action) {
      AccountabilityAction.markMissed => 'habit_missed',
      AccountabilityAction.recover => 'habit_recovery_started',
      AccountabilityAction.cancelSession => 'habit_session_failed',
      AccountabilityAction.pauseFocus => 'habit_focus_break',
      AccountabilityAction.resumeFocus => 'habit_focus_resumed',
      AccountabilityAction.rescheduleFocus ||
      AccountabilityAction.reschedule => 'habit_reschedule',
      AccountabilityAction.completeDirect ||
      AccountabilityAction.complete => 'habit_complete',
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
                'habit': snapshot,
                'previousHabit': ?previousSnapshot,
              }),
            ),
          ),
        );
    if (next == AccountabilityStatus.completed) {
      final completedAt =
          action == AccountabilityAction.complete && existing != null
          ? AccountabilityPolicy.focusDeadline(old, existing.updatedAt)
          : now;
      await db
          .into(db.habitCompletions)
          .insertOnConflictUpdate(
            HabitCompletionsCompanion.insert(
              id: '${target.occurrenceId}:completed',
              habitId: target.habitId,
              occurrenceId: Value(target.occurrenceId),
              occurrenceDate: target.date,
              completionStatus: 'completed',
              completedAt: Value(completedAt),
              createdAt: now,
            ),
          );
    }
    if (writeProjection != null) await writeProjection();
    return true;
  });
}
