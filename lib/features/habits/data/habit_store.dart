import 'dart:convert';

import '../domain/habit_execution_policy.dart';

import 'dart:math';

import 'package:flutter/material.dart';

import '../../schedule/data/schedule_conflict_engine.dart';
import '../domain/habit_execution_scope.dart';

class HabitStore extends ChangeNotifier {
  HabitStore({bool seed = true}) {
    habitsByDate = seed
        ? {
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
          }
        : {};
  }

  // =========================================================
  // DATA
  // =========================================================

  late Map<String, List<Map<String, dynamic>>> habitsByDate;

  /// Master definitions for recurring habits.
  final List<Map<String, dynamic>> recurringHabits = [];

  /// Archived legacy/date-based habits.
  final List<Map<String, dynamic>> archivedHabits = [];

  /// Archived recurring series.
  final List<Map<String, dynamic>> archivedRecurringHabits = [];

  /// Archived individual occurrences.
  final List<Map<String, dynamic>> archivedOccurrences = [];

  /// Completion state for recurring occurrences.
  final Map<String, bool> _completionOverrides = {};

  /// Schedule changes for individual occurrences.
  final Map<String, Map<String, dynamic>> _scheduleOverrides = {};

  /// Lifecycle exceptions.
  ///
  /// archived = archived occurrence
  /// deleted = deleted occurrence
  final Map<String, String> _occurrenceExceptions = {};

  static final _idRandom = Random.secure();

  // =========================================================
  // ID & DATE HELPERS
  // =========================================================

  String _generateId() {
    final suffix = List.generate(
      16,
      (_) => _idRandom.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'habit-$suffix';
  }

  String dateKey(DateTime date) {
    return '${date.year}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  DateTime _dateOnly(DateTime date) {
    return DateTime(date.year, date.month, date.day);
  }

  DateTime _parseDate(String key) {
    final parsed = DateTime.tryParse(key.trim());

    if (parsed != null) {
      return DateTime(parsed.year, parsed.month, parsed.day);
    }

    final parts = key.split('-');

    if (parts.length != 3) {
      throw FormatException('Invalid date format: $key');
    }

    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  String _occurrenceId(String habitId, DateTime date) {
    return '${habitId}__${dateKey(date)}';
  }

  // =========================================================
  // RECURRENCE ENGINE
  // =========================================================

  bool _occursOnDate(Map<String, dynamic> habit, DateTime date) {
    final startDateString = habit['startDate'];

    // Legacy Daily masters are treated as Custom with all weekdays.
    final startDate = startDateString is String && startDateString.isNotEmpty
        ? _parseDate(startDateString)
        : _dateOnly(
            DateTime.tryParse(habit["createdAt"]?.toString() ?? "")
                    ?.toLocal() ??
                DateTime.now(),
          );
    final normalizedDate = _dateOnly(date);

    if (normalizedDate.isBefore(startDate)) {
      return false;
    }

    final endDateString = habit['endDate'];

    if (endDateString is String && endDateString.isNotEmpty) {
      final endDate = _parseDate(endDateString);

      if (normalizedDate.isAfter(endDate)) {
        return false;
      }
    }

    final repeat = habit['repeat'] ?? 'Once';

    if (repeat == 'Once') {
      return dateKey(startDate) == dateKey(normalizedDate);
    }

    if (repeat == 'Daily') {
      // Legacy compatibility: Daily means all seven weekdays.
      return true;
    }

    if (repeat == 'Custom') {
      final weekdays = habit['weekdays'];

      if (weekdays is List) {
        return weekdays.contains(normalizedDate.weekday);
      }
    }

    return false;
  }

  /// Materializes recurring occurrences for the requested date.
  List<Map<String, dynamic>> habitsForDate(DateTime date) {
    final key = dateKey(date);

    habitsByDate.putIfAbsent(key, () => []);

    final currentHabits = habitsByDate[key]!;

    for (final master in recurringHabits) {
      if (!_occursOnDate(master, date)) {
        continue;
      }

      final masterId = master['id']?.toString();

      if (masterId == null) {
        continue;
      }

      final occurrenceId = _occurrenceId(masterId, date);

      // Archived/deleted occurrence must not be recreated.
      if (_occurrenceExceptions.containsKey(occurrenceId)) {
        continue;
      }

      final exists = currentHabits.any(
        (habit) => habit['id']?.toString() == occurrenceId,
      );

      if (exists) {
        continue;
      }

      final override = _scheduleOverrides[occurrenceId];

      final occurrence = Map<String, dynamic>.from(master);

      occurrence['id'] = occurrenceId;
      occurrence['masterId'] = masterId;
      occurrence['occurrenceDate'] = key;
      occurrence['isOccurrence'] = true;
      occurrence['completed'] = _completionOverrides[occurrenceId] ?? false;

      if (override != null) {
        occurrence.addAll(override);
      }

      currentHabits.add(occurrence);
    }

    for (final h in currentHabits) {
      if (h['priority'] != 'High') h['priority'] = 'Low';
    }
    return currentHabits;
  }

  // =========================================================
  // CREATE HABIT
  // =========================================================

  void addHabit({
    required String title,
    required String category,
    required int duration,
    required int startHour,
    required int startMinute,
    required DateTime date,
    String priority = 'Low',
    String repeat = 'Once',
    DateTime? startDate,
    DateTime? endDate,
    List<int> weekdays = const [],
    String scheduleMode = 'Duration',
    int? endHour,
    int? endMinute,
  }) {
    final effectiveStartDate = _dateOnly(startDate ?? date);

    final habit = {
      'id': _generateId(),
      'title': title.trim(),
      'category': category,
      'duration': duration,
      'startHour': startHour,
      'startMinute': startMinute,
      'priority': priority,
      'completed': false,
      'repeat': repeat,
      'startDate': (repeat == 'Custom' && startDate == null)
          ? null
          : dateKey(effectiveStartDate),
      'endDate': endDate == null ? null : dateKey(_dateOnly(endDate)),
      'weekdays': List<int>.from(weekdays),
      'scheduleMode': scheduleMode,
      'endHour': endHour,
      'endMinute': endMinute,
      'status': 'active',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };

    if (!_isValidHabit(habit)) {
      return;
    }

    if (repeat == 'Custom' || repeat == 'Daily') {
      recurringHabits.add(habit);

      habitsForDate(date);

      notifyListeners();
      return;
    }

    final key = dateKey(effectiveStartDate);

    habitsByDate.putIfAbsent(key, () => []);

    habitsByDate[key]!.add(habit);

    notifyListeners();
  }

  // =========================================================
  // CREATE TRANSACTION
  // =========================================================

  bool applyScheduleTransaction({
    required DateTime date,
    required String targetTitle,
    String? targetDescription,
    required String targetCategory,
    required int targetDuration,
    required int targetStartMinutes,
    required String targetPriority,
    Map<String, dynamic> executionSettings = const {},
    required List<ScheduleChangeProposal> proposals,
    bool allowConflicts = false,
    String repeat = 'Once',
    DateTime? startDate,
    DateTime? endDate,
    List<int> weekdays = const [],
    String scheduleMode = 'Duration',
    int? endHour,
    int? endMinute,
  }) {
    final key = dateKey(date);

    final existing = habitsForDate(date);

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
        (habit) => habit['id']?.toString() == proposalId,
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
          workingWithTarget(working, targetDuration, targetStartMinutes),
        )) {
      return false;
    }

    final targetId = _generateId();

    if (working.any((habit) => habit['id'] == targetId)) {
      return false;
    }

    final effectiveStartDate = _dateOnly(startDate ?? date);

    final targetHabit = {
      'id': targetId,
      'title': targetTitle.trim(),
      if (targetDescription != null) 'description': targetDescription.trim(),
      'category': targetCategory,
      'duration': targetDuration,
      'startHour': targetStartMinutes ~/ 60,
      'startMinute': targetStartMinutes % 60,
      'priority': targetPriority == 'High' ? 'High' : 'Low',
      ...executionSettings,
      'completed': false,
      'repeat': repeat,
      'startDate': (repeat == 'Custom' && startDate == null)
          ? null
          : dateKey(effectiveStartDate),
      'endDate': endDate == null ? null : dateKey(_dateOnly(endDate)),
      'weekdays': List<int>.from(weekdays),
      'scheduleMode': scheduleMode,
      'endHour': endHour,
      'endMinute': endMinute,
      'status': 'active',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };

    if (!_isValidHabit(targetHabit)) {
      return false;
    }

    if (!allowConflicts && _hasOverlaps(working)) {
      return false;
    }

    // Persist proposal changes for existing occurrences.
    for (final habit in working) {
      final id = habit['id']?.toString();

      if (id == null) continue;

      if (habit['isOccurrence'] == true) {
        _scheduleOverrides[id] = {
          if (_scheduleOverrides[id]?.containsKey('description') == true)
            'description': _scheduleOverrides[id]!['description'],
          'startHour': habit['startHour'],
          'startMinute': habit['startMinute'],
        };
      }
    }

    if (repeat == 'Custom' || repeat == 'Daily') {
      recurringHabits.add(targetHabit);

      final occurrenceId = _occurrenceId(targetId, date);

      final occurrence = Map<String, dynamic>.from(targetHabit);

      occurrence['id'] = occurrenceId;
      occurrence['masterId'] = targetId;
      occurrence['occurrenceDate'] = key;
      occurrence['isOccurrence'] = true;

      habitsByDate[key] = working;

      if (_occursOnDate(targetHabit, date)) {
        habitsByDate[key]!.add(occurrence);
      }
    } else {
      working.add(targetHabit);
      habitsByDate[key] = working;
    }

    notifyListeners();

    return true;
  }

