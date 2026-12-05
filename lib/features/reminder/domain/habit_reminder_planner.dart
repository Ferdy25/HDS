import '../../accountability/domain/accountability.dart';
import '../../habits/data/habit_store.dart';

class HabitReminderPlan {
  final String occurrenceId;
  final String title;
  final DateTime scheduledAt;

  const HabitReminderPlan({
    required this.occurrenceId,
    required this.title,
    required this.scheduledAt,
  });
}

class HabitReminderPlanner {
  static const int horizonDays = 30;
  static const int maxPending = 400;

  List<HabitReminderPlan> build({
    required HabitStore store,
    required Map<String, AccountabilityStatus> statuses,
    required DateTime now,
  }) {
    final today = DateTime(now.year, now.month, now.day);

    final dates = <DateTime>{
      for (var i = 0; i < horizonDays; i++)
        DateTime(today.year, today.month, today.day + i),
    };

    // Include one-time habits outside the recurring horizon.
    for (final entry in store.habitsByDate.entries) {
      final date = DateTime.tryParse(entry.key);

      if (date == null || date.isBefore(today)) continue;

      if (entry.value.any((h) => h['isOccurrence'] != true)) {
        dates.add(DateTime(date.year, date.month, date.day));
      }
    }

    final activeMasters = store.recurringHabits
        .map((h) => h['id']?.toString())
        .toSet();

    final plans = <String, HabitReminderPlan>{};

    for (final date in dates) {
      for (final habit in store.habitsForDate(date)) {
        final id = habit['id']?.toString();

        if (id == null || id.isEmpty) continue;

        if (habit['isOccurrence'] == true &&
            !activeMasters.contains(habit['masterId']?.toString())) {
          continue;
        }

        if (!store.reminderEnabledFor(habit)) continue;

        final status =
            statuses[id] ??
            (habit['completed'] == true
                ? AccountabilityStatus.completed
                : AccountabilityStatus.scheduled);

        if (!AccountabilityPolicy.isPending(status)) continue;

        final target = AccountabilityTarget.fromHabit(habit, date);

        final start = target.startAt;
        final end = target.endAt;

        if (start == null || end == null) continue;

        // Retain pending alarms during the scheduled habit window.
        if (!end.isAfter(now)) continue;

        plans[id] = HabitReminderPlan(
          occurrenceId: id,
          title: habit['title']?.toString() ?? 'Habit',
          scheduledAt: start,
        );
      }
    }

    final sorted = plans.values.toList()
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

    return sorted.take(maxPending).toList();
  }
}
