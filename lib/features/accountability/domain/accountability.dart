enum AccountabilityStatus {
  scheduled,
  inProgress,
  completed,
  rescheduled,
  skipped,
  missed,
  recovery,
}

enum AccountabilityAction {
  start,
  complete,
  skip,
  reschedule,
  markMissed,
  recover,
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

    if (id == null || id.isEmpty) {
      throw ArgumentError('Habit ID is required');
    }

    return AccountabilityTarget(
      occurrenceId: id,
      habitId: habit['masterId']?.toString() ?? id,
      date: DateTime(date.year, date.month, date.day),
      legacyCompleted: habit['completed'] == true,
      snapshot: {
        'title': habit['title'],
        'category': habit['category'],
        'priority': habit['priority'],
        'duration': habit['duration'],
        'startHour': habit['startHour'],
        'startMinute': habit['startMinute'],
      },
    );
  }

  DateTime? get startAt {
    final hour = snapshot['startHour'];
    final minute = snapshot['startMinute'];

    if (hour is! int || minute is! int) return null;

    return DateTime(date.year, date.month, date.day, hour, minute);
  }

  DateTime? get endAt {
    final start = startAt;
    final duration = snapshot['duration'];

    if (start == null || duration is! int) return null;

    return start.add(Duration(minutes: duration));
  }

  AccountabilityTarget withStart(int minutes) {
    return AccountabilityTarget(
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
}

class AccountabilityPolicy {
  static const recoveryGracePeriod = Duration(minutes: 15);

  static bool isPending(AccountabilityStatus status) {
    return status == AccountabilityStatus.scheduled ||
        status == AccountabilityStatus.rescheduled;
  }

  static bool isDue(AccountabilityTarget target, DateTime now) {
    final end = target.endAt;
    return end != null && !now.isBefore(end);
  }

  static bool canRecover(AccountabilityTarget target, DateTime now) {
    final end = target.endAt;

    return end != null &&
        !now.isBefore(end) &&
        now.isBefore(end.add(recoveryGracePeriod));
  }

  static bool sameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  static AccountabilityStatus? nextStatus(
    AccountabilityStatus current,
    AccountabilityAction action,
  ) {
    switch (action) {
      case AccountabilityAction.start:
        return isPending(current) ? AccountabilityStatus.inProgress : null;

      case AccountabilityAction.complete:
        return current == AccountabilityStatus.inProgress ||
                current == AccountabilityStatus.recovery
            ? AccountabilityStatus.completed
            : null;

      case AccountabilityAction.skip:
        return isPending(current) ? AccountabilityStatus.skipped : null;

      case AccountabilityAction.reschedule:
        return isPending(current) ? AccountabilityStatus.rescheduled : null;

      case AccountabilityAction.markMissed:
        return isPending(current) ? AccountabilityStatus.missed : null;

      case AccountabilityAction.recover:
        return current == AccountabilityStatus.missed
            ? AccountabilityStatus.recovery
            : null;
    }
  }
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
  });
}
