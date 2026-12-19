import '../../accountability/domain/accountability.dart';

enum DailySuggestion {
  plan,
  recover,
  continueFocus,
  nextHabit,
  reflect,
  review,
}

class DailyInsight {
  const DailyInsight({
    required this.total,
    required this.completed,
    required this.active,
    required this.pending,
    required this.missed,
    required this.skipped,
  });

  factory DailyInsight.fromStatuses(Iterable<AccountabilityStatus> statuses) {
    var total = 0;
    var completed = 0;
    var active = 0;
    var pending = 0;
    var missed = 0;
    var skipped = 0;
    for (final status in statuses) {
      total++;
      switch (status) {
        case AccountabilityStatus.completed:
          completed++;
        case AccountabilityStatus.inProgress:
        case AccountabilityStatus.recovery:
          active++;
        case AccountabilityStatus.scheduled:
        case AccountabilityStatus.rescheduled:
          pending++;
        case AccountabilityStatus.missed:
        case AccountabilityStatus.failed:
          missed++;
        case AccountabilityStatus.skipped:
          skipped++;
      }
    }
    return DailyInsight(
      total: total,
      completed: completed,
      active: active,
      pending: pending,
      missed: missed,
      skipped: skipped,
    );
  }

  final int total;
  final int completed;
  final int active;
  final int pending;
  final int missed;
  final int skipped;

  DailySuggestion get suggestion {
    if (total == 0) return DailySuggestion.plan;
    if (active > 0) return DailySuggestion.continueFocus;
    if (missed > 0) return DailySuggestion.recover;
    if (pending > 0) return DailySuggestion.nextHabit;
    if (completed == total) return DailySuggestion.reflect;
    return DailySuggestion.review;
  }
}
