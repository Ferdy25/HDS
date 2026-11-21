
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

import '../../../habits/data/habit_store.dart';
import '../../../habits/presentation/edit_habit_screen.dart';

class TodayHabitSection extends StatefulWidget {
  const TodayHabitSection({
    super.key,
    required this.selectedDate,
  });

  final DateTime selectedDate;

  @override
  State<TodayHabitSection> createState() => _TodayHabitSectionState();
}

class _TodayHabitSectionState extends State<TodayHabitSection> {
  @override
  void initState() {
    super.initState();
    habitStore.addListener(refreshUI);
  }

  @override
  void dispose() {
    habitStore.removeListener(refreshUI);
    super.dispose();
  }

  void refreshUI() {
    if (mounted) {
      setState(() {});
    }
  }

  Color getCategoryColor(String category) {
    switch (category) {
      case 'Health':
        return Colors.green;
      case 'Personal Growth':
        return Colors.blue;
      case 'Learning':
        return Colors.orange;
      case 'Productivity':
        return Colors.purple;
      default:
        return Colors.grey;
    }
  }

  TimeOfDay calculateEndTime(
    TimeOfDay startTime,
    int duration,
  ) {
    final totalMinutes =
        startTime.hour * 60 + startTime.minute + duration;

    return TimeOfDay(
      hour: (totalMinutes ~/ 60) % 24,
      minute: totalMinutes % 60,
    );
  }

  String formatTime(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');

    return '$hour:$minute';
  }

  // Edit Habit
  void handleEditHabit(Map<String, dynamic> habit) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => EditHabitScreen(
          habit: habit,
          selectedDate: widget.selectedDate,
        ),
      ),
    );
  }

  // Confirmation Dialog
  Future<bool> showConfirmationDialog({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    );

    return result ?? false;
  }

  // Archive Habit
  Future<void> archiveHabit(
    Map<String, dynamic> habit,
  ) async {
    final confirmed = await showConfirmationDialog(
      title: 'Archive Habit',
      message: 'Archive "${habit['title']}"?',
      confirmLabel: 'Archive',
    );

    if (!confirmed || !mounted) return;

    habitStore.archiveHabit(habit, widget.selectedDate);
  }

  // Delete Habit
  Future<void> deleteHabit(
    Map<String, dynamic> habit,
  ) async {
    final confirmed = await showConfirmationDialog(
      title: 'Delete Habit',
      message: 'Permanently delete "${habit['title']}"?',
      confirmLabel: 'Delete',
    );

    if (!confirmed || !mounted) return;

    habitStore.deleteHabit(
      habit,
      date: widget.selectedDate,
    );
  }

  // Slidable Action Button
  Widget buildActionButton({
    required Color backgroundColor,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return CustomSlidableAction(
      onPressed: (_) => onPressed(),
      backgroundColor: Colors.transparent,
      padding: EdgeInsets.zero,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(16),
        ),
        alignment: Alignment.center,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: Colors.white,
              size: 21,
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Habit Card
  Widget buildHabitCard({
    required Map<String, dynamic> habit,
  }) {
    final isCompleted = habit['completed'] as bool;
    final categoryColor = getCategoryColor(habit['category']);

    final startTime = TimeOfDay(
      hour: habit['startHour'],
      minute: habit['startMinute'],
    );

    final endTime = calculateEndTime(
      startTime,
      habit['duration'],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 6,
      ).copyWith(bottom: 14),
      child: Slidable(
        key: ValueKey(
          '${habitStore.dateKey(widget.selectedDate)}_${habit['title']}',
        ),
        closeOnScroll: true,

        // Swipe right: Edit
        startActionPane: ActionPane(
          motion: const DrawerMotion(),
          extentRatio: 0.22,
          children: [
            buildActionButton(
              backgroundColor: Colors.blue,
              icon: Icons.edit,
              label: 'Edit',
              onPressed: () => handleEditHabit(habit),
            ),
          ],
        ),

        // Swipe left: Archive + Delete
        endActionPane: ActionPane(
          motion: const DrawerMotion(),
          extentRatio: 0.46,
          children: [
            buildActionButton(
              backgroundColor: Colors.orange,
              icon: Icons.archive_outlined,
              label: 'Archive',
              onPressed: () => archiveHabit(habit),
            ),
            buildActionButton(
              backgroundColor: Colors.red,
              icon: Icons.delete_outline,
              label: 'Delete',
              onPressed: () => deleteHabit(habit),
            ),
          ],
        ),

        child: GestureDetector(
          onTap: () => habitStore.toggleCompleted(habit),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isCompleted
                    ? [
                        Colors.grey.shade100,
                        Colors.white,
                      ]
                    : [
                        categoryColor.withOpacity(0.10),
                        Colors.white,
                      ],
              ),
              border: Border.all(
                color: isCompleted
                    ? Colors.grey.shade300
                    : categoryColor.withOpacity(0.20),
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        habit['title'],
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: isCompleted
                              ? Colors.grey
                              : Colors.black87,
                          decoration: isCompleted
                              ? TextDecoration.lineThrough
                              : TextDecoration.none,
                        ),
                      ),

                      const SizedBox(height: 5),

                      Text(
                        '${habit['category']} · '
                        '${habit['duration']} min',
                        style: TextStyle(
                          fontSize: 12,
                          color: isCompleted
                              ? Colors.grey
                              : Colors.grey.shade700,
                          decoration: isCompleted
                              ? TextDecoration.lineThrough
                              : TextDecoration.none,
                        ),
                      ),

                      const SizedBox(height: 8),

                      Row(
                        children: [
                          Icon(
                            Icons.access_time,
                            size: 15,
                            color: isCompleted
                                ? Colors.grey
                                : categoryColor,
                          ),

                          const SizedBox(width: 5),

                          Text(
                            '${formatTime(startTime)} – '
                            '${formatTime(endTime)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: isCompleted
                                  ? Colors.grey
                                  : categoryColor,
                              decoration: isCompleted
                                  ? TextDecoration.lineThrough
                                  : TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 10),

                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    isCompleted
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                    key: ValueKey(isCompleted),
                    color: isCompleted
                        ? const Color.fromARGB(
                            255,
                            82,
                            247,
                            16,
                          )
                        : Colors.grey,
                    size: 26,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dailyHabits = habitStore.habitsForDate(widget.selectedDate);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (dailyHabits.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No habits scheduled for this day.',
              style: TextStyle(
                color: Colors.grey,
                fontSize: 13,
              ),
            ),
          ),

        ...dailyHabits.map((habit) {
          return buildHabitCard(habit: habit);
        }),
      ],
    );
  }
}
