import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/habit_store_persistence.dart';
import '../../../../core/providers/database_providers.dart';
import '../../data/drift_accountability_repository.dart';
import '../../domain/accountability.dart';

final habitStorePersistenceProvider = Provider<HabitStorePersistence>((ref) {
  throw StateError('No active workspace persistence');
}, dependencies: []);

final accountabilityRepositoryProvider = Provider<AccountabilityRepository>((
  ref,
) {
  return DriftAccountabilityRepository(ref.watch(hdsDatabaseProvider));
}, dependencies: [hdsDatabaseProvider]);

final accountabilityStatusProvider =
    StreamProvider.family<AccountabilityStatus?, String>((ref, id) {
      return ref.watch(accountabilityRepositoryProvider).watchStatus(id);
    }, dependencies: [accountabilityRepositoryProvider]);

final accountabilityStatusesProvider =
    StreamProvider<Map<String, AccountabilityStatus>>((ref) {
      return ref.watch(accountabilityRepositoryProvider).watchStatuses();
    }, dependencies: [accountabilityRepositoryProvider]);

final accountabilityViewModelProvider = Provider<AccountabilityViewModel>(
  (ref) {
    return AccountabilityViewModel(
      ref.watch(accountabilityRepositoryProvider),
      ref.watch(habitStorePersistenceProvider),
    );
  },
  dependencies: [
    accountabilityRepositoryProvider,
    habitStorePersistenceProvider,
  ],
);

AccountabilityStatus statusFromMap(
  Map<String, dynamic> habit,
  Map<String, AccountabilityStatus> statuses,
) {
  return statuses[habit['id']?.toString()] ??
      (habit['completed'] == true
          ? AccountabilityStatus.completed
          : AccountabilityStatus.scheduled);
}

String accountabilityLabel(AccountabilityStatus status) {
  return switch (status) {
    AccountabilityStatus.scheduled => 'Scheduled',
    AccountabilityStatus.inProgress => 'In progress',
    AccountabilityStatus.completed => 'Completed',
    AccountabilityStatus.rescheduled => 'Rescheduled',
    AccountabilityStatus.skipped => 'Skipped',
    AccountabilityStatus.missed => 'Missed',
    AccountabilityStatus.recovery => 'Recovery',
    AccountabilityStatus.failed => 'Failed',
  };
}

class AccountabilityViewModel {
  final AccountabilityRepository repository;
  final HabitStorePersistence persistence;

  bool _busy = false;

  AccountabilityViewModel(this.repository, this.persistence);

  AccountabilityTarget? _liveTarget(String id, DateTime date) {
    final store = persistence.store;

    for (final habit in store.habitsForDate(date)) {
      if (habit['id']?.toString() != id) continue;

      if (habit['isOccurrence'] == true &&
          !store.recurringHabits.any(
            (master) => master['id'] == habit['masterId'],
          )) {
        return null;
      }

      return AccountabilityTarget.fromHabit(habit, date);
    }

    return null;
  }

  Future<String?> perform(
    AccountabilityTarget target,
    AccountabilityAction action, {
    int? startMinutes,
  }) async {
    if (_busy) return 'Please try again in a moment.';

    _busy = true;

    try {
      final live = _liveTarget(target.occurrenceId, target.date);

      if (live == null) return 'Habit is no longer available.';

      final now = DateTime.now();
      var current = await repository.readStatus(live);

      if (AccountabilityPolicy.isPending(current) &&
          AccountabilityPolicy.isDue(live, now)) {
        await repository.transition(live, AccountabilityAction.markMissed);

        current = await repository.readStatus(live);
      }

      if (action == AccountabilityAction.start) {
        if (current == AccountabilityStatus.missed) {
          if (!AccountabilityPolicy.canRecover(live, now)) {
            return 'Recovery period has ended.';
          }

          action = AccountabilityAction.recover;
        } else if (!AccountabilityPolicy.sameDay(live.date, now)) {
          return 'You can only start a habit on its scheduled day.';
        }
      }

      if (action == AccountabilityAction.recover &&
          !AccountabilityPolicy.canRecover(live, now)) {
        return 'Recovery period has ended.';
      }

      if (AccountabilityPolicy.nextStatus(current, action) == null) {
        return 'This action is unavailable for the current status.';
      }

      if (action == AccountabilityAction.reschedule ||
          action == AccountabilityAction.rescheduleFocus) {
        if (startMinutes == null || startMinutes < 0 || startMinutes >= 1440) {
          return 'Invalid start time.';
        }

        final updated = live.withStart(startMinutes);

        if (updated.startAt == null ||
            !updated.startAt!.isAfter(now) ||
            updated.startAt == live.startAt) {
          return 'Choose a different time in the future.';
        }

        final success = await persistence.commitProjection(
          write: (save) => repository.transition(
            updated,
            action,
            previousSnapshot: live.snapshot,
            writeProjection: save,
          ),
          apply: () => persistence.store.applyAccountabilityProjection(
            live.occurrenceId,
            live.date,
            startMinutes: startMinutes,
          ),
        );

        return success ? null : 'Unable to reschedule habit.';
      }

      if (action == AccountabilityAction.complete ||
          action == AccountabilityAction.completeDirect) {
        final success = await persistence.commitProjection(
          write: (save) =>
              repository.transition(live, action, writeProjection: save),
          apply: () => persistence.store.applyAccountabilityProjection(
            live.occurrenceId,
            live.date,
            completed: true,
          ),
        );

        return success ? null : 'Unable to complete habit.';
      }

      final success = await repository.transition(live, action);

      return success ? null : 'Habit status has changed.';
    } finally {
      _busy = false;
    }
  }

  Future<void> reconcile() async {
    if (_busy) return;

    _busy = true;

    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      final savedDate = await repository.readScanDate();
      var day = savedDate ?? today;

      day = DateTime(day.year, day.month, day.day);

      if (day.isAfter(today)) day = today;

      while (!day.isAfter(today)) {
        final habits = List<Map<String, dynamic>>.from(
          persistence.store.habitsForDate(day),
        );

        for (final habit in habits) {
          final id = habit['id']?.toString();
          if (id == null) continue;

          final target = _liveTarget(id, day);

          if (target == null || !AccountabilityPolicy.isDue(target, now)) {
            continue;
          }

          await repository.transition(target, AccountabilityAction.markMissed);
        }

        day = DateTime(day.year, day.month, day.day + 1);
      }

      if (savedDate == null ||
          !AccountabilityPolicy.sameDay(savedDate, today)) {
        await repository.saveScanDate(today);
      }
    } finally {
      _busy = false;
    }
  }
}
