
import 'package:flutter/material.dart';

class DateContextStore extends ChangeNotifier {
  DateContextStore() : _selectedDate = DateTime.now();

  DateTime _selectedDate;

  DateTime get selectedDate => _selectedDate;

  bool isSameDate(DateTime a, DateTime b) {
    return a.year == b.year &&
        a.month == b.month &&
        a.day == b.day;
  }

  bool get isSelectedDateToday => isSameDate(
        _selectedDate,
        DateTime.now(),
      );

  bool get isSelectedDateInPast {
    final selected = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    );

    final today = DateTime.now();
    final currentDay = DateTime(
      today.year,
      today.month,
      today.day,
    );

    return selected.isBefore(currentDay);
  }

  bool get isSelectedDateInFuture {
    final selected = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    );

    final today = DateTime.now();
    final currentDay = DateTime(
      today.year,
      today.month,
      today.day,
    );

    return selected.isAfter(currentDay);
  }

  void selectDate(DateTime date) {
    if (isSameDate(_selectedDate, date)) return;

    _selectedDate = DateTime(
      date.year,
      date.month,
      date.day,
    );

    notifyListeners();
  }

  void resetToToday() {
    selectDate(DateTime.now());
  }
}

final dateContext = DateContextStore();
