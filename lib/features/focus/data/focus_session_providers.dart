import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/hds_database.dart';
import '../../../core/providers/database_providers.dart';
import '../../accountability/domain/accountability.dart';
import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../domain/focus_session.dart';
import '../data/focus_lock_platform.dart';
import '../../accountability/data/drift_accountability_repository.dart';

final focusSessionRepositoryProvider = Provider<FocusSessionRepository>(
  (ref) => FocusSessionRepository(ref.watch(hdsDatabaseProvider)),
  dependencies: [hdsDatabaseProvider],
);
final focusProgressClockProvider = StreamProvider.autoDispose<DateTime>(
  (ref) => Stream.periodic(const Duration(seconds: 1), (_) => DateTime.now()),
);
final habitFocusProgressProvider =
    StreamProvider<Map<String, Map<String, dynamic>>>((ref) {
      final db = ref.watch(hdsDatabaseProvider);
      return db
          .select(db.habitOccurrences)
          .watch()
          .map(
            (rows) => {
              for (final row in rows) row.id: _decodeProgress(row.snapshotJson),
            },
          );
    }, dependencies: [hdsDatabaseProvider]);
Map<String, dynamic> _decodeProgress(String? raw) {
  try {
    final value = jsonDecode(raw ?? '{}');
    return value is Map<String, dynamic> ? value : {};
  } catch (_) {
    return {};
  }
}

final activeFocusSessionProvider = StreamProvider<FocusSession?>(
  (ref) => ref.watch(focusSessionRepositoryProvider).watchActive(),
  dependencies: [focusSessionRepositoryProvider],
);
final focusSessionViewModelProvider = Provider<FocusSessionViewModel>(
  (ref) => FocusSessionViewModel(
    ref.watch(accountabilityViewModelProvider),
    ref.watch(accountabilityRepositoryProvider),
    platform: ref.watch(focusLockPlatformProvider),
  ),
  dependencies: [
    accountabilityViewModelProvider,
    accountabilityRepositoryProvider,
    focusLockPlatformProvider,
  ],
);

