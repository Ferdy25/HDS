
import 'package:flutter/material.dart';

import '../../schedule/data/schedule_conflict_engine.dart';

class HabitStore extends ChangeNotifier {
  HabitStore() {
    habitsByDate = {
      '2026-11-21': [
        {
          'id': 'seed-20261121-1',
          'title': 'Read 10 Pages',
          'category': 'Personal Growth',
          'duration': 20,
          'startHour': 7,
          'startMinute': 10,
          'priority': 'Medium',
          'completed': false,
        },
        {
          'id': 'seed-20261121-2',
          'title': 'Workout',
          'category': 'Health',
          'duration': 30,
          'startHour': 7,
          'startMinute': 30,
          'priority': 'High',
          'completed': false,
        },
        {
          'id': 'seed-20261121-3',
          'title': 'Learn Flutter',
          'category': 'Learning',
          'duration': 45,
          'startHour': 8,
          'startMinute': 0,
          'priority': 'Medium',
          'completed': false,
        },
      ],
      '2026-11-22': [
        {
          'id': 'seed-20261122-1',
          'title': 'Morning Walk',
          'category': 'Health',
          'duration': 30,
          'startHour': 6,
          'startMinute': 30,
          'priority': 'High',
          'completed': false,
        },
        {
          'id': 'seed-20261122-2',
          'title': 'Read a Book',
          'category': 'Personal Growth',
          'duration': 25,
          'startHour': 7,
          'startMinute': 0,
          'priority': 'Low',
          'completed': false,
        },
      ],
    };
  }

  late Map<String, List<Map<String, dynamic>>> habitsByDate;

  final List<Map<String, dynamic>> archivedHabits = [];

  static int _idCounter = 0;

  String _generateId() {
    _idCounter++;

    return 'habit-${DateTime.now().microsecondsSinceEpoch}-$_idCounter';
  }

  String dateKey(DateTime date) {
    return '${date.year}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  List<Map<String, dynamic>> habitsForDate(DateTime date) {
    return habitsByDate[dateKey(date)] ?? [];
  }

  // CREATE HABIT
  void addHabit({
    required String title,
    required String category,
    required int duration,
    required int startHour,
    required int startMinute,
    required DateTime date,
    String priority = 'Medium',
  }) {
    final key = dateKey(date);

    habitsByDate.putIfAbsent(key, () => []);

    habitsByDate[key]!.add({
      'id': _generateId(),
      'title': title,
      'category': category,
      'duration': duration,
      'startHour': startHour,
      'startMinute': startMinute,
      'priority': priority,
      'completed': false,
    });

    notifyListeners();
  }

  // TRANSACTIONAL SCHEDULE UPDATE
  bool applyScheduleTransaction({
    required DateTime date,
    required String targetTitle,
    required String targetCategory,
    required int targetDuration,
    required int targetStartMinutes,
    required String targetPriority,
    required List<ScheduleChangeProposal> proposals,
    bool allowConflicts = false,
  }) {
    final key = dateKey(date);

    final existing = habitsByDate[key] ?? [];

    // Build a detached working copy.
    final working = existing
        .map((habit) => Map<String, dynamic>.from(habit))
        .toList();

    // Apply proposals to the working copy only.
    for (final proposal in proposals) {
      final proposalId = proposal.habit['id']?.toString();

      if (proposalId == null || proposalId.isEmpty) {
        return false;
      }

      final index = working.indexWhere(
        (habit) => habit['id'].toString() == proposalId,
      );

      // Proposal must refer to an existing habit
      // belonging to the selected date.
      if (index == -1) {
        return false;
      }

      final newStart = proposal.proposedStartMinutes;

      if (newStart < 0 ||
          newStart + proposal.duration > 1440) {
        return false;
      }

      working[index]['startHour'] = newStart ~/ 60;
      working[index]['startMinute'] = newStart % 60;
    }

    if (targetStartMinutes < 0 ||
        targetStartMinutes + targetDuration > 1440 ||
        targetDuration <= 0) {
      return false;
    }

    // Add the new habit to the working schedule.
    working.add({
      'id': _generateId(),
      'title': targetTitle,
      'category': targetCategory,
      'duration': targetDuration,
      'startHour': targetStartMinutes ~/ 60,
      'startMinute': targetStartMinutes % 60,
      'priority': targetPriority,
      'completed': false,
    });

    // Validate the entire resulting schedule.
    if (!allowConflicts && !_hasOverlaps(working)) {
      // No conflicts found.
    } else if (!allowConflicts && _hasOverlaps(working)) {
      return false;
    }

    // Commit only after all validation has passed.
    habitsByDate[key] = working;

    notifyListeners();

    return true;
  }

  bool _hasOverlaps(List<Map<String, dynamic>> habits) {
    for (var i = 0; i < habits.length; i++) {
      final habitA = habits[i];

      final startA =
          (habitA['startHour'] as int) * 60 +
          (habitA['startMinute'] as int);

      final endA = startA + (habitA['duration'] as int);

      for (var j = i + 1; j < habits.length; j++) {
        final habitB = habits[j];

        final startB =
            (habitB['startHour'] as int) * 60 +
            (habitB['startMinute'] as int);

        final endB = startB + (habitB['duration'] as int);

        if (startA < endB && startB < endA) {
          return true;
        }
      }
    }

    return false;
  }

  // COMPLETE / UNCOMPLETE HABIT
  void toggleCompleted(Map<String, dynamic> habit) {
    habit['completed'] = !(habit['completed'] as bool);
    notifyListeners();
  }

  // EDIT HABIT
  void updateHabit(
    Map<String, dynamic> habit, {
    required String title,
    required String category,
    required int duration,
    required int startHour,
    required int startMinute,
    String priority = 'Medium',
  }) {
    habit['title'] = title;
    habit['category'] = category;
    habit['duration'] = duration;
    habit['startHour'] = startHour;
    habit['startMinute'] = startMinute;
    habit['priority'] = priority;

    notifyListeners();
  }

  // ARCHIVE HABIT
  void archiveHabit(
    Map<String, dynamic> habit,
    DateTime date,
  ) {
    final key = dateKey(date);

    habitsByDate[key]?.remove(habit);

    archivedHabits.add({
      ...habit,
      'archiveDateKey': key,
    });

    notifyListeners();
  }

  // RESTORE HABIT
  void restoreHabit(Map<String, dynamic> habit) {
    archivedHabits.remove(habit);

    final key = habit['archiveDateKey'] as String;

    final restoredHabit = Map<String, dynamic>.from(habit)
      ..remove('archiveDateKey');

    habitsByDate.putIfAbsent(key, () => []);
    habitsByDate[key]!.add(restoredHabit);

    notifyListeners();
  }

  // DELETE HABIT
  void deleteHabit(
    Map<String, dynamic> habit, {
    bool isArchived = false,
    DateTime? date,
  }) {
    if (isArchived) {
      archivedHabits.remove(habit);
    } else if (date != null) {
      habitsByDate[dateKey(date)]?.remove(habit);
    }

    notifyListeners();
  }
}

final habitStore = HabitStore();
