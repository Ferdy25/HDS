import '../../../core/providers/database_providers.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../accountability/domain/accountability.dart';
import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../../accountability/presentation/widgets/habit_action_menu.dart';

import 'package:flutter/material.dart';

import '../../date_context/data/date_context_store.dart';
import '../../habits/data/habit_store.dart';

class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({super.key});

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  late final HabitStore habitStore = ref
      .read(habitStorePersistenceProvider)
      .store;
  late final DateContextStore dateContext = ref.read(workspaceDateProvider);

  static const Color primary = Color(0xFF7855D6);
  static const Color background = Color(0xFFFFF8FF);

  @override
  void initState() {
    super.initState();
    dateContext.addListener(_refresh);
    habitStore.addListener(_refresh);
  }

  @override
  void dispose() {
    dateContext.removeListener(_refresh);
    habitStore.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  String _formatDate(DateTime date) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];

    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];

    return '${weekdays[date.weekday - 1]}, '
        '${months[date.month - 1]} ${date.day}';
  }

  String _formatTime(int hour, int minute) {
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  String _endTime(Map<String, dynamic> habit) {
    final start =
        (habit['startHour'] as int) * 60 + (habit['startMinute'] as int);
    final end = start + (habit['duration'] as int);

    final hour = (end ~/ 60) % 24;
    final minute = end % 60;

    return _formatTime(hour, minute);
  }

  List<Map<String, dynamic>> _getSortedHabits(DateTime date) {
    final habits = List<Map<String, dynamic>>.from(
      habitStore.habitsForDate(date),
    );

    habits.sort((a, b) {
      final aTime = (a['startHour'] as int) * 60 + (a['startMinute'] as int);
      final bTime = (b['startHour'] as int) * 60 + (b['startMinute'] as int);

      return aTime.compareTo(bTime);
    });

    return habits;
  }

  @override
  Widget build(BuildContext context) {
    final selectedDate = dateContext.selectedDate;
    final habits = _getSortedHabits(selectedDate);
    final statuses =
        ref.watch(accountabilityStatusesProvider).asData?.value ??
        const <String, AccountabilityStatus>{};

    final completed = habits
        .where(
          (habit) =>
              statusFromMap(habit, statuses) == AccountabilityStatus.completed,
        )
        .length;

    final remaining = habits.where((habit) {
      final status = statusFromMap(habit, statuses);

      return AccountabilityPolicy.isPending(status) ||
          status == AccountabilityStatus.inProgress ||
          status == AccountabilityStatus.recovery;
    }).length;

    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 110),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(selectedDate),
              const SizedBox(height: 24),
              _buildOverview(
                total: habits.length,
                completed: completed,
                remaining: remaining,
              ),
              const SizedBox(height: 28),
              _buildTimelineHeader(),
              const SizedBox(height: 18),
              if (habits.isEmpty)
                _buildEmptyState()
              else
                ...habits.map(_buildTimelineItem),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(DateTime date) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Schedule',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Color(0xFF292333),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _formatDate(date),
              style: const TextStyle(color: Color(0xFF81788D), fontSize: 14),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(
            Icons.calendar_month_rounded,
            color: primary,
            size: 26,
          ),
        ),
      ],
    );
  }

  Widget _buildOverview({
    required int total,
    required int completed,
    required int remaining,
  }) {
    return Row(
      children: [
        Expanded(
          child: _overviewCard(
            value: total,
            label: 'Planned',
            color: const Color(0xFF7855D6),
            backgroundColor: const Color(0xFFF0E8FF),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _overviewCard(
            value: completed,
            label: 'Completed',
            color: const Color(0xFF4A9B61),
            backgroundColor: const Color(0xFFE5F5E8),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _overviewCard(
            value: remaining,
            label: 'Remaining',
            color: const Color(0xFFDB8A32),
            backgroundColor: const Color(0xFFFFF0DF),
          ),
        ),
      ],
    );
  }

  Widget _overviewCard({
    required int value,
    required String label,
    required Color color,
    required Color backgroundColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Text(
            '$value',
            style: TextStyle(
              color: color,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(color: color, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildTimelineHeader() {
    return const Row(
      children: [
        Icon(Icons.schedule_rounded, color: primary, size: 20),
        SizedBox(width: 8),
        Text(
          'Daily Timeline',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFF292333),
          ),
        ),
      ],
    );
  }

  Widget _buildTimelineItem(Map<String, dynamic> habit) {
    final hour = habit['startHour'] as int;
    final minute = habit['startMinute'] as int;
    final duration = habit['duration'] as int;
    final statuses =
        ref.watch(accountabilityStatusesProvider).asData?.value ??
        const <String, AccountabilityStatus>{};
    final isCompleted =
        statusFromMap(habit, statuses) == AccountabilityStatus.completed;

    final colors = _categoryColors(habit['category'] as String);

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 58,
            child: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                _formatTime(hour, minute),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF81788D),
                ),
              ),
            ),
          ),
          Column(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: isCompleted ? Colors.green : primary,
                  shape: BoxShape.circle,
                ),
              ),
              Container(width: 2, height: 110, color: const Color(0xFFE4D8F3)),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildHabitCard(
              habit: habit,
              colors: colors,
              duration: duration,
              isCompleted: isCompleted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHabitCard({
    required Map<String, dynamic> habit,
    required Map<String, Color> colors,
    required int duration,
    required bool isCompleted,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors['background'],
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors['border']!, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  habit['title'] as String,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF292333),
                    decoration: isCompleted ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => showHabitActionMenu(
                  context,
                  ref,
                  habit,
                  dateContext.selectedDate,
                ),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: isCompleted ? Colors.green : Colors.transparent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isCompleted
                          ? Colors.green
                          : const Color(0xFFAAA3B1),
                      width: 2,
                    ),
                  ),
                  child: isCompleted
                      ? const Icon(Icons.check, color: Colors.white, size: 16)
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            '${habit['category']} Â· $duration min',
            style: const TextStyle(color: Color(0xFF81788D), fontSize: 12),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.access_time_rounded,
                size: 14,
                color: colors['accent'],
              ),
              const SizedBox(width: 5),
              Text(
                '${_formatTime(habit['startHour'] as int, habit['startMinute'] as int)}'
                ' â€“ ${_endTime(habit)}',
                style: TextStyle(
                  color: colors['accent'],
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (isCompleted) ...[
            const SizedBox(height: 8),
            const Text(
              'Completed',
              style: TextStyle(
                color: Colors.green,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Map<String, Color> _categoryColors(String category) {
    switch (category.toLowerCase()) {
      case 'health':
        return {
          'background': const Color(0xFFE5F4E6),
          'border': const Color(0xFFCBE7D0),
          'accent': const Color(0xFF4A9B61),
        };

      case 'personal growth':
        return {
          'background': const Color(0xFFE2EDFF),
          'border': const Color(0xFFC9DFFF),
          'accent': const Color(0xFF438DDA),
        };

      case 'learning':
        return {
          'background': const Color(0xFFFFF0DF),
          'border': const Color(0xFFFFDDB9),
          'accent': const Color(0xFFDB8A32),
        };

      case 'productivity':
        return {
          'background': const Color(0xFFF0E8FF),
          'border': const Color(0xFFDDD0FF),
          'accent': const Color(0xFF7855D6),
        };

      default:
        return {
          'background': const Color(0xFFF1EDF4),
          'border': const Color(0xFFE0D8E8),
          'accent': const Color(0xFF82758F),
        };
    }
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: const Column(
        children: [
          Icon(Icons.event_note_rounded, size: 48, color: Color(0xFFB49BDB)),
          SizedBox(height: 16),
          Text(
            'Nothing scheduled yet',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: Color(0xFF292333),
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Your habits will appear here once you plan your day.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Color(0xFF81788D)),
          ),
        ],
      ),
    );
  }
}
