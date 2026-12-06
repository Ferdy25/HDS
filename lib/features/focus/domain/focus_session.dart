import '../../accountability/domain/accountability.dart';

class FocusSession {
  final AccountabilityTarget target;
  final DateTime startedAt;
  final DateTime? deadline;
  final DateTime? breakUntil;
  const FocusSession({
    required this.target,
    required this.startedAt,
    this.deadline,
    this.breakUntil,
  });
  String get id => target.occurrenceId;
  bool get highPriority => target.highPriority;
  int get breakDurationMs =>
      (target.snapshot['focusBreakDurationMs'] as int?) ?? 300000;
  String get title => target.snapshot['title']?.toString() ?? 'Focus Session';
  int get durationMinutes =>
      AccountabilityPolicy.focusDuration(target.snapshot);
  DateTime get endsAt =>
      deadline ?? startedAt.add(Duration(minutes: durationMinutes));
  bool isOnBreakAt(DateTime now) =>
      breakUntil != null && now.isBefore(breakUntil!);
  Duration breakRemainingAt(DateTime now) =>
      isOnBreakAt(now) ? breakUntil!.difference(now) : Duration.zero;
  Duration remainingAt(DateTime now) {
    final effectiveNow = isOnBreakAt(now) ? breakUntil! : now;
    final remaining = endsAt.difference(effectiveNow);
    return remaining.isNegative ? Duration.zero : remaining;
  }

  double progressAt(DateTime now) =>
      (1 - remainingAt(now).inMilliseconds / (durationMinutes * 60000))
          .clamp(0.0, 1.0)
          .toDouble();
  bool isExpiredAt(DateTime now) => !now.isBefore(endsAt);
  bool canFitBreak(
    DateTime now,
    DateTime boundary, {
    Duration duration = AccountabilityPolicy.focusBreakDuration,
  }) =>
      !highPriority &&
      !isOnBreakAt(now) &&
      !isExpiredAt(now) &&
      !now.add(duration).add(remainingAt(now)).isAfter(boundary);
}
