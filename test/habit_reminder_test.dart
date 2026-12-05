import 'package:flutter_test/flutter_test.dart';

import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/habits/data/habit_store.dart';
import 'package:hds/features/reminder/domain/habit_reminder_planner.dart';

void main() {
  late HabitStore store;
  late HabitReminderPlanner planner;

  final now = DateTime(2026, 12, 5, 7);
  final date = DateTime(2026, 12, 5);

  setUp(() {
    store = HabitStore();
    store.habitsByDate.clear();

    planner = HabitReminderPlanner();

    store.addHabit(
      title: 'Study Flutter',
      category: 'Learning',
      duration: 30,
      startHour: 8,
      startMinute: 0,
      date: date,
    );
  });

  tearDown(() {
    store.dispose();
  });

  String habitId() => store.habitsForDate(date).single['id'].toString();

  List<HabitReminderPlan> plans([
    Map<String, AccountabilityStatus> statuses = const {},
  ]) {
    return planner.build(store: store, statuses: statuses, now: now);
  }

  test('Scheduled habit receives a reminder', () {
    expect(plans(), hasLength(1));

    expect(plans().single.scheduledAt, DateTime(2026, 12, 5, 8));
  });

  test('Completed habit receives no reminder', () {
    expect(plans({habitId(): AccountabilityStatus.completed}), isEmpty);
  });

  test('Skipped habit receives no reminder', () {
    expect(plans({habitId(): AccountabilityStatus.skipped}), isEmpty);
  });

  test('In-progress habit receives no reminder', () {
    expect(plans({habitId(): AccountabilityStatus.inProgress}), isEmpty);
  });

  test('Disabled reminder receives no notification', () {
    store.setHabitReminderEnabled(habitId(), date, false);

    expect(plans(), isEmpty);
  });

  test('Rescheduling updates notification time', () {
    final id = habitId();

    expect(
      store.applyAccountabilityProjection(id, date, startMinutes: 9 * 60),
      isTrue,
    );

    expect(
      plans({id: AccountabilityStatus.rescheduled}).single.scheduledAt,
      DateTime(2026, 12, 5, 9),
    );
  });

  test('Archived habit is excluded from reminders', () {
    store.archiveHabit(store.habitsForDate(date).single, date);

    expect(plans(), isEmpty);
  });

  test('Reminder preference survives snapshot restoration', () {
    store.setHabitReminderEnabled(habitId(), date, false);

    final snapshot = store.exportPersistenceSnapshot();

    final restored = HabitStore();
    restored.restorePersistenceSnapshot(snapshot);

    expect(
      restored.reminderEnabledFor(restored.habitsForDate(date).single),
      isFalse,
    );

    restored.dispose();
  });
}