class FocusSessionRepository {
  final HdsDatabase db;
  FocusSessionRepository(this.db);
  Stream<FocusSession?> watchActive() =>
      (db.select(db.habitOccurrences)
            ..where(
              (t) =>
                  t.status.isIn(['inProgress', 'recovery']) &
                  (t.snapshotJson.isNull() |
                      t.snapshotJson.like('%"remoteView":true%').not()),
            )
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
  final FocusLockPlatform platform;
  FocusSessionViewModel(
    this.accountability,
    this.repository, {
    this.platform = const FocusLockPlatform(),
  });
  Future<Map<String, dynamic>> readProgress(String id) async {
    final repo = repository;
    if (repo is! DriftAccountabilityRepository) return {};
    final db = repo.db;
    final row = await (db.select(
      db.habitOccurrences,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return _decodeProgress(row?.snapshotJson);
  }

  Future<String?> startSmallStep(AccountabilityTarget target, int minutes) =>
      _startSegment(target, minutes, fullRemaining: false);
  Future<String?> continueRemaining(AccountabilityTarget target) =>
      _startSegment(target, 0, fullRemaining: true);
  Future<String?> _startSegment(
    AccountabilityTarget target,
    int minutes, {
    required bool fullRemaining,
  }) async {
    final now = DateTime.now();
    if (target.highPriority ||
        !AccountabilityPolicy.sameDay(target.date, now)) {
      return 'Small Step is only for Low priority today.';
    }
    final store = accountability.persistence.store;
    final matches = store
        .habitsForDate(target.date)
        .where(
          (h) =>
              h['id']?.toString() == target.occurrenceId &&
              (h['isOccurrence'] != true ||
                  store.recurringHabits.any((m) => m['id'] == h['masterId'])),
        );
    if (matches.isEmpty) return 'Habit is no longer available.';
    final habit = matches.first;
    final live = AccountabilityTarget.fromHabit(habit, target.date);
    final settings = store.executionSettingsFor(habit);
    if (live.highPriority ||
        settings['focusEnabled'] != true ||
        live.startAt == null ||
        now.isBefore(live.startAt!)) {
      return 'This shorter target is not available.';
    }
    final status = await repository.readStatus(live);
    final previous = await readProgress(live.occurrenceId);
    final prior =
        status == AccountabilityStatus.completed &&
            previous['completionType'] == 'small_step'
        ? (previous['actualDurationMinutes'] as int? ?? 0)
        : 0;
    final original = live.snapshot['duration'] as int? ?? 0;
    final remaining = original - prior;
    final continuing = prior > 0 && remaining > 0;
    if (status == AccountabilityStatus.completed && !continuing) {
      return 'No remaining session is available.';
    }
    if (fullRemaining && !continuing) return 'Complete a Small Step first.';
    if (!continuing &&
        !AccountabilityPolicy.isPending(status) &&
        status != AccountabilityStatus.missed &&
        status != AccountabilityStatus.skipped) {
      return 'This habit cannot be recovered.';
    }
    final length = fullRemaining ? remaining : minutes;
    if (length <= 0 ||
        length > remaining ||
        (!continuing && (length >= original || ![5, 10].contains(length)))) {
      return 'This duration is not available.';
    }
    final session = FocusSession(target: live, startedAt: now);
    if (now
        .add(Duration(minutes: length))
        .isAfter(await _boundary(session, now))) {
      return 'This session overlaps another habit.';
    }
    if (FocusLockPlatform.supported && settings['appLockEnabled'] == true) {
      final problem = await platform.readinessProblem();
      if (problem != null) return problem;
    }
    final smallTarget = AccountabilityTarget(
      occurrenceId: live.occurrenceId,
      habitId: live.habitId,
      date: live.date,
      snapshot: {
        ...live.snapshot,
        ...settings,
        'focusEnabled': true,
        'antiInterventionEnabled': true,
        'sessionDurationMinutes': length,
        if (!fullRemaining) 'smallStepMinutes': length,
      },
    );
    return await repository.transition(
          smallTarget,
          AccountabilityPolicy.isPending(status)
              ? AccountabilityAction.start
              : AccountabilityAction.recover,
        )
        ? null
        : 'Unable to start. Another session may be active.';
  }

  Future<String?> complete(FocusSession session) async {
    if (!session.isExpiredAt(DateTime.now())) {
      return 'The timer is still running.';
    }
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
          )) {
        continue;
      }
      final status = statusFromMap(h, statuses);
      if (!AccountabilityPolicy.isPending(status) &&
          !AccountabilityPolicy.isActive(status)) {
        continue;
      }
      final target = AccountabilityTarget.fromHabit(h, day);
      final start = target.startAt;
      final end = target.endAt;
      if (start == null || end == null || !end.isAfter(now)) continue;
      if (start.isBefore(boundary)) {
        boundary = start.isBefore(now) ? now : start;
      }
    }
    return boundary;
  }

  Future<List<int>> availableBreaks(
    FocusSession session,
    DateTime stopped,
  ) async {
    if (session.highPriority ||
        session.isOnBreakAt(stopped) ||
        session.isExpiredAt(stopped)) {
      return [];
    }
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
    if (!(await availableBreaks(session, stopped)).contains(minutes)) {
      return 'This break no longer fits. Try again.';
    }
    return await repository.transition(
          session.target,
          AccountabilityAction.pauseFocus,
          breakUntil: stopped.add(Duration(minutes: minutes)),
          pausedAt: stopped,
        )
        ? null
        : 'Unable to start break.';
  }

  Future<String?> resume(FocusSession session) async =>
      await repository.transition(
        session.target,
        AccountabilityAction.resumeFocus,
      )
      ? null
      : 'Break has already ended.';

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
