import '../../../focus/data/focus_session_providers.dart';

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

  Color getCategoryColor(String category) => switch (category) {
    'Health' => const Color(0xFFF26848),
    'Work' || 'Productivity' => const Color(0xFF1598D7),
    'Personal Growth' => const Color(0xFF159B67),
    'Learning' => const Color(0xFF1598D7),
    _ => const Color(0xFF9D59DC),
  };
  IconData getCategoryIcon(String category) => switch (category) {
    'Health' => Icons.directions_run,
    'Work' || 'Productivity' => Icons.computer,
    'Personal Growth' => Icons.menu_book_outlined,
    'Learning' => Icons.school_outlined,
    _ => Icons.sports_esports_outlined,
  };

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

  Widget buildHabitCard({
    required Map<String, dynamic> habit,
    required bool isLast,
  }) {
    final statuses =
        ref.watch(accountabilityStatusesProvider).asData?.value ??
        const <String, AccountabilityStatus>{};
    final status = statusFromMap(habit, statuses);
    final id = habit['id']?.toString();
    final snapshot =
        ref.watch(habitFocusProgressProvider).asData?.value[id] ??
        const <String, dynamic>{};
    final planned = habit['duration'] as int? ?? 0;
    final actual = snapshot['actualDurationMinutes'] as int? ?? 0;
    final done =
        status == AccountabilityStatus.completed ||
        (AccountabilityPolicy.isActive(status) && actual > 0);
    final completed =
        done &&
        (snapshot['completionType'] != 'small_step' || actual >= planned);
    final running = ref.watch(activeFocusSessionProvider).asData?.value;
    final live = running != null && running.id == id;
    final now = live
        ? (ref.watch(focusProgressClockProvider).asData?.value ??
              DateTime.now())
        : DateTime.now();
    final measured = live
        ? actual + running!.progressAt(now) * running.durationMinutes
        : (done ? actual.toDouble() : 0.0);
    final fraction = completed
        ? 1.0
        : planned > 0
        ? (measured / planned).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final partial = !completed && fraction > 0;
    final category = habit['category']?.toString() ?? 'Other';
    final color = getCategoryColor(category);
    final high = habit['priority'] == 'High';
    final priorityColor = high
        ? const Color(0xFFE94C4C)
        : const Color(0xFF159B4A);
    final start = TimeOfDay(
      hour: habit['startHour'] as int,
      minute: habit['startMinute'] as int,
    );
    final duration = habit['duration'] as int;
    final end = calculateEndTime(start, duration);
    final durationText = duration < 60
        ? '$duration min'
        : duration % 60 == 0
        ? '${duration ~/ 60} h'
        : '${duration ~/ 60} h ${duration % 60} min';
    final textColor = completed
        ? const Color(0xFF777777)
        : const Color(0xFF17152B);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 17,
            height: 62,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                if (!isLast)
                  Positioned(
                    top: 9,
                    bottom: 0,
                    child: Container(
                      width: 2,
                      color: color.withValues(alpha: 0.55),
                    ),
                  ),
                Positioned(
                  top: 11,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: completed ? Colors.grey : Colors.white,
                      border: Border.all(
                        color: completed ? Colors.grey : color,
                        width: 2,
                      ),
                    ),
                    child: completed
                        ? const Icon(Icons.check, size: 7, color: Colors.white)
                        : null,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 50,
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatTime(start),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                  Text(
                    '– ${formatTime(end)}',
                    style: const TextStyle(fontSize: 10, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Slidable(
              key: ValueKey(habit['id']),
              closeOnScroll: true,
              startActionPane: ActionPane(
                motion: const DrawerMotion(),
                extentRatio: 0.25,
                children: [
                  buildActionButton(
                    backgroundColor: Colors.blue,
                    icon: Icons.edit,
                    label: 'Edit',
                    onPressed: () => handleEditHabit(habit),
                  ),
                ],
              ),
              endActionPane: ActionPane(
                motion: const DrawerMotion(),
                extentRatio: 0.50,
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
              child: InkWell(
                borderRadius: BorderRadius.circular(13),
                onTap: () => showHabitActionMenu(
                  context,
                  ref,
                  habit,
                  widget.selectedDate,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    color: completed
                        ? const Color(0xFFE5E5E5)
                        : color.withValues(alpha: 0.12),
                    gradient: partial
                        ? LinearGradient(
                            colors: [
                              Color.alphaBlend(
                                color.withValues(alpha: 0.24),
                                Colors.white,
                              ),
                              Color.alphaBlend(
                                color.withValues(alpha: 0.24),
                                Colors.white,
                              ),
                              const Color(0xFFDADADA),
                              const Color(0xFFDADADA),
                            ],
                            stops: [0, 1 - fraction, 1 - fraction, 1],
                          )
                        : null,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        getCategoryIcon(category),
                        color: completed ? Colors.grey : color,
                        size: 27,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              habit['title']?.toString() ?? 'Habit',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textColor,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                decoration: completed
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 5,
                              runSpacing: 3,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '$category · $durationText',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: textColor,
                                    decoration: completed
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: priorityColor.withValues(
                                      alpha: 0.10,
                                    ),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    high ? '↑ High' : '↓ Low',
                                    style: TextStyle(
                                      color: priorityColor,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (partial)
                                  Text(
                                    '${(fraction * 100).round()}% · ${measured.floor().clamp(0, planned)}/$planned min',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: textColor,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                if (!partial &&
                                    status != AccountabilityStatus.scheduled &&
                                    status != AccountabilityStatus.completed)
                                  Text(
                                    accountabilityLabel(status),
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: textColor,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(
                        done
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        color: done ? const Color(0xFF22B63A) : Colors.grey,
                        size: 24,
                      ),
                    ],
                  ),
                ),
              ),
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
