/// Independent local session. Scheduled mode is a one-shot window; indefinite
/// mode keeps elapsed time until an explicit stop. Absolute timestamps survive
/// suspension and do not depend on periodic UI ticks.
class StandaloneSession {
  const StandaloneSession(this.start, this.end);
  final DateTime start;
  final DateTime? end;

  bool pendingAt(DateTime now) => now.isBefore(start);
  bool finishedAt(DateTime now) => end != null && !now.isBefore(end!);
  bool activeAt(DateTime now) => !pendingAt(now) && !finishedAt(now);
  Duration displayAt(DateTime now) {
    final value = pendingAt(now)
        ? start.difference(now)
        : end == null
        ? now.difference(start)
        : end!.difference(now);
    return value.isNegative ? Duration.zero : value;
  }

  static StandaloneSession? fromEpoch(int start, int end) {
    if (start <= 0 || (end != 0 && end <= start)) return null;
    return StandaloneSession(
      DateTime.fromMillisecondsSinceEpoch(start),
      end == 0 ? null : DateTime.fromMillisecondsSinceEpoch(end),
    );
  }

  factory StandaloneSession.scheduled(
    DateTime now,
    int startMinute,
    int endMinute,
  ) {
    if (startMinute < 0 ||
        startMinute >= 1440 ||
        endMinute < 0 ||
        endMinute >= 1440 ||
        startMinute == endMinute) {
      throw ArgumentError('Choose different valid start and end times.');
    }
    DateTime at(DateTime day, int minute) =>
        DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);
    var start = at(now, startMinute);
    if (start.isBefore(
      DateTime(now.year, now.month, now.day, now.hour, now.minute),
    )) {
      start = at(DateTime(now.year, now.month, now.day + 1), startMinute);
    }
    final end = at(
      endMinute < startMinute
          ? DateTime(start.year, start.month, start.day + 1)
          : start,
      endMinute,
    );
    return StandaloneSession(start, end);
  }

  static String format(Duration d) {
    final seconds = d.inSeconds;
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${pad(seconds ~/ 3600)}:${pad(seconds ~/ 60 % 60)}:${pad(seconds % 60)}';
  }
}
