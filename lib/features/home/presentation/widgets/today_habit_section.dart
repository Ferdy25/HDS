import '../../../habits/presentation/widgets/habit_palette.dart';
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
  late final HabitStore habitStore = ref
      .read(habitStorePersistenceProvider)
      .store;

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

  Color getCategoryColor(String category) => HabitPalette.foreground(category);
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
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: HabitPalette.green,
          content: Text('${habit['title'] ?? 'Habit'} archived.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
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
    if (mounted) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          icon: const Icon(
            Icons.check_circle_outline,
            color: HabitPalette.green,
            size: 36,
          ),
          title: const Text('Habit deleted', textAlign: TextAlign.center),
          content: Text(
            habit['title']?.toString() ?? 'Habit',
            textAlign: TextAlign.center,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('OK'),
            ),
          ],
        ),
      );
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
        ? actual + running.progressAt(now) * running.durationMinutes
        : actual.toDouble();
    final fraction = completed
        ? 1.0
        : planned > 0
        ? (measured / planned).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final failed = status == AccountabilityStatus.failed,
        missed = status == AccountabilityStatus.missed;
    final category = habit['category']?.toString() ?? 'Other',
        color = getCategoryColor(habit['category']?.toString() ?? 'Other');
    final fill = failed
        ? HabitPalette.failed
        : missed
        ? Colors.white
        : HabitPalette.fill(category);
    final showSplit = !failed && !missed && fraction > 0;
    final high = habit['priority'] == 'High';
    final start = TimeOfDay(
      hour: habit['startHour'] as int,
      minute: habit['startMinute'] as int,
    );
    final duration = habit['duration'] as int;
    final end = calculateEndTime(start, duration);
    final textColor = failed ? HabitPalette.failedInk : HabitPalette.ink;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 17,
            height: 72,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                if (!isLast)
                  Positioned(
                    top: 15,
                    bottom: 0,
                    child: Container(
                      width: 2,
                      color: failed ? HabitPalette.failedInk : color,
                    ),
                  ),
                Positioned(
                  top: 10,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: completed ? HabitPalette.muted : Colors.white,
                      border: Border.all(
                        color: failed ? HabitPalette.failedInk : color,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 49,
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatTime(start),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: HabitPalette.ink,
                    ),
                  ),
                  Text(
                    '– ${formatTime(end)}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: HabitPalette.muted,
                    ),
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
                extentRatio: .25,
                children: [
                  buildActionButton(
                    backgroundColor: const Color(0xFF175A91),
                    icon: Icons.edit,
                    label: 'Edit',
                    onPressed: () => handleEditHabit(habit),
                  ),
                ],
              ),
              endActionPane: ActionPane(
                motion: const DrawerMotion(),
                extentRatio: .50,
                children: [
                  buildActionButton(
                    backgroundColor: HabitPalette.accent,
                    icon: Icons.archive_outlined,
                    label: 'Archive',
                    onPressed: () => archiveHabit(habit),
                  ),
                  buildActionButton(
                    backgroundColor: HabitPalette.failedInk,
                    icon: Icons.delete_outline,
                    label: 'Delete',
                    onPressed: () => deleteHabit(habit),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Row(
                        children: [
                          if (!showSplit || fraction < 1)
                            Expanded(
                              flex: showSplit
                                  ? ((1 - fraction) * 1000)
                                        .round()
                                        .clamp(1, 1000)
                                        .toInt()
                                  : 1000,
                              child: ColoredBox(color: fill),
                            ),
                          if (showSplit)
                            Expanded(
                              flex: (fraction * 1000)
                                  .round()
                                  .clamp(1, 1000)
                                  .toInt(),
                              child: const ColoredBox(
                                color: HabitPalette.completed,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () => showHabitActionMenu(
                          context,
                          ref,
                          habit,
                          widget.selectedDate,
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: missed
                                  ? HabitPalette.line
                                  : failed
                                  ? HabitPalette.failedInk
                                  : color,
                              width: 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                getCategoryIcon(category),
                                color: failed
                                    ? HabitPalette.failedInk
                                    : completed
                                    ? HabitPalette.muted
                                    : color,
                                size: 25,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      habit['title']?.toString() ?? 'Habit',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: textColor,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        decoration: completed
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        Text(
                                          '$category · $duration min',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: textColor,
                                          ),
                                        ),
                                        Text(
                                          high ? 'High' : 'Low',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: failed
                                                ? HabitPalette.failedInk
                                                : high
                                                ? const Color(0xFF9F2029)
                                                : const Color(0xFF166837),
                                          ),
                                        ),
                                        if (failed ||
                                            missed ||
                                            status ==
                                                AccountabilityStatus.skipped)
                                          Text(
                                            accountabilityLabel(status),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: textColor,
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (!completed && fraction > 0) ...[
                                      const SizedBox(height: 7),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(3),
                                        child: LinearProgressIndicator(
                                          value: fraction,
                                          minHeight: 9,
                                          color: failed
                                              ? HabitPalette.failedInk
                                              : color,
                                          backgroundColor: const Color(
                                            0xFFFFFFFF,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${(fraction * 100).round()}% · ${measured.floor().clamp(0, planned)}/$planned min',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: textColor,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                failed
                                    ? Icons.cancel_outlined
                                    : done
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded,
                                color: failed
                                    ? HabitPalette.failedInk
                                    : done
                                    ? HabitPalette.green
                                    : HabitPalette.muted,
                                size: 24,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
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