  // =========================================================
  // EDIT TRANSACTION
  // =========================================================

  bool applyEditScheduleTransaction({
    required DateTime date,
    required Map<String, dynamic> targetHabit,
    required int targetStartMinutes,
    required List<ScheduleChangeProposal> proposals,
    bool allowConflicts = false,
  }) {
    final key = dateKey(date);

    final existing = habitsForDate(date);

    if (existing.isEmpty) {
      return false;
    }

    final targetId = targetHabit['id']?.toString();

    if (targetId == null || targetId.isEmpty) {
      return false;
    }

    final working = existing
        .map((habit) => Map<String, dynamic>.from(habit))
        .toList();

    final targetIndex = working.indexWhere(
      (habit) => habit['id']?.toString() == targetId,
    );

    if (targetIndex == -1) {
      return false;
    }

    for (final habit in working) {
      if (!_isValidHabit(habit)) {
        return false;
      }
    }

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

    final editedTarget = working[targetIndex];

    editedTarget['title'] = title.trim();
    if (targetHabit.containsKey('description')) {
      editedTarget['description'] = targetHabit['description'];
    }
    editedTarget['category'] = category;
    editedTarget['duration'] = duration;
    editedTarget['startHour'] = targetStartMinutes ~/ 60;
    editedTarget['startMinute'] = targetStartMinutes % 60;
    editedTarget['priority'] = priority == 'High' ? 'High' : 'Low';

    for (final field in [
      'repeat',
      'startDate',
      'endDate',
      'weekdays',
      'scheduleMode',
      'endHour',
      'endMinute',
      'reminderEnabled',
      'focusEnabled',
      'appLockEnabled',
      'antiInterventionEnabled',
      ...HabitExecutionScope.keys.values,
    ]) {
      if (targetHabit.containsKey(field)) {
        editedTarget[field] = targetHabit[field];
      }
    }

    if (!allowConflicts && _hasOverlaps(working)) {
      return false;
    }

    // Persist cascade schedule changes for occurrences.
    for (final habit in working) {
      final id = habit['id']?.toString();

      if (id == null) continue;

      if (habit['isOccurrence'] == true && id != targetId) {
        _scheduleOverrides[id] = {
          if (_scheduleOverrides[id]?.containsKey('description') == true)
            'description': _scheduleOverrides[id]!['description'],
          'startHour': habit['startHour'],
          'startMinute': habit['startMinute'],
        };
      }
    }

    if (editedTarget['isOccurrence'] == true) {
      _scheduleOverrides[targetId] = {
        'title': editedTarget['title'],
        if (editedTarget.containsKey('description')) 'description': editedTarget['description'],
        'category': editedTarget['category'],
        'duration': editedTarget['duration'],
        'startHour': editedTarget['startHour'],
        'startMinute': editedTarget['startMinute'],
        'priority': editedTarget['priority'],
        for (final key in [
          'reminderEnabled',
          'focusEnabled',
          'appLockEnabled',
          'antiInterventionEnabled',
          ...HabitExecutionScope.keys.values,
        ])
          if (editedTarget.containsKey(key)) key: editedTarget[key],
      };
    }

    habitsByDate[key] = working;

    notifyListeners();

    return true;
  }

  // =========================================================
  // SCHEDULE SIMULATION
  // =========================================================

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

  // =========================================================
  // VALIDATION
  // =========================================================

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

    if (start + duration > 1440) {
      return false;
    }

    final repeat = habit['repeat'] ?? 'Once';

    if (!['Once', 'Custom', 'Daily'].contains(repeat)) {
      return false;
    }

    if (repeat == 'Custom') {
      final weekdays = habit['weekdays'];

      if (weekdays is! List ||
          weekdays.isEmpty ||
          weekdays.any((day) => day is! int || day < 1 || day > 7)) {
        return false;
      }
    }

