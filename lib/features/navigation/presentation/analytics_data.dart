import 'dart:convert';

import '../../../core/database/hds_database.dart';

// UTC date keys represent local calendar labels. No elapsed-hour arithmetic
// across daylight saving transitions.
DateTime calendarKey(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

class ActivityTotals {
  int done = 0, missed = 0, skipped = 0, failed = 0, small = 0;
  int planned = 0, measurable = 0, minutes = 0, unmeasured = 0;
  int get count => done + missed + skipped + failed;
  void add(RecordedActivity r) {
    switch (r.status) {
      case 'completed':
        done++;
        if (r.small) small++;
      case 'missed':
        missed++;
      case 'skipped':
        skipped++;
      case 'failed':
        failed++;
    }
    planned += r.target;
    if (r.actual == null) {
      unmeasured++;
    } else {
      minutes += r.actual!;
      measurable += r.target;
    }
  }
}

typedef RecordedActivity = ({
  String category,
  String status,
  bool small,
  int target,
  int? actual,
});

class ActivityReport {
  ActivityReport(List<HabitOccurrence> rows, DateTime now)
    : today = calendarKey(now) {
    for (final row in rows) {
      final day = calendarKey(row.occurrenceDate);
      if (day.isAfter(today)) continue;
      var status = row.status;
      if (!const {
        'completed',
        'missed',
        'skipped',
        'failed',
        'recovery',
        'inProgress',
      }.contains(status)) {
        continue;
      }
      Map<String, dynamic> data = {};
      try {
        final raw = jsonDecode(row.snapshotJson ?? '{}');
        if (raw is Map<String, dynamic>) data = raw;
      } on FormatException {
        /* Keep the outcome even when older metadata is missing. */
      }
      if (status == 'inProgress' || status == 'recovery') {
        final credit = data['creditedMinutes'];
        if (credit is! int || credit <= 0) continue;
        status = 'completed';
      }
      final duration = data['originalDurationMinutes'] ?? data['duration'];
      final target = duration is int && duration > 0 ? duration : 0;
      final actual = data['actualDurationMinutes'];
      final cat = data['category']?.toString().trim() ?? '';
      final RecordedActivity item = (
        category: cat.isEmpty ? 'Other' : cat,
        status: status,
        small: data['completionType'] == 'small_step',
        target: target,
        actual: actual is int && actual >= 0
            ? actual.clamp(0, target)
            : status == 'completed'
            ? null
            : 0,
      );
      days.putIfAbsent(day, ActivityTotals.new).add(item);
      years.add(day.year);
      final age = today.difference(day).inDays;
      if (age < 90) recent.putIfAbsent(day, () => []).add(item);
      if (age < 7) week.add(item);
    }
    years.add(today.year);
    final wins = days.keys.where((d) => days[d]!.done > 0).toList()..sort();
    DateTime? previous;
    var run = 0;
    for (final day in wins) {
      run = previous != null && day.difference(previous).inDays == 1
          ? run + 1
          : 1;
      if (run > best) best = run;
      previous = day;
    }
    // One completion qualifies the day. Allow yesterday's run to continue
    // until today's first outcome, but never keep a missed-only day glowing.
    if (previous == today ||
        (previous != null &&
            today.difference(previous).inDays == 1 &&
            !days.containsKey(today))) {
      current = run;
    }
  }
  final DateTime today;
  final days = <DateTime, ActivityTotals>{};
  final years = <int>{};
  final recent = <DateTime, List<RecordedActivity>>{};
  final week = ActivityTotals();
  int current = 0, best = 0;
}

class ActivityPeriod {
  ActivityPeriod(ActivityReport report, this.length, String? filter) {
    start = report.today.subtract(Duration(days: length - 1));
    for (var i = 0; i < length; i++) {
      final date = start.add(Duration(days: i));
      final day = ActivityTotals();
      daily.add(day);
      for (final item in report.recent[date] ?? const <RecordedActivity>[]) {
        categories.putIfAbsent(item.category, ActivityTotals.new).add(item);
        if (filter == null || filter == item.category) {
          day.add(item);
          selected.add(item);
        }
      }
    }
  }
  final int length;
  late final DateTime start;
  final daily = <ActivityTotals>[];
  final selected = ActivityTotals();
  final categories = <String, ActivityTotals>{};
}
