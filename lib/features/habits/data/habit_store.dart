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

  // CREATE TRANSACTION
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

    final working = existing
        .map((habit) => Map<String, dynamic>.from(habit))
        .toList();

    for (final habit in working) {
      if (!_isValidHabit(habit)) return false;
    }

    final proposedIds = <String>{};

    for (final proposal in proposals) {
      final proposalId = proposal.habit['id']?.toString();

      if (proposalId == null ||
          proposalId.isEmpty ||
          !proposedIds.add(proposalId)) {
        return false;
      }

      final index = working.indexWhere(
        (habit) => habit['id'].toString() == proposalId,
      );

      if (index == -1) return false;

      final currentHabit = working[index];

      if (currentHabit['duration'] != proposal.duration) {
        return false;
      }

      final newStart = proposal.proposedStartMinutes;

      if (newStart < 0 ||
          newStart + proposal.duration > 1440 ||
          proposal.duration <= 0) {
        return false;
      }

      working[index]['startHour'] = newStart ~/ 60;
      working[index]['startMinute'] = newStart % 60;
    }

    if (targetTitle.trim().isEmpty ||
        targetDuration <= 0 ||
        targetStartMinutes < 0 ||
        targetStartMinutes + targetDuration > 1440) {
      return false;
    }

    if (!allowConflicts &&
        _hasOverlaps(
          workingWithTarget(
            working,
            targetDuration,
            targetStartMinutes,
          ),
        )) {
      return false;
    }

    final targetId = _generateId();

    if (working.any((habit) => habit['id'] == targetId)) {
      return false;
    }

    working.add({
      'id': targetId,
      'title': targetTitle.trim(),
      'category': targetCategory,
      'duration': targetDuration,
      'startHour': targetStartMinutes ~/ 60,
      'startMinute': targetStartMinutes % 60,
      'priority': targetPriority,
      'completed': false,
    });

    if (!allowConflicts && _hasOverlaps(working)) {
      return false;
    }

    habitsByDate[key] = working;

    notifyListeners();

    return true;
  }

  // EDIT TRANSACTION
  // Updates the existing habit using its original ID.
  // Cascade proposals and target edit are committed together.
  bool applyEditScheduleTransaction({
    required DateTime date,
    required Map<String, dynamic> targetHabit,
    required int targetStartMinutes,
    required List<ScheduleChangeProposal> proposals,
    bool allowConflicts = false,
  }) {
    final key = dateKey(date);
    final existing = habitsByDate[key];

    if (existing == null || existing.isEmpty) {
      return false;
    }

    final targetId = targetHabit['id']?.toString();

    if (targetId == null || targetId.isEmpty) {
      return false;
    }

    // Create a detached working copy.
    final working = existing
        .map((habit) => Map<String, dynamic>.from(habit))
        .toList();

    // Find original target by ID.
    final targetIndex = working.indexWhere(
      (habit) => habit['id']?.toString() == targetId,
    );

    if (targetIndex == -1) {
      return false;
    }

    // Validate all existing schedule records.
    for (final habit in working) {
      if (!_isValidHabit(habit)) {
        return false;
      }
    }

    // Validate edited target data.
    final duration = targetHabit['duration'];
    final title = targetHabit['title'];
    final category = targetHabit['category'];
    final priority = targetHabit['priority'];

    if (title is! String ||
        title.trim().isEmpty ||
        category is! String ||
        duration is! int ||
        duration <= 0 ||
        targetStartMinutes < 0 ||
        targetStartMinutes + duration > 1440) {
      return false;
    }

    // Prevent duplicate proposals and ensure they refer to
    // existing habits on the selected date.
    final proposalIds = <String>{};

    for (final proposal in proposals) {
      final proposalId = proposal.habit['id']?.toString();

      if (proposalId == null ||
          proposalId.isEmpty ||
          proposalId == targetId ||
          !proposalIds.add(proposalId)) {
        return false;
      }

      final index = working.indexWhere(
        (habit) => habit['id']?.toString() == proposalId,
      );

      if (index == -1) {
        return false;
      }

      final currentHabit = working[index];

      if (currentHabit['duration'] != proposal.duration) {
        return false;
      }

      final proposedStart = proposal.proposedStartMinutes;

      if (proposedStart < 0 ||
          proposedStart + proposal.duration > 1440 ||
          proposal.duration <= 0) {
        return false;
      }

      working[index]['startHour'] = proposedStart ~/ 60;
      working[index]['startMinute'] = proposedStart % 60;
    }

    // Replace target data in the working copy.
    final editedTarget = working[targetIndex];

    editedTarget['title'] = title.trim();
    editedTarget['category'] = category;
    editedTarget['duration'] = duration;
    editedTarget['startHour'] = targetStartMinutes ~/ 60;
    editedTarget['startMinute'] = targetStartMinutes % 60;
    editedTarget['priority'] = priority ?? 'Medium';

    // Preserve target ID and completion status.

    // Validate complete resulting schedule.
    if (!allowConflicts && _hasOverlaps(working)) {
      return false;
    }

    // Atomic commit.
    habitsByDate[key] = working;

    notifyListeners();

    return true;
  }

  // SIMULATED SCHEDULE FOR CREATE TRANSACTION
  List<Map<String, dynamic>> workingWithTarget(
    List<Map<String, dynamic>> working,
    int targetDuration,
    int targetStartMinutes,
  ) {
    final simulated = working
        .map((habit) => Map<String, dynamic>.from(habit))
        .toList();

    simulated.add({
      'id': '__transaction_target__',
      'duration': targetDuration,
      'startHour': targetStartMinutes ~/ 60,
      'startMinute': targetStartMinutes % 60,
    });

    return simulated;
  }

  // BASIC HABIT VALIDATION
  bool _isValidHabit(Map<String, dynamic> habit) {
    final duration = habit['duration'];
    final startHour = habit['startHour'];
    final startMinute = habit['startMinute'];
    final id = habit['id'];

    if (id == null ||
        duration is! int ||
        startHour is! int ||
        startMinute is! int) {
      return false;
    }

    if (duration <= 0 ||
        startHour < 0 ||
        startHour > 23 ||
        startMinute < 0 ||
        startMinute > 59) {
      return false;
    }

    final start = startHour * 60 + startMinute;

    return start + duration <= 1440;
  }

  // OVERLAP DETECTION
  bool _hasOverlaps(List<Map<String, dynamic>> habits) {
    for (var i = 0; i < habits.length; i++) {
      final habitA = habits[i];

      final startA = (habitA['startHour'] as int) * 60 +
          (habitA['startMinute'] as int);

      final endA = startA + (habitA['duration'] as int);

      for (var j = i + 1; j < habits.length; j++) {
        final habitB = habits[j];

        final startB = (habitB['startHour'] as int) * 60 +
            (habitB['startMinute'] as int);

        final endB = startB + (habitB['duration'] as int);

        // Half-open intervals.
        // 07:00-07:30 and 07:30-08:00 are valid.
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

  // EDIT HABIT (simple direct edit)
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