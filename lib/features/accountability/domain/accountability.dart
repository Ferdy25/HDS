import '../../habits/domain/habit_execution_policy.dart';

enum AccountabilityStatus {
  scheduled,
  inProgress,
  completed,
  rescheduled,
  skipped,
  missed,
  recovery,
  failed,
}

enum AccountabilityAction {
  start,
  complete,
  skip,
  reschedule,
  markMissed,
  recover,
  cancelSession,
  completeDirect,
  pauseFocus,
  resumeFocus,
  rescheduleFocus,
}

class AccountabilityTarget {
  final String occurrenceId;
  final String habitId;
  final DateTime date;
  final bool legacyCompleted;
  final Map<String, dynamic> snapshot;
  const AccountabilityTarget({
    required this.occurrenceId,
    required this.habitId,
    required this.date,
    this.legacyCompleted = false,
    this.snapshot = const {},
  });
  factory AccountabilityTarget.fromHabit(
    Map<String, dynamic> habit,
    DateTime date,
  ) {
    final id = habit['id']?.toString();
    if (id == null || id.isEmpty) throw ArgumentError('Habit ID is required');
    return AccountabilityTarget(
      occurrenceId: id,
      habitId: habit['masterId']?.toString() ?? id,
      date: DateTime(date.year, date.month, date.day),
      legacyCompleted: habit['completed'] == true,
      snapshot: {
        for (final key in [
          'title',
          'category',
          'priority',
          'duration',
          'startHour',
          'startMinute',
          'appLockEnabled',
          'focusEnabled',
          'antiInterventionEnabled',
          'reminderEnabled',
        ])
          key: habit[key],
        'priority': habit['priority'] == 'High' ? 'High' : 'Low',
        ...HabitExecutionPolicy.effective(
          habit,
          habit['priority'] == 'High' ? 'High' : 'Low',
        ),
      },
    );
  }
  bool get highPriority => snapshot['priority'] == 'High';
  DateTime? get startAt {
    final h = snapshot['startHour'];
    final m = snapshot['startMinute'];
    if (h is! int || m is! int) return null;
    return DateTime(date.year, date.month, date.day, h, m);
  }

  DateTime? get endAt {
    final start = startAt;
    final duration = snapshot['duration'];
    if (start == null || duration is! int) return null;
    return start.add(Duration(minutes: duration));
  }

  AccountabilityTarget withStart(int minutes) => AccountabilityTarget(
    occurrenceId: occurrenceId,
    habitId: habitId,
    date: date,
    legacyCompleted: legacyCompleted,
    snapshot: {
      ...snapshot,
      'startHour': minutes ~/ 60,
      'startMinute': minutes % 60,
    },
  );
}

class AccountabilityPolicy {
  static const recoveryGracePeriod = Duration(minutes: 15);
  static const focusBreakDuration = Duration(minutes: 5);
  static bool isPending(AccountabilityStatus s) =>
      s == AccountabilityStatus.scheduled ||
      s == AccountabilityStatus.rescheduled;
  static bool isActive(AccountabilityStatus s) =>
      s == AccountabilityStatus.inProgress ||
      s == AccountabilityStatus.recovery;
  static bool isDue(AccountabilityTarget t, DateTime now) =>
      t.endAt != null && !now.isBefore(t.endAt!);
  static bool shouldAutoStart(AccountabilityTarget t, DateTime now) =>
      t.highPriority &&
      t.startAt != null &&
      t.endAt != null &&
      !now.isBefore(t.startAt!) &&
      now.isBefore(t.endAt!);
  static bool canRecover(AccountabilityTarget t, DateTime now) =>
      t.endAt != null &&
      !now.isBefore(t.endAt!) &&
      now.isBefore(t.endAt!.add(recoveryGracePeriod));
  static bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
  static DateTime focusStartedAt(
    Map<String, dynamic> snapshot,
    DateTime fallback,
  ) =>
      DateTime.tryParse(snapshot['focusStartedAt']?.toString() ?? '')
          ?.toLocal() ??
      fallback.toLocal();
  static int focusDuration(Map<String, dynamic> snapshot) {
    final d =
        snapshot['sessionDurationMinutes'] ??
        snapshot['smallStepMinutes'] ??
        snapshot['duration'];
    return d is int && d > 0 ? d : 1;
  }

  static DateTime focusDeadline(
    Map<String, dynamic> snapshot,
    DateTime fallback,
  ) =>
      DateTime.tryParse(snapshot['focusEndsAt']?.toString() ?? '')?.toLocal() ??
      focusStartedAt(
        snapshot,
        fallback,
      ).add(Duration(minutes: focusDuration(snapshot)));
  static AccountabilityStatus? nextStatus(
    AccountabilityStatus current,
    AccountabilityAction action,
  ) => switch (action) {
    AccountabilityAction.start =>
      isPending(current) ? AccountabilityStatus.inProgress : null,
    AccountabilityAction.complete =>
      isActive(current) ? AccountabilityStatus.completed : null,
    AccountabilityAction.completeDirect =>
      isPending(current) || current == AccountabilityStatus.missed
          ? AccountabilityStatus.completed
          : null,
    AccountabilityAction.skip =>
      isPending(current) ? AccountabilityStatus.skipped : null,
    AccountabilityAction.reschedule =>
      isPending(current) ? AccountabilityStatus.rescheduled : null,
    AccountabilityAction.markMissed =>
      isPending(current) ? AccountabilityStatus.missed : null,
    AccountabilityAction.recover =>
      current == AccountabilityStatus.missed
          ? AccountabilityStatus.recovery
          : null,
    AccountabilityAction.cancelSession =>
      isActive(current) ? AccountabilityStatus.failed : null,
    AccountabilityAction.pauseFocus ||
    AccountabilityAction.resumeFocus => isActive(current) ? current : null,
    AccountabilityAction.rescheduleFocus =>
      isActive(current) ? AccountabilityStatus.rescheduled : null,
  };
}

abstract class AccountabilityRepository {
  Stream<AccountabilityStatus?> watchStatus(String occurrenceId);
  Stream<Map<String, AccountabilityStatus>> watchStatuses();
  Future<AccountabilityStatus> readStatus(AccountabilityTarget target);
  Future<DateTime?> readScanDate();
  Future<void> saveScanDate(DateTime date);
  Future<bool> transition(
    AccountabilityTarget target,
    AccountabilityAction action, {
    Map<String, dynamic>? previousSnapshot,
    Future<void> Function()? writeProjection,
    DateTime? breakUntil,
    DateTime? pausedAt,
    DateTime? verifiedNativeEnd,
  });
}