    final startDateString = habit['startDate'];
    final endDateString = habit['endDate'];

    if (startDateString is String &&
        endDateString is String &&
        endDateString.isNotEmpty) {
      final startDate = _parseDate(startDateString);
      final endDate = _parseDate(endDateString);

      if (endDate.isBefore(startDate)) {
        return false;
      }
    }

    return true;
  }

  // =========================================================
  // OVERLAP DETECTION
  // =========================================================

  bool _hasOverlaps(List<Map<String, dynamic>> habits) {
    for (var i = 0; i < habits.length; i++) {
      final habitA = habits[i];

      final startA =
          (habitA['startHour'] as int) * 60 + (habitA['startMinute'] as int);

      final endA = startA + (habitA['duration'] as int);

      for (var j = i + 1; j < habits.length; j++) {
        final habitB = habits[j];

        final startB =
            (habitB['startHour'] as int) * 60 + (habitB['startMinute'] as int);

        final endB = startB + (habitB['duration'] as int);

        if (startA < endB && startB < endA) {
          return true;
        }
      }
    }

    return false;
  }

  // =========================================================
  // COMPLETION
  // =========================================================

  bool applyAccountabilityProjection(
    String occurrenceId,
    DateTime date, {
    bool? completed,
    int? startMinutes,
  }) {
    final day = habitsForDate(date);
    final index = day.indexWhere(
      (habit) => habit['id']?.toString() == occurrenceId,
    );

    if (index == -1) return false;

    final habit = day[index];

    if (habit['isOccurrence'] == true &&
        !recurringHabits.any((master) => master['id'] == habit['masterId'])) {
      return false;
    }

    if (startMinutes != null) {
      final duration = habit['duration'] as int;
      final end = startMinutes + duration;

      if (startMinutes < 0 || end > 1440) return false;

      for (final other in day) {
        if (other['id'] == habit['id']) continue;

        final otherStart =
            (other['startHour'] as int) * 60 + (other['startMinute'] as int);

        final otherEnd = otherStart + (other['duration'] as int);

        if (startMinutes < otherEnd && otherStart < end) {
          return false;
        }
      }

      final changes = <String, dynamic>{
        'startHour': startMinutes ~/ 60,
        'startMinute': startMinutes % 60,
        'endHour': (end ~/ 60) % 24,
        'endMinute': end % 60,
        'updatedAt': DateTime.now().toIso8601String(),
      };

      habit.addAll(changes);

      if (habit['isOccurrence'] == true) {
        _scheduleOverrides[occurrenceId] = {
          ...?_scheduleOverrides[occurrenceId],
          ...changes,
        };
      }
    }

    if (completed != null) {
      habit['completed'] = completed;

      if (habit['isOccurrence'] == true) {
        _completionOverrides[occurrenceId] = completed;
      }
    }

    notifyListeners();
    return true;
  }

  bool reminderEnabledFor(Map<String, dynamic> habit) {
    if (habit['isOccurrence'] == true) {
      final masterId = habit['masterId']?.toString();

      for (final master in recurringHabits) {
        if (master['id']?.toString() == masterId) {
          return master['priority'] == 'High' ||
              master['reminderEnabled'] != false;
        }
      }

      return false;
    }

    return habit['priority'] == 'High' || habit['reminderEnabled'] != false;
  }

  bool setHabitReminderEnabled(
    String occurrenceId,
    DateTime date,
    bool enabled,
  ) {
    final day = habitsForDate(date);

    final index = day.indexWhere((h) => h['id']?.toString() == occurrenceId);

    if (index == -1) return false;

    final habit = day[index];
    if (habit['priority'] == 'High' && !enabled) return false;

    if (habit['isOccurrence'] == true) {
      final masterId = habit['masterId']?.toString();

      final masterIndex = recurringHabits.indexWhere(
        (h) => h['id']?.toString() == masterId,
      );

      if (masterIndex == -1) return false;

      recurringHabits[masterIndex]['reminderEnabled'] = enabled;

      for (final habits in habitsByDate.values) {
        for (final item in habits) {
          if (item['masterId']?.toString() == masterId) {
            item['reminderEnabled'] = enabled;
          }
        }
      }
    } else {
      habit['reminderEnabled'] = enabled;
    }

    notifyListeners();
    return true;
  }

  bool focusEnabledFor(Map<String, dynamic> habit) {
    if (habit['isOccurrence'] == true) {
      final masterId = habit['masterId']?.toString();

      for (final master in recurringHabits) {
        if (master['id']?.toString() == masterId) {
          return true;
        }
      }

      return false;
    }

    return true;
  }

  bool setHabitFocusEnabled(String occurrenceId, DateTime date, bool enabled) {
    final day = habitsForDate(date);

    final index = day.indexWhere((h) => h['id']?.toString() == occurrenceId);

    if (index == -1) return false;

    final habit = day[index];
    if (!enabled) return false;

    if (habit['isOccurrence'] == true) {
      final masterId = habit['masterId']?.toString();

      final masterIndex = recurringHabits.indexWhere(
        (h) => h['id']?.toString() == masterId,
      );

      if (masterIndex == -1) return false;

      recurringHabits[masterIndex]['focusEnabled'] = enabled;

      for (final habits in habitsByDate.values) {
        for (final item in habits) {
          if (item['masterId']?.toString() == masterId) {
            item['focusEnabled'] = enabled;
          }
        }
      }
    } else {
      habit['focusEnabled'] = enabled;
    }

    notifyListeners();
    return true;
  }

  bool appLockEnabledFor(Map<String, dynamic> habit) {
    if (habit['isOccurrence'] == true) {
      final masterId = habit['masterId']?.toString();

      for (final master in recurringHabits) {
        if (master['id']?.toString() == masterId) {
          return master['priority'] == 'High' ||
              master['appLockEnabled'] == true;
        }
      }

      return false;
    }

    return habit['priority'] == 'High' || habit['appLockEnabled'] == true;
  }

  bool setHabitAppLockEnabled(
    String occurrenceId,
    DateTime date,
    bool enabled,
  ) {
    final day = habitsForDate(date);

    final index = day.indexWhere((h) => h['id']?.toString() == occurrenceId);

    if (index == -1) return false;

    final habit = day[index];
    if (habit['priority'] == 'High' && !enabled) return false;

    if (habit['isOccurrence'] == true) {
      final masterId = habit['masterId']?.toString();

      final masterIndex = recurringHabits.indexWhere(
        (h) => h['id']?.toString() == masterId,
      );

      if (masterIndex == -1) return false;

      recurringHabits[masterIndex]['appLockEnabled'] = enabled;

      for (final habits in habitsByDate.values) {
        for (final item in habits) {
          if (item['masterId']?.toString() == masterId) {
            item['appLockEnabled'] = enabled;
          }
        }
      }
    } else {
      habit['appLockEnabled'] = enabled;
    }

    notifyListeners();
    return true;
  }

  Map<String, dynamic> executionSettingsFor(Map<String, dynamic> habit) {
    final source = <String, dynamic>{};
    if (habit['isOccurrence'] == true) {
      for (final master in recurringHabits) {
        if (master['id'] == habit['masterId']) {
          source.addAll(master);
          break;
        }
      }
    }
    source.addAll(habit);
    return HabitExecutionPolicy.effective(
      source,
      source['priority']?.toString() ?? 'Low',
    );
  }

  bool setExecutionSettings(
    String id,
    DateTime date,
    Map<String, dynamic> values,
  ) {
    final day = habitsForDate(date);
    final index = day.indexWhere((h) => h['id']?.toString() == id);
    if (index < 0) return false;
    final habit = day[index];
    if (habit['priority'] == 'High') return false;
    final clean = <String, dynamic>{
      for (final key in [
        'reminderEnabled',
        'focusEnabled',
        'appLockEnabled',
        'antiInterventionEnabled',
      ])
        if (values.containsKey(key)) key: values[key] == true,
      for (final entry in HabitExecutionScope.keys.entries)
        if (values.containsKey(entry.value))
          entry.value: HabitExecutionScope.read(values, entry.key),
    };
    if (habit['isOccurrence'] == true) {
      final masterId = habit['masterId'];
      final masterIndex = recurringHabits.indexWhere(
        (h) => h['id'] == masterId,
      );
      if (masterIndex < 0) return false;
      recurringHabits[masterIndex].addAll(clean);
      for (final list in habitsByDate.values) {
        for (final h in list) {
          if (h['masterId'] == masterId) h.addAll(clean);
        }
      }
      for (final e in _scheduleOverrides.entries) {
        if (e.key.startsWith('${masterId}__')) {
          for (final key in clean.keys) {
            e.value.remove(key);
          }
        }
      }
    } else {
      habit.addAll(clean);
    }
    notifyListeners();
    return true;
  }

  void toggleCompleted(Map<String, dynamic> habit) {
    final id = habit['id']?.toString();

    if (id == null) return;

    final current = habit['completed'] == true;
    final next = !current;

    habit['completed'] = next;

    if (habit['isOccurrence'] == true) {
      _completionOverrides[id] = next;
    }

    notifyListeners();
  }

  // =========================================================
  // DIRECT EDIT
  // =========================================================

  void updateHabit(
    Map<String, dynamic> habit, {
    required String title,
    required String category,
    required int duration,
    required int startHour,
    required int startMinute,
    String priority = 'Low',
  }) {
    habit['title'] = title;
    habit['category'] = category;
    habit['duration'] = duration;
    habit['startHour'] = startHour;
    habit['startMinute'] = startMinute;
    habit['priority'] = priority;

    if (habit['isOccurrence'] == true) {
      final id = habit['id']?.toString();

      if (id != null) {
        _scheduleOverrides[id] = {
          if (_scheduleOverrides[id]?.containsKey('description') == true)
            'description': _scheduleOverrides[id]!['description'],
          'title': title,
          'category': category,
          'duration': duration,
          'startHour': startHour,
          'startMinute': startMinute,
          'priority': priority,
        };
      }
    }

    notifyListeners();
  }

  // =========================================================
  // OCCURRENCE ARCHIVE
  // =========================================================

  void archiveOccurrence(Map<String, dynamic> habit, DateTime date) {
    final id = habit['id']?.toString();

    if (id == null || id.isEmpty) return;

    final key = dateKey(date);

    habitsByDate[key]?.removeWhere((item) => item['id']?.toString() == id);

    _occurrenceExceptions[id] = 'archived';

    archivedOccurrences.removeWhere((item) => item['id']?.toString() == id);

    archivedOccurrences.add({
      ...Map<String, dynamic>.from(habit),
      'archiveDateKey': key,
      'archiveType': 'occurrence',
      'archivedAt': DateTime.now().toIso8601String(),
    });

    notifyListeners();
  }

  void archiveOccurrences(List<Map<String, dynamic>> occurrences) {
    for (final habit in occurrences) {
      final dateString = habit['occurrenceDate']?.toString();

      if (dateString == null) continue;

      archiveOccurrence(habit, _parseDate(dateString));
    }
  }

  // =========================================================
  // OCCURRENCE DELETE
  // =========================================================

  void deleteOccurrence(Map<String, dynamic> habit, DateTime date) {
    final id = habit['id']?.toString();

    if (id == null || id.isEmpty) return;

    final key = dateKey(date);

    habitsByDate[key]?.removeWhere((item) => item['id']?.toString() == id);

    archivedOccurrences.removeWhere((item) => item['id']?.toString() == id);

    _occurrenceExceptions[id] = 'deleted';

    notifyListeners();
  }

  void deleteOccurrences(List<Map<String, dynamic>> occurrences) {
    for (final habit in occurrences) {
      final dateString = habit['occurrenceDate']?.toString();

      if (dateString == null) continue;

      deleteOccurrence(habit, _parseDate(dateString));
    }
  }

  // =========================================================
  // OCCURRENCE RESTORE
  // =========================================================

  void restoreOccurrence(Map<String, dynamic> archivedHabit) {
    final id = archivedHabit['id']?.toString();
    final key = archivedHabit['archiveDateKey']?.toString();

    if (id == null || key == null) return;

    archivedOccurrences.removeWhere((item) => item['id']?.toString() == id);

    _occurrenceExceptions.remove(id);

    final restoredHabit = Map<String, dynamic>.from(archivedHabit)
      ..remove('archiveDateKey')
      ..remove('archiveType')
      ..remove('archivedAt');

    habitsByDate.putIfAbsent(key, () => []);

    final exists = habitsByDate[key]!.any(
      (item) => item['id']?.toString() == id,
    );

    if (!exists) {
      habitsByDate[key]!.add(restoredHabit);
    }

    notifyListeners();
  }

  // =========================================================
  // RECURRING SERIES ARCHIVE
  // =========================================================

  void archiveRecurringHabit(String habitId) {
    final index = recurringHabits.indexWhere(
      (habit) => habit['id']?.toString() == habitId,
    );

    if (index == -1) return;

    final habit = recurringHabits.removeAt(index);

    archivedRecurringHabits.removeWhere(
      (item) => item['id']?.toString() == habitId,
    );

    archivedRecurringHabits.add({
      ...Map<String, dynamic>.from(habit),
      'archiveType': 'series',
      'archivedAt': DateTime.now().toIso8601String(),
    });

    notifyListeners();
  }

  // =========================================================
  // RECURRING SERIES RESTORE
  // =========================================================

  void restoreRecurringHabit(String habitId) {
    final index = archivedRecurringHabits.indexWhere(
      (habit) => habit['id']?.toString() == habitId,
    );

    if (index == -1) return;

    final habit = archivedRecurringHabits.removeAt(index);

    final exists = recurringHabits.any(
      (item) => item['id']?.toString() == habitId,
    );

    if (!exists) {
      recurringHabits.add(
        Map<String, dynamic>.from(habit)
          ..remove('archiveType')
          ..remove('archivedAt'),
      );
    }

    notifyListeners();
  }

  // =========================================================
  // RECURRING SERIES DELETE
  // =========================================================

  void deleteRecurringHabit(String habitId) {
    recurringHabits.removeWhere((habit) => habit['id']?.toString() == habitId);

    archivedRecurringHabits.removeWhere(
      (habit) => habit['id']?.toString() == habitId,
    );

    for (final entry in habitsByDate.entries) {
      entry.value.removeWhere(
        (habit) =>
            habit['masterId']?.toString() == habitId ||
            habit['id']?.toString() == habitId,
      );
    }

    final prefix = '${habitId}__';

    _completionOverrides.removeWhere((id, _) => id.startsWith(prefix));

    _scheduleOverrides.removeWhere((id, _) => id.startsWith(prefix));

    _occurrenceExceptions.removeWhere((id, _) => id.startsWith(prefix));

    archivedOccurrences.removeWhere(
      (habit) =>
          habit['masterId']?.toString() == habitId ||
          habit['id']?.toString() == habitId,
    );

    _occurrenceExceptions[habitId] = 'deleted';
    notifyListeners();
  }

  // =========================================================
  // EDIT RECURRING MASTER
  // =========================================================

  void _invalidateCachedOccurrencesForMaster(String masterId) {
    final prefix = '${masterId}__';
    final keys = habitsByDate.keys.toList();
    for (final key in keys) {
      habitsByDate[key]?.removeWhere((habit) {
        final id = habit['id']?.toString() ?? '';
        return habit['isOccurrence'] == true &&
            (habit['masterId']?.toString() == masterId ||
                id.startsWith(prefix));
      });
    }
  }

  bool updateRecurringHabit(
    String habitId, {
    Map<String, dynamic> executionSettings = const {},
    required String title,
    String? description,
    required String category,
    required int duration,
    required int startHour,
    required int startMinute,
    String priority = 'Low',
    String? repeat,
    DateTime? startDate,
    DateTime? endDate,
    bool clearStartDate = false,
    bool clearEndDate = false,
    List<int>? weekdays,
    String? scheduleMode,
    int? endHour,
    int? endMinute,
  }) {
    final index = recurringHabits.indexWhere(
      (habit) => habit['id']?.toString() == habitId,
    );

    if (index == -1) return false;

    final master = recurringHabits[index];

    final updated = Map<String, dynamic>.from(master);

    updated['title'] = title.trim();
    if (description != null) updated['description'] = description.trim();
    updated['category'] = category;
    updated['duration'] = duration;
    updated['startHour'] = startHour;
    updated['startMinute'] = startMinute;
    updated['priority'] = priority == 'High' ? 'High' : 'Low';
    updated.addAll(executionSettings);

    if (repeat != null) updated['repeat'] = repeat;

    if (startDate != null) {
      updated['startDate'] = dateKey(_dateOnly(startDate));
    } else if (clearStartDate) {
      updated['startDate'] = null;
    }

    if (endDate != null) {
      updated['endDate'] = dateKey(_dateOnly(endDate));
    } else if (clearEndDate) {
      updated['endDate'] = null;
    } else if (endDate == null && master['endDate'] != null) {
      updated['endDate'] = master['endDate'];
    }

    if (weekdays != null) {
      updated['weekdays'] = List<int>.from(weekdays);
    }

    if (scheduleMode != null) {
      updated['scheduleMode'] = scheduleMode;
    }

    if (endHour != null) updated['endHour'] = endHour;
    if (endMinute != null) updated['endMinute'] = endMinute;

    updated['updatedAt'] = DateTime.now().toIso8601String();

    if (!_isValidHabit(updated)) {
      return false;
    }

    // Where a field is explicitly edited for the whole series, discard
    // only that field's dated overrides. Keep completion and exceptions.
    final changed = updated.keys
        .where((key) => updated[key] != master[key])
        .toSet();
    if (changed.any(
      (key) => ['startHour', 'startMinute', 'duration'].contains(key),
    )) {
      changed.addAll([
        'startHour',
        'startMinute',
        'duration',
        'endHour',
        'endMinute',
        'scheduleMode',
      ]);
    }
    for (final id
        in _scheduleOverrides.keys
            .where((key) => key.startsWith('${habitId}__'))
            .toList()) {
      final delta = _scheduleOverrides[id]!;
      delta.removeWhere((key, _) => changed.contains(key));
      if (delta.isEmpty) {
        _scheduleOverrides.remove(id);
      }
    }
    recurringHabits[index] = updated;
    // Materialized occurrence caches are derived from the master. Remove stale
    // cached instances so weekday/title/time edits are reflected on reload.
    _invalidateCachedOccurrencesForMaster(habitId);

    notifyListeners();

    return true;
  }

  // Converts a recurring master to a single habit without deleting historical
  // occurrence records, completion overrides, journals, or notes.
  bool convertRecurringToOnce(
    String habitId, {
    required DateTime occurrenceDate,
    required Map<String, dynamic> updatedHabit,
  }) {
    final index = recurringHabits.indexWhere(
      (habit) => habit['id']?.toString() == habitId,
    );
    if (index == -1) return false;

    final master = Map<String, dynamic>.from(recurringHabits[index]);
    final date = _dateOnly(occurrenceDate);
    final once = Map<String, dynamic>.from(updatedHabit);
    // Keep the edited occurrence identity when converting the selected date,
    // instead of making the conversion appear as an unrelated new habit.
    once['id'] = updatedHabit['id']?.toString() ?? _generateId();
    once['repeat'] = 'Once';
    once['startDate'] = dateKey(date);
    once['endDate'] = null;
    once['weekdays'] = <int>[];
    once['isOccurrence'] = false;
    once.remove('masterId');
    once.remove('occurrenceDate');
    once['completed'] = false;
    once['createdAt'] = master['createdAt'] ?? DateTime.now().toIso8601String();
    once['updatedAt'] = DateTime.now().toIso8601String();

    if (!_isValidHabit(once)) return false;

    // Retire recurrence generation but retain master and occurrence data in
    // archived series storage for history references.
    recurringHabits.removeAt(index);
    _invalidateCachedOccurrencesForMaster(habitId);
    archivedRecurringHabits.add({
      ...master,
      'archiveType': 'convertedToOnce',
      'convertedAt': DateTime.now().toIso8601String(),
    });

    final key = dateKey(date);
    habitsByDate.putIfAbsent(key, () => []);
    // Replace the selected occurrence or any previous converted record in place.
    habitsByDate[key]!.removeWhere(
      (habit) =>
          habit['id']?.toString() == once['id'] ||
          (habit['masterId']?.toString() == habitId &&
              habit['occurrenceDate']?.toString() == key),
    );
    habitsByDate[key]!.add(once);
    notifyListeners();
    return true;
  }

  // Converts an existing Once habit into a Custom recurring master after
  // its schedule transaction has been validated and applied.
  bool convertOnceToCustom({
    required String onceHabitId,
    required DateTime sourceDate,
    DateTime? startDate,
    DateTime? endDate,
    required List<int> weekdays,
  }) {
    final key = dateKey(sourceDate);
    final day = habitsByDate[key];
    if (day == null) return false;
    final index = day.indexWhere((h) => h['id']?.toString() == onceHabitId);
    if (index == -1) return false;
    final source = Map<String, dynamic>.from(day[index]);
    if (weekdays.isEmpty) return false;

    final master = Map<String, dynamic>.from(source);
    master['id'] = _generateId();
    master['repeat'] = 'Custom';
    master['startDate'] = startDate == null
        ? null
        : dateKey(_dateOnly(startDate));
    master['endDate'] = endDate == null ? null : dateKey(_dateOnly(endDate));
    master['weekdays'] = List<int>.from(weekdays)..sort();
    master['completed'] = false;
    master['status'] = 'active';
    master['createdAt'] =
        source['createdAt'] ?? DateTime.now().toIso8601String();
    master['updatedAt'] = DateTime.now().toIso8601String();
    master.remove('isOccurrence');
    master.remove('masterId');
    master.remove('occurrenceDate');
    if (!_isValidHabit(master)) return false;

    // Retain the original Once record as an archived snapshot.
    archivedHabits.add({
      ...source,
      'archiveType': 'convertedToCustom',
      'convertedAt': DateTime.now().toIso8601String(),
    });
    day.removeAt(index);
    recurringHabits.add(master);
    habitsForDate(sourceDate);
    notifyListeners();
    return true;
  }

  // =========================================================
  // SPLIT SERIES: THIS AND FOLLOWING
  // =========================================================

  String? splitRecurringHabit(String habitId, DateTime splitDate) {
    final index = recurringHabits.indexWhere(
      (habit) => habit['id']?.toString() == habitId,
    );

    if (index == -1) return null;

    final original = recurringHabits[index];

    final normalizedSplitDate = _dateOnly(splitDate);

    final originalStart = _parseDate(original['startDate'].toString());

    if (!normalizedSplitDate.isAfter(originalStart)) {
      return null;
    }

    final originalEndDate = original['endDate'];

    if (originalEndDate is String &&
        originalEndDate.isNotEmpty &&
        normalizedSplitDate.isAfter(_parseDate(originalEndDate))) {
      return null;
    }

    final previousDay = normalizedSplitDate.subtract(const Duration(days: 1));

    original['endDate'] = dateKey(previousDay);
    original['updatedAt'] = DateTime.now().toIso8601String();

    final newSeries = Map<String, dynamic>.from(original);

    final newId = _generateId();

    newSeries['id'] = newId;
    newSeries['startDate'] = dateKey(normalizedSplitDate);
    newSeries['endDate'] = originalEndDate;
    newSeries['createdAt'] = DateTime.now().toIso8601String();
    newSeries['updatedAt'] = DateTime.now().toIso8601String();

    recurringHabits.add(newSeries);

    notifyListeners();

    return newId;
  }

  // =========================================================
  // RECURRING SCOPE-AWARE EDIT TRANSACTION
  // =========================================================

  bool applyRecurringEditScopeTransaction({
    required String habitId,
    required String scope,
    required DateTime selectedDate,
    required Map<String, dynamic> editedHabit,
    List<DateTime> selectedDates = const [],
  }) {
    final date = _dateOnly(selectedDate);

    final masterIndex = recurringHabits.indexWhere(
      (h) => h['id']?.toString() == habitId,
    );

    if (masterIndex == -1) return false;
    if (![
      'thisOccurrence',
      'followingOccurrences',
      'selectedDates',
    ].contains(scope)) {
      return false;
    }

    // Snapshot before validation because habitsForDate() can materialize cache.
    final recSnap = recurringHabits
        .map((h) => Map<String, dynamic>.from(h))
        .toList();

    final datesSnap = habitsByDate.map(
      (k, v) =>
          MapEntry(k, v.map((h) => Map<String, dynamic>.from(h)).toList()),
    );

    final compSnap = Map<String, bool>.from(_completionOverrides);

    final schedSnap = _scheduleOverrides.map(
      (k, v) => MapEntry(k, Map<String, dynamic>.from(v)),
    );

    final excSnap = Map<String, String>.from(_occurrenceExceptions);

    final archSnap = archivedOccurrences
        .map((h) => Map<String, dynamic>.from(h))
        .toList();

    void rollback() {
      recurringHabits
        ..clear()
        ..addAll(recSnap);

      habitsByDate
        ..clear()
        ..addAll(datesSnap);

      _completionOverrides
        ..clear()
        ..addAll(compSnap);

      _scheduleOverrides
        ..clear()
        ..addAll(schedSnap);

      _occurrenceExceptions
        ..clear()
        ..addAll(excSnap);

      archivedOccurrences
        ..clear()
        ..addAll(archSnap);
    }

    try {
      final master = Map<String, dynamic>.from(recSnap[masterIndex]);

      final edited = Map<String, dynamic>.from(master)..addAll(editedHabit);

      edited['title'] = (edited['title'] as String).trim();
      edited['id'] = master['id'];
      edited['startDate'] = master['startDate'];
      edited['endDate'] = master['endDate'];
      edited['updatedAt'] = DateTime.now().toIso8601String();

      if (!_isValidHabit(edited)) {
        rollback();
        return false;
      }

      final dates = scope == 'thisOccurrence'
          ? <DateTime>[date]
          : scope == 'selectedDates'
          ? selectedDates.map(_dateOnly).toSet().toList()
          : <DateTime>[date];

      if (scope == 'selectedDates' && dates.isEmpty) {
        rollback();
        return false;
      }

      // Pre-validation for occurrence-based scopes.
      if (scope == 'thisOccurrence' || scope == 'selectedDates') {
        for (final d in dates) {
          final id = _occurrenceId(habitId, d);

          if (_occurrenceExceptions.containsKey(id)) {
            rollback();
            return false;
          }

          final day = habitsForDate(d)
              .map((h) => Map<String, dynamic>.from(h))
              .toList();

          final idx = day.indexWhere((h) => h['id']?.toString() == id);

          if (idx == -1) {
            rollback();
            return false;
          }

          day[idx].addAll({
            'title': edited['title'],
            if (edited.containsKey('description')) 'description': edited['description'],
            'category': edited['category'],
            'duration': edited['duration'],
            'startHour': edited['startHour'],
            'startMinute': edited['startMinute'],
            'priority': edited['priority'],
            for (final key in [
              'reminderEnabled',
              'focusEnabled',
              'appLockEnabled',
              'antiInterventionEnabled',
              ...HabitExecutionScope.keys.values,
            ])
              if (edited.containsKey(key)) key: edited[key],
          });

          if (!_isValidHabit(day[idx]) || _hasOverlaps(day)) {
            rollback();
            return false;
          }
        }
      }

      // =========================================================
      // THIS OCCURRENCE / SELECTED DATES
      // =========================================================
      if (scope == 'thisOccurrence' || scope == 'selectedDates') {
        for (final d in dates) {
          final id = _occurrenceId(habitId, d);

          final changes = {
            'title': edited['title'],
            if (edited.containsKey('description')) 'description': edited['description'],
            'category': edited['category'],
            'duration': edited['duration'],
            'startHour': edited['startHour'],
            'startMinute': edited['startMinute'],
            'priority': edited['priority'],
            for (final key in [
              'reminderEnabled',
              'focusEnabled',
              'appLockEnabled',
              'antiInterventionEnabled',
              ...HabitExecutionScope.keys.values,
            ])
              if (edited.containsKey(key)) key: edited[key],
          };

          final delta = <String, dynamic>{...?_scheduleOverrides[id]};
          for (final entry in changes.entries) {
            if (master[entry.key] == entry.value) {
              delta.remove(entry.key);
            } else {
              delta[entry.key] = entry.value;
            }
          }
          // A shared flag and its scope travel together, even if the value
          // happens to match the parent habit's default on this device.
          for (final pair in HabitExecutionScope.keys.entries) {
            if ((delta.containsKey(pair.key) ||
                    delta.containsKey(pair.value)) &&
                edited[pair.key] is bool) {
              delta[pair.key] = edited[pair.key];
              delta[pair.value] = HabitExecutionScope.read(edited, pair.key);
            }
          }
          if (delta.isEmpty) {
            _scheduleOverrides.remove(id);
          } else {
            _scheduleOverrides[id] = delta;
          }

          final occurrence = habitsForDate(d)
              .firstWhere((h) => h['id']?.toString() == id);

          occurrence.addAll(changes);
          habitsByDate[dateKey(d)] = habitsForDate(d);
        }
      }
      // =========================================================
      // THIS & FOLLOWING OCCURRENCES
      // =========================================================
      else {
        final seriesStart = _parseDate(master['startDate'].toString());
        final oldEnd = master['endDate'];

        if (date.isBefore(seriesStart)) {
          rollback();
          return false;
        }

        if (oldEnd is String &&
            oldEnd.isNotEmpty &&
            date.isAfter(_parseDate(oldEnd))) {
          rollback();
          return false;
        }

        // Ensure the selected date is actually part of this series.
        final selectedOccurrenceId = _occurrenceId(habitId, date);

        if (_occurrenceExceptions.containsKey(selectedOccurrenceId)) {
          rollback();
          return false;
        }

        final selectedDay = habitsForDate(date);

        if (!selectedDay.any(
          (h) => h['id']?.toString() == selectedOccurrenceId,
        )) {
          rollback();
          return false;
        }

        // Split is inclusive:
        // - Original series ends the day before selectedDate.
        // - New series starts on selectedDate.
        // - All data from selectedDate onward belongs to the new master.
        if (date == seriesStart) {
          // Editing from the first occurrence means no split is required.
          recurringHabits[masterIndex] = edited;
        } else {
          recurringHabits[masterIndex] = {
            ...master,
            'endDate': dateKey(date.subtract(const Duration(days: 1))),
            'updatedAt': DateTime.now().toIso8601String(),
          };

          final newId = _generateId();

          final newSeries = Map<String, dynamic>.from(edited)
            ..['id'] = newId
            ..['startDate'] = dateKey(date)
            ..['endDate'] = oldEnd
            ..['createdAt'] = DateTime.now().toIso8601String();

          if (!_isValidHabit(newSeries)) {
            rollback();
            return false;
          }

          recurringHabits.add(newSeries);

          // -----------------------------------------------------
          // MIGRATE OCCURRENCE-KEYED STATE
          // -----------------------------------------------------
          void migrateKeys<T>(Map<String, T> map) {
            final prefix = '${habitId}__';

            for (final key in map.keys.toList()) {
              if (!key.startsWith(prefix)) continue;

              final suffix = key.substring(prefix.length);

              DateTime keyDate;
              try {
                keyDate = _parseDate(suffix);
              } catch (_) {
                continue;
              }

              if (!keyDate.isBefore(date)) {
                final value = map.remove(key);
                map['${newId}__$suffix'] = value as T;
              }
            }
          }

          migrateKeys<bool>(_completionOverrides);
          migrateKeys<Map<String, dynamic>>(_scheduleOverrides);
          migrateKeys<String>(_occurrenceExceptions);

          // -----------------------------------------------------
          // REMAP CACHED OCCURRENCES
          // -----------------------------------------------------
          for (final entry in habitsByDate.entries) {
            final cachedDate = _parseDate(entry.key);

            if (cachedDate.isBefore(date)) continue;

            for (var i = 0; i < entry.value.length; i++) {
              final habit = entry.value[i];

              if (habit['masterId']?.toString() != habitId) continue;

              entry.value[i] = Map<String, dynamic>.from(habit)
                ..['id'] = _occurrenceId(newId, cachedDate)
                ..['masterId'] = newId;
            }
          }

          // -----------------------------------------------------
          // REMAP ARCHIVED OCCURRENCES
          // -----------------------------------------------------
          for (var i = 0; i < archivedOccurrences.length; i++) {
            final habit = archivedOccurrences[i];

            final archiveDateKey = habit['archiveDateKey']?.toString();

            if (habit['masterId']?.toString() != habitId ||
                archiveDateKey == null ||
                archiveDateKey.isEmpty) {
              continue;
            }

            final archivedDate = _parseDate(archiveDateKey);

            if (archivedDate.isBefore(date)) continue;

            archivedOccurrences[i] = Map<String, dynamic>.from(habit)
              ..['id'] = _occurrenceId(newId, archivedDate)
              ..['masterId'] = newId;
          }
        }
      }

      notifyListeners();
      return true;
    } catch (_) {
      rollback();
      return false;
    }
  }

  // ARCHIVE LEGACY / NON-RECURRING HABIT
  // =========================================================

  void archiveHabit(Map<String, dynamic> habit, DateTime date) {
    if (habit['isOccurrence'] == true) {
      archiveOccurrence(habit, date);
      return;
    }

    final key = dateKey(date);

    habitsByDate[key]?.removeWhere((item) => item['id'] == habit['id']);

    archivedHabits.removeWhere((item) => item['id'] == habit['id']);

    archivedHabits.add({
      ...Map<String, dynamic>.from(habit),
      'archiveDateKey': key,
      'archiveType': 'habit',
      'archivedAt': DateTime.now().toIso8601String(),
    });

    notifyListeners();
  }

  // =========================================================
  // RESTORE LEGACY HABIT
  // =========================================================

  void restoreHabit(Map<String, dynamic> habit) {
    // UI may pass a copied map, so remove by stable ID rather than object identity.
    final habitId = habit['id']?.toString();
    if (habitId != null && habitId.isNotEmpty) {
      archivedHabits.removeWhere((item) => item['id']?.toString() == habitId);
    } else {
      archivedHabits.removeWhere(
        (item) =>
            item['archiveDateKey']?.toString() ==
                habit['archiveDateKey']?.toString() &&
            item['title']?.toString() == habit['title']?.toString(),
      );
    }

    final key = habit['archiveDateKey']?.toString();

    if (key == null || key.isEmpty) {
      notifyListeners();
      return;
    }

    final restoredHabit = Map<String, dynamic>.from(habit)
      ..remove('archiveDateKey')
      ..remove('archiveType')
      ..remove('archivedAt');

    habitsByDate.putIfAbsent(key, () => []);

    final exists = habitsByDate[key]!.any(
      (item) => item['id'] == restoredHabit['id'],
    );

    if (!exists) {
      habitsByDate[key]!.add(restoredHabit);
    }

    notifyListeners();
  }

  // =========================================================
  // DELETE LEGACY HABIT
  // =========================================================

  void deleteHabit(
    Map<String, dynamic> habit, {
    bool isArchived = false,
    DateTime? date,
  }) {
    if (isArchived) {
      // ArchiveScreen creates display copies; remove by stable ID, not map identity.
      final habitId = habit['id']?.toString();
      if (habitId != null && habitId.isNotEmpty) {
        archivedHabits.removeWhere((item) => item['id']?.toString() == habitId);
      } else {
        archivedHabits.removeWhere(
          (item) =>
              item['archiveDateKey']?.toString() ==
                  habit['archiveDateKey']?.toString() &&
              item['title']?.toString() == habit['title']?.toString(),
        );
      }
      if (habitId != null && habitId.isNotEmpty) {
        _occurrenceExceptions[habitId] = 'deleted';
      }
      notifyListeners();
      return;
    }

    if (habit['isOccurrence'] == true && date != null) {
      deleteOccurrence(habit, date);
      return;
    }

    if (date != null) {
      final key = dateKey(date);

      habitsByDate[key]?.removeWhere((item) => item['id'] == habit['id']);
    }

    final deletedId = habit['id']?.toString();
    if (date != null && deletedId != null && deletedId.isNotEmpty) {
      _occurrenceExceptions[deletedId] = 'deleted';
    }
    notifyListeners();
  }

  // Only omit a day when a clean store would produce the exact same rows,
  // in the same order. Keep every mixed day, override and local-only field.
  Map<String, dynamic> compactPersistenceSnapshot() {
    final snapshot = exportPersistenceSnapshot();
    final compact = <String, List<Map<String, dynamic>>>{};
    final replay = HabitStore(seed: false)
      ..restorePersistenceSnapshot({
        ...snapshot,
        'habitsByDate': <String, dynamic>{},
      });
    for (final entry in habitsByDate.entries) {
      final rows = entry.value;
      if (rows.isEmpty) {
        continue;
      }
      if (rows.every((r) => r['isOccurrence'] == true)) {
        final date = DateTime.tryParse(entry.key);
        if (date != null && dateKey(date) == entry.key) {
          final expected = replay.habitsForDate(date);
          final identicalRows = jsonEncode(expected) == jsonEncode(rows);
          replay.habitsByDate.remove(entry.key);
          if (identicalRows) {
            continue;
          }
        }
      }
      compact[entry.key] = rows;
    }
    replay.dispose();
    return {...snapshot, 'habitsByDate': compact};
  }

  /// DB-2 Stage 1 snapshot export. JSON-compatible representation of store state.
  Map<String, dynamic> exportPersistenceSnapshot() => {
    'habitsByDate': habitsByDate,
    'recurringHabits': recurringHabits,
    'archivedHabits': archivedHabits,
    'archivedRecurringHabits': archivedRecurringHabits,
    'archivedOccurrences': archivedOccurrences,
    'completionOverrides': _completionOverrides,
    'scheduleOverrides': _scheduleOverrides,
    'occurrenceExceptions': _occurrenceExceptions,
  };

  /// Restore persisted data. This replaces seeded/in-memory state after DB load.
  void restorePersistenceSnapshot(Map<String, dynamic> snapshot) {
    final dates = snapshot['habitsByDate'];
    if (dates is Map) {
      habitsByDate = dates.map(
        (k, v) => MapEntry(
          k.toString(),
          (v as List).map((e) => Map<String, dynamic>.from(e as Map)).toList(),
        ),
      );
    }
    List<Map<String, dynamic>> restoreList(dynamic value) => value is List
        ? value.map((e) => Map<String, dynamic>.from(e as Map)).toList()
        : <Map<String, dynamic>>[];
    recurringHabits
      ..clear()
      ..addAll(restoreList(snapshot['recurringHabits']));
    archivedHabits
      ..clear()
      ..addAll(restoreList(snapshot['archivedHabits']));
    archivedRecurringHabits
      ..clear()
      ..addAll(restoreList(snapshot['archivedRecurringHabits']));
    archivedOccurrences
      ..clear()
      ..addAll(restoreList(snapshot['archivedOccurrences']));
    _completionOverrides
      ..clear()
      ..addAll(
        (snapshot['completionOverrides'] as Map? ?? {}).map(
          (k, v) => MapEntry(k.toString(), v == true),
        ),
      );
    _scheduleOverrides
      ..clear()
      ..addAll(
        (snapshot['scheduleOverrides'] as Map? ?? {}).map(
          (k, v) => MapEntry(k.toString(), Map<String, dynamic>.from(v as Map)),
        ),
      );
    _occurrenceExceptions
      ..clear()
      ..addAll(
        (snapshot['occurrenceExceptions'] as Map? ?? {}).map(
          (k, v) => MapEntry(k.toString(), v.toString()),
        ),
      );
    notifyListeners();
  }
}
