import '../../../focus/data/focus_lock_platform.dart';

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

final pendingBrowserFocusProvider = Provider<Set<String>>(
  (ref) => const <String>{},
  dependencies: [],
);

final accountabilityViewModelProvider = Provider<AccountabilityViewModel>(
  (ref) {
    return AccountabilityViewModel(
      ref.watch(accountabilityRepositoryProvider),
      ref.watch(habitStorePersistenceProvider),
      platform: ref.watch(focusLockPlatformProvider),
      pendingBrowserFocus: ref.watch(pendingBrowserFocusProvider),
    );
  },
  dependencies: [
    accountabilityRepositoryProvider,
    habitStorePersistenceProvider,
    focusLockPlatformProvider,
    pendingBrowserFocusProvider,
  ],
);

AccountabilityStatus statusFromMap(
  Map<String, dynamic> habit,
  Map<String, AccountabilityStatus> statuses,
) {
  final cached = statuses[habit['id']?.toString()];
  // A deadline inferred locally must not mask a completed remote projection.
  if (habit['completed'] == true &&
      (cached == AccountabilityStatus.missed ||
          cached == AccountabilityStatus.scheduled ||
          cached == AccountabilityStatus.rescheduled)) {
    return AccountabilityStatus.completed;
  }
  return cached ??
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

  final FocusLockPlatform platform;
  final Set<String> pendingBrowserFocus;

  bool waitingForReview(Map<String, dynamic> habit) =>
      pendingBrowserFocus.contains(habit['id']) ||
      pendingBrowserFocus.contains(habit['masterId']);
  bool _busy = false;

  AccountabilityViewModel(
    this.repository,
    this.persistence, {
    this.platform = const FocusLockPlatform(),
    this.pendingBrowserFocus = const <String>{},
  });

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

      if (live.highPriority &&
          (action == AccountabilityAction.start ||
              action == AccountabilityAction.recover)) {
        return 'High priority starts automatically at its scheduled time.';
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

      if (action == AccountabilityAction.start ||
          action == AccountabilityAction.recover) {
        final settings = persistence.store.executionSettingsFor(live.snapshot);
        // The timer may start early, but may not occupy a scheduled High session.
        final finish = now.add(
          Duration(minutes: AccountabilityPolicy.focusDuration(live.snapshot)),
        );
        final statuses = await repository.watchStatuses().first;
        for (final habit in persistence.store.habitsForDate(now)) {
          if (habit['id'] == live.occurrenceId ||
              habit['priority'] != 'High' ||
              (habit['isOccurrence'] == true &&
                  !persistence.store.recurringHabits.any(
                    (m) => m['id'] == habit['masterId'],
                  )) ||
              !AccountabilityPolicy.isPending(statusFromMap(habit, statuses))) {
            continue;
          }
          final other = AccountabilityTarget.fromHabit(habit, now);
          if (other.startAt != null &&
              other.endAt != null &&
              other.endAt!.isAfter(now) &&
              other.startAt!.isBefore(finish)) {
            return 'This session would overlap a High priority habit.';
          }
        }
        if (FocusLockPlatform.supported && settings['appLockEnabled'] == true) {
          final problem = await platform.readinessProblem();
          if (problem != null) return problem;
        }
      }

      final success = await repository.transition(live, action);

      return success ? null : 'Habit status has changed.';
    } finally {
      _busy = false;
    }
  }

  Future<void> autoStartHigh() async {
    if (_busy) return;
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    final due = <AccountabilityTarget>[];
    for (final habit in persistence.store.habitsForDate(day)) {
      final id = habit['id']?.toString();
      if (id == null ||
          habit['priority'] != 'High' ||
          habit['completed'] == true ||
          waitingForReview(habit)) {
        continue;
      }
      final target = _liveTarget(id, day);
      if (target != null && AccountabilityPolicy.shouldAutoStart(target, now)) {
        due.add(target);
      }
    }
    if (due.isEmpty) return;
    due.sort((a, b) => a.startAt!.compareTo(b.startAt!));
    _busy = true;
    try {
      for (final target in due) {
        if (!AccountabilityPolicy.isPending(
          await repository.readStatus(target),
        )) {
          continue;
        }
        if (FocusLockPlatform.supported &&
            await platform.readinessProblem() != null) {
          return;
        }
        if (await repository.transition(target, AccountabilityAction.start)) {
          return;
        }
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _applyNativeHighCompletions() async {
    if (!FocusLockPlatform.supported) return;
    final reports = await platform.autoHighCompleted();
    final acknowledged = <String>[];
    for (final report in reports.whereType<Map>()) {
      final id = report['id'];
      final start = report['start'];
      final end = report['end'];
      if (id is! String || start is! int || end is! int || end <= start) {
        continue;
      }
      final plannedStart = DateTime.fromMillisecondsSinceEpoch(start);
      final plannedEnd = DateTime.fromMillisecondsSinceEpoch(end);
      final target = _liveTarget(id, plannedStart);
      if (target == null ||
          !target.highPriority ||
          target.startAt != plannedStart ||
          target.endAt != plannedEnd) {
        acknowledged.add(id);
        continue;
      }
      final status = await repository.readStatus(target);
      if (!AccountabilityPolicy.isPending(status)) {
        acknowledged.add(id);
        continue;
      }
      final statuses = await repository.watchStatuses().first;
      if (statuses.values.any(AccountabilityPolicy.isActive)) break;
      if (!await repository.transition(
        target,
        AccountabilityAction.start,
        verifiedNativeEnd: plannedEnd,
      )) {
        continue;
      }
      final saved = await persistence.commitProjection(
        write: (save) => repository.transition(
          target,
          AccountabilityAction.complete,
          writeProjection: save,
        ),
        apply: () => persistence.store.applyAccountabilityProjection(
          target.occurrenceId,
          target.date,
          completed: true,
        ),
      );
      if (saved) acknowledged.add(id);
    }
    await platform.acknowledgeAutoHigh(acknowledged);
  }

  Future<void> reconcile() async {
    if (_busy) return;

    _busy = true;

    try {
      try {
        await _applyNativeHighCompletions();
      } catch (_) {
        /* Native report unavailable: retain normal local reconciliation. */
      }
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

          if (target.highPriority &&
              target.endAt != null &&
              now.difference(target.endAt!) < const Duration(seconds: 3)) {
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
