
import 'package:flutter/material.dart';

class HabitStore extends ChangeNotifier {
  HabitStore() {
    habitsByDate = {
      '2026-11-21': [
        {
          'title': 'Read 10 Pages',
          'category': 'Personal Growth',
          'duration': 20,
          'startHour': 7,
          'startMinute': 10,
          'completed': false,
        },
        {
          'title': 'Workout',
          'category': 'Health',
          'duration': 30,
          'startHour': 7,
          'startMinute': 30,
          'completed': false,
        },
        {
          'title': 'Learn Flutter',
          'category': 'Learning',
          'duration': 45,
          'startHour': 8,
          'startMinute': 0,
          'completed': false,
        },
      ],
      '2026-11-22': [
        {
          'title': 'Morning Walk',
          'category': 'Health',
          'duration': 30,
          'startHour': 6,
          'startMinute': 30,
          'completed': false,
        },
        {
          'title': 'Read a Book',
          'category': 'Personal Growth',
          'duration': 25,
          'startHour': 7,
          'startMinute': 0,
          'completed': false,
        },
      ],
    };
  }

  late Map<String, List<Map<String, dynamic>>> habitsByDate;

  final List<Map<String, dynamic>> archivedHabits = [];

  // Generate date key
  String dateKey(DateTime date) {
    return '${date.year}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  // Get habits for selected date
  List<Map<String, dynamic>> habitsForDate(DateTime date) {
    return habitsByDate[dateKey(date)] ?? [];
  }

  // Toggle completed status
  void toggleCompleted(Map<String, dynamic> habit) {
    habit['completed'] = !(habit['completed'] as bool);
    notifyListeners();
  }

  // Update habit
  void updateHabit(
    Map<String, dynamic> habit, {
    required String title,
    required String category,
    required int duration,
    required int startHour,
    required int startMinute,
  }) {
    habit['title'] = title;
    habit['category'] = category;
    habit['duration'] = duration;
    habit['startHour'] = startHour;
    habit['startMinute'] = startMinute;

    notifyListeners();
  }

  // Archive habit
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

  // Restore habit
  void restoreHabit(Map<String, dynamic> habit) {
    archivedHabits.remove(habit);

    final key = habit['archiveDateKey'] as String;

    final restoredHabit = Map<String, dynamic>.from(habit)
      ..remove('archiveDateKey');

    habitsByDate.putIfAbsent(key, () => []);
    habitsByDate[key]!.add(restoredHabit);

    notifyListeners();
  }

  // Delete habit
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
