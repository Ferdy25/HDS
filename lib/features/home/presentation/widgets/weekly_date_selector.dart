
import 'package:flutter/material.dart';

class WeeklyDateSelector extends StatefulWidget {
  const WeeklyDateSelector({
    super.key,
    required this.selectedDate,
    required this.onDateSelected,
  });

  final DateTime selectedDate;
  final Function(DateTime) onDateSelected;

  @override
  State<WeeklyDateSelector> createState() =>
      _WeeklyDateSelectorState();
}

class _WeeklyDateSelectorState extends State<WeeklyDateSelector> {
  DateTime today = DateTime.now();
  late DateTime visibleDate;

  double animationDirection = 1;

  @override
  void initState() {
    super.initState();
    visibleDate = widget.selectedDate;
  }

  @override
  void didUpdateWidget(covariant WeeklyDateSelector oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!isSameDate(
      oldWidget.selectedDate,
      widget.selectedDate,
    )) {
      visibleDate = widget.selectedDate;
    }
  }

  DateTime getDayDate(int index) {
    return visibleDate.add(Duration(days: index - 2));
  }

  String getDayName(DateTime date) {
    const dayNames = [
      'Mon',
      'Tue',
      'Wed',
      'Thu',
      'Fri',
      'Sat',
      'Sun',
    ];

    return dayNames[date.weekday - 1];
  }

  String getMonthName(DateTime date) {
    const monthNames = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return monthNames[date.month - 1];
  }

  void moveVisibleDate(int days) {
    setState(() {
      animationDirection = days > 0 ? 1 : -1;
      visibleDate = visibleDate.add(Duration(days: days));
    });
  }

  void returnToToday() {
    setState(() {
      animationDirection = visibleDate.isBefore(today) ? 1 : -1;
      visibleDate = today;
    });

    widget.onDateSelected(today);
  }

  bool isSameDate(DateTime date1, DateTime date2) {
    return date1.year == date2.year &&
        date1.month == date2.month &&
        date1.day == date2.day;
  }

  bool get isAwayFromToday {
    return !isSameDate(visibleDate, today) ||
        !isSameDate(widget.selectedDate, today);
  }

  String monthNameForHeader(DateTime date) {
    const names = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return names[date.month - 1];
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: widget.selectedDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                    helpText: 'Select a day',
                  );
                  if (picked != null) {
                    setState(() => visibleDate = picked);
                    widget.onDateSelected(picked);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${monthNameForHeader(visibleDate)} ${visibleDate.year}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF25212E)),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.calendar_month_outlined, size: 19),
                    ],
                  ),
                ),
              ),
            ),
            if (isAwayFromToday)
              TextButton(onPressed: returnToToday, child: const Text('Today')),
          ],
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: (details) {
            final velocity = details.primaryVelocity ?? 0;

            if (velocity < -100) {
              moveVisibleDate(5);
            } else if (velocity > 100) {
              moveVisibleDate(-5);
            }
          },

          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 400),
            switchInCurve: Curves.easeInOutCubic,
            switchOutCurve: Curves.easeInOutCubic,

            transitionBuilder: (child, animation) {
              final slideAnimation = Tween<Offset>(
                begin: Offset(animationDirection * 0.2, 0),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeInOutCubic,
                ),
              );

              return SlideTransition(
                position: slideAnimation,
                child: FadeTransition(
                  opacity: animation,
                  child: child,
                ),
              );
            },

            child: Row(
              key: ValueKey(
                '${visibleDate.year}-${visibleDate.month}-${visibleDate.day}',
              ),

              mainAxisAlignment: MainAxisAlignment.spaceAround,
              crossAxisAlignment: CrossAxisAlignment.center,

              children: List.generate(5, (index) {
                final date = getDayDate(index);
                final dayName = getDayName(date);

                final displayDay = isSameDate(date, today)
                    ? 'TODAY'
                    : dayName;

                return GestureDetector(
                  onTap: () {
                    widget.onDateSelected(date);
                  },

                  child: DayItem(
                    day: displayDay,
                    dateNumber: date.day,
                    month: getMonthName(date),
                    isSelected: isSameDate(
                      date,
                      widget.selectedDate,
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ],
    );
  }
}

class DayItem extends StatelessWidget {
  const DayItem({
    super.key,
    required this.day,
    required this.dateNumber,
    required this.month,
    this.isSelected = false,
  });

  final String day;
  final int dateNumber;
  final String month;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: isSelected ? 1.08 : 1.0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutBack,

      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,

        width: 64,
        height: 96,

        padding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 10,
        ),

        decoration: BoxDecoration(
          color: isSelected
              ? const Color.fromARGB(255, 253, 157, 12)
              : Colors.transparent,

          border: Border.all(
            color: isSelected
                ? const Color.fromARGB(255, 253, 157, 12)
                : Colors.grey.shade300,
            width: 1,
          ),

          borderRadius: BorderRadius.circular(16),
        ),

        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              day,
              style: TextStyle(
                fontSize: 12,
                color: isSelected ? Colors.white : Colors.grey,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 6),

            Text(
              '$dateNumber',
              style: TextStyle(
                fontSize: 20,
                color: isSelected ? Colors.white : Colors.grey,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 4),

            Text(
              month,
              style: TextStyle(
                fontSize: 10,
                color: isSelected ? Colors.white : Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }
}