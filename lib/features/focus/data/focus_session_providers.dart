import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/hds_database.dart';
import '../../../core/providers/database_providers.dart';
import '../../accountability/domain/accountability.dart';
import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../domain/focus_session.dart';

final focusSessionRepositoryProvider = Provider<FocusSessionRepository>(
  (ref) => FocusSessionRepository(ref.watch(hdsDatabaseProvider)),
);
final activeFocusSessionProvider = StreamProvider<FocusSession?>(
  (ref) => ref.watch(focusSessionRepositoryProvider).watchActive(),
);
final focusSessionViewModelProvider = Provider<FocusSessionViewModel>(
  (ref) => FocusSessionViewModel(
    ref.watch(accountabilityViewModelProvider),
    ref.watch(accountabilityRepositoryProvider),
  ),
);

class FocusSessionRepository {
  final HdsDatabase db;
  FocusSessionRepository(this.db);
  Stream<FocusSession?> watchActive() =>
      (db.select(db.habitOccurrences)
            ..where((t) => t.status.isIn(['inProgress', 'recovery']))
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
            ..limit(1))
          .watchSingleOrNull()
          .map((row) {
            if (row == null) return null;
            final decoded = jsonDecode(row.snapshotJson ?? '{}');
            final snapshot = decoded is Map<String, dynamic>
                ? decoded
                : <String, dynamic>{};
            return FocusSession(
              target: AccountabilityTarget(
                occurrenceId: row.id,
                habitId: row.habitId,
                date: row.occurrenceDate,
                snapshot: snapshot,
              ),
              startedAt: AccountabilityPolicy.focusStartedAt(
                snapshot,
                row.updatedAt,
              ),
              deadline: AccountabilityPolicy.focusDeadline(
                snapshot,
                row.updatedAt,
              ),
              breakUntil: DateTime.tryParse(
                snapshot['focusBreakUntil']?.toString() ?? '',
              )?.toLocal(),
            );
          });
}

class FocusSessionViewModel {
  final AccountabilityViewModel accountability;
  final AccountabilityRepository repository;
  FocusSessionViewModel(this.accountability, this.repository);
  Future<String?> complete(FocusSession session) async {
    if (!session.isExpiredAt(DateTime.now()))
      return 'The timer is still running.';
    // If an occurrence was removed while minimized, keep its historical completion.
    final store = accountability.persistence.store;
    final available = store
        .habitsForDate(session.target.date)
        .any(
          (h) =>
              h['id']?.toString() == session.id &&
              (h['isOccurrence'] != true ||
                  store.recurringHabits.any(
                    (master) => master['id'] == h['masterId'],
                  )),
        );
    if (!available) {
      return await repository.transition(
            session.target,
            AccountabilityAction.complete,
          )
          ? null
          : 'Unable to save historical completion.';
    }
    return accountability.perform(
      session.target,
      AccountabilityAction.complete,
    );
  }

  Future<DateTime> _boundary(FocusSession session, DateTime now) async {
    final statuses = await repository.watchStatuses().first;
    final day = DateTime(now.year, now.month, now.day);
    var boundary = DateTime(now.year, now.month, now.day + 1);
    for (final h in accountability.persistence.store.habitsForDate(day)) {
      final id = h['id']?.toString();
      if (id == null || id == session.id) continue;
      if (h['isOccurrence'] == true &&
          !accountability.persistence.store.recurringHabits.any(
            (master) => master['id'] == h['masterId'],
          ))
        continue;
      final status = statusFromMap(h, statuses);
      if (!AccountabilityPolicy.isPending(status) &&
          !AccountabilityPolicy.isActive(status))
        continue;
      final target = AccountabilityTarget.fromHabit(h, day);
      final start = target.startAt;
      final end = target.endAt;
      if (start == null || end == null || !end.isAfter(now)) continue;
      if (start.isBefore(boundary))
        boundary = start.isBefore(now) ? now : start;
    }
    return boundary;
  }

  Future<List<int>> availableBreaks(
    FocusSession session,
    DateTime stopped,
  ) async {
    if (session.highPriority ||
        session.isOnBreakAt(stopped) ||
        session.isExpiredAt(stopped))
      return [];
    final now = DateTime.now();
    final boundary = await _boundary(session, now);
    return [
      for (final minutes in [1, 5, 7])
        if (stopped.add(Duration(minutes: minutes)).isAfter(now) &&
            session.canFitBreak(
              stopped,
              boundary,
              duration: Duration(minutes: minutes),
            ))
          minutes,
    ];
  }

  Future<bool> canBreak(FocusSession session) async =>
      (await availableBreaks(session, DateTime.now())).isNotEmpty;
  Future<String?> pause(
    FocusSession session, {
    int minutes = 5,
    DateTime? stoppedAt,
  }) async {
    final stopped = stoppedAt ?? DateTime.now();
    if (!(await availableBreaks(session, stopped)).contains(minutes))
      return 'This break no longer fits. Try again.';
    return await repository.transition(
          session.target,
          AccountabilityAction.pauseFocus,
          breakUntil: stopped.add(Duration(minutes: minutes)),
          pausedAt: stopped,
        )
        ? null
        : 'Unable to start break.';
  }

  Future<String?> stop(FocusSession session) async =>
      await repository.transition(
        session.target,
        AccountabilityAction.cancelSession,
      )
      ? null
      : 'Unable to fail this session.';
  Future<String?> reschedule(FocusSession session, int minutes) async =>
      session.highPriority
      ? "High priority cannot be rescheduled."
      : await accountability.perform(
          session.target,
          AccountabilityAction.rescheduleFocus,
          startMinutes: minutes,
        );
}
