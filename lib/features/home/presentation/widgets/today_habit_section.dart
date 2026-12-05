import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../accountability/domain/accountability.dart';
import '../../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../../../accountability/presentation/widgets/habit_action_menu.dart';

import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

import '../../../habits/data/habit_store.dart';
import '../../../habits/presentation/edit_habit_screen.dart';

class TodayHabitSection extends ConsumerStatefulWidget {
  const TodayHabitSection({super.key, required this.selectedDate});

  final DateTime selectedDate;

  @override
  ConsumerState<TodayHabitSection> createState() => _TodayHabitSectionState();
}

class _TodayHabitSectionState extends ConsumerState<TodayHabitSection> {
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
    if (mounted) setState(() {});
  }

  Color getCategoryColor(String category) {
    switch (category) {
      case 'Health':
        return const Color.fromARGB(255, 4, 248, 12);
      case 'Personal Growth':
        return const Color.fromARGB(255, 13, 128, 112);
      case 'Learning':
        return const Color.fromARGB(255, 255, 102, 0);
      case 'Productivity':
        return const Color.fromARGB(255, 255, 2, 213);
      default:
        return Colors.grey;
    }
  }

  Color getPriorityColor(String priority) {
    switch (priority) {
      case 'High':
        return const Color.fromARGB(255, 0, 0, 0);
      case 'Medium':
        return const Color.fromARGB(255, 0, 0, 0);
      case 'Low':
        return const Color.fromARGB(255, 0, 0, 0);
      default:
        return const Color.fromARGB(255, 0, 0, 0);
    }
  }

  Color getPriorityBackground(String priority) {
    switch (priority) {
      case 'High':
        return const Color.fromARGB(255, 247, 5, 5);
      case 'Medium':
        return const Color.fromARGB(255, 200, 255, 0);
      case 'Low':
        return const Color.fromARGB(255, 0, 124, 248);
      default:
        return const Color.fromARGB(255, 136, 134, 134);
    }
  }

  TimeOfDay calculateEndTime(TimeOfDay startTime, int duration) {
    final totalMinutes = startTime.hour * 60 + startTime.minute + duration;

    return TimeOfDay(
      hour: (totalMinutes ~/ 60) % 24,
      minute: totalMinutes % 60,
    );
  }

  String formatTime(TimeOfDay time) {
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}';
  }

  Future<void> handleEditHabit(Map<String, dynamic> habit) async {
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            EditHabitScreen(habit: habit, selectedDate: widget.selectedDate),
      ),
    );
  }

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

  Future<String?> chooseRecurringScope(String action) async {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$action recurring habit'),
        content: const Text(
          'Choose whether this action applies to this occurrence only or the entire recurring habit.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, null),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'today'),
            child: const Text('Today only'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'series'),
            child: const Text('Entire series'),
          ),
        ],
      ),
    );
  }

  String? recurringMasterId(Map<String, dynamic> habit) {
    final explicit = habit['masterId']?.toString();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    if (habit['isOccurrence'] == true) {
      final id = habit['id']?.toString() ?? '';
      final delimiter = id.lastIndexOf('__');
      if (delimiter > 0) return id.substring(0, delimiter);
    }
    return null;
  }

  Future<void> archiveHabit(Map<String, dynamic> habit) async {
    final masterId = recurringMasterId(habit);
    final isRecurringOccurrence =
        habit['isOccurrence'] == true && masterId != null;
    final scope = isRecurringOccurrence
        ? await chooseRecurringScope('Archive')
        : 'today';
    if (scope == null || !mounted) return;

    final label = scope == 'series'
        ? 'the entire recurring habit'
        : 'this occurrence';
    final confirmed = await showConfirmationDialog(
      title: 'Archive Habit',
      message: 'Archive "$label" for "${habit['title']}"?',
      confirmLabel: 'Archive',
    );
    if (!confirmed || !mounted) return;

    if (scope == 'series' && masterId != null) {
      habitStore.archiveRecurringHabit(masterId);
    } else {
      habitStore.archiveHabit(habit, widget.selectedDate);
    }
  }

  Future<void> deleteHabit(Map<String, dynamic> habit) async {
    final masterId = recurringMasterId(habit);
    final isRecurringOccurrence =
        habit['isOccurrence'] == true && masterId != null;
    final scope = isRecurringOccurrence
        ? await chooseRecurringScope('Delete')
        : 'today';
    if (scope == null || !mounted) return;

    final label = scope == 'series'
        ? 'the entire recurring habit and its series data'
        : 'this occurrence';
    final confirmed = await showConfirmationDialog(
      title: 'Delete Habit',
      message:
          'Permanently delete $label for "${habit['title']}"? This cannot be undone.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;

    if (scope == 'series' && masterId != null) {
      habitStore.deleteRecurringHabit(masterId);
    } else {
      habitStore.deleteHabit(habit, date: widget.selectedDate);
    }
  }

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
            Icon(icon, color: Colors.white, size: 21),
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

  Widget buildPriorityBadge(String priority) {
    final color = getPriorityColor(priority);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: getPriorityBackground(priority),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            priority.toUpperCase(),
            style: TextStyle(
              fontSize: 9,
              letterSpacing: 0.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget buildHabitCard({
    required Map<String, dynamic> habit,
    required bool isLast,
  }) {
    final statuses =
        ref.watch(accountabilityStatusesProvider).asData?.value ??
        const <String, AccountabilityStatus>{};

    final status = statusFromMap(habit, statuses);
    final isCompleted = status == AccountabilityStatus.completed;
    final categoryColor = getCategoryColor(habit['category']);
    final priority = habit['priority'] ?? 'Medium';

    final startTime = TimeOfDay(
      hour: habit['startHour'],
      minute: habit['startMinute'],
    );

    final endTime = calculateEndTime(startTime, habit['duration']);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Time column
          SizedBox(
            width: 48,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatTime(startTime),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF38204F),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  formatTime(endTime),
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 12),

                // Fixed-height timeline connector.
                if (!isLast)
                  Container(
                    margin: const EdgeInsets.only(left: 4),
                    width: 2,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5DDF8),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
              ],
            ),
          ),

          // Timeline dot + habit card
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 18, right: 5),
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: isCompleted ? Colors.green : categoryColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: categoryColor.withOpacity(0.25),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                  ),
                ),

                Expanded(
                  child: Slidable(
                    key: ValueKey(
                      '${habitStore.dateKey(widget.selectedDate)}_'
                      '${habit['title']}',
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
                      onTap: () => showHabitActionMenu(
                        context,
                        ref,
                        habit,
                        widget.selectedDate,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: isCompleted
                                ? [Colors.grey.shade100, Colors.white]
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
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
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
                                      ),
                                      const SizedBox(width: 6),
                                      buildPriorityBadge(priority),
                                    ],
                                  ),

                                  const SizedBox(height: 5),

                                  Text(
                                    '${habit['category']} Â· '
                                    '${habit['duration']} min - ${accountabilityLabel(status)}',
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
                                        '${formatTime(startTime)} â€“ '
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

                            const SizedBox(width: 8),

                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              child: Icon(
                                isCompleted
                                    ? Icons.check_circle
                                    : Icons.circle_outlined,
                                key: ValueKey(isCompleted),
                                color: isCompleted
                                    ? const Color.fromARGB(255, 82, 247, 16)
                                    : Colors.grey,
                                size: 26,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dailyHabits = habitStore.habitsForDate(widget.selectedDate);

    final sortedHabits = List<Map<String, dynamic>>.from(dailyHabits)
      ..sort((a, b) {
        final timeA = (a['startHour'] * 60) + a['startMinute'];
        final timeB = (b['startHour'] * 60) + b['startMinute'];

        return timeA.compareTo(timeB);
      });

    if (sortedHabits.isEmpty) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 12),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          children: [
            Icon(
              Icons.event_note_rounded,
              size: 36,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 10),
            Text(
              'No habits scheduled for this day.',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...List.generate(sortedHabits.length, (index) {
          return buildHabitCard(
            habit: sortedHabits[index],
            isLast: index == sortedHabits.length - 1,
          );
        }),
      ],
    );
  }
}
