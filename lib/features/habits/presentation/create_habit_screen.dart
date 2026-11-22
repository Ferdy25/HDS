
import 'package:flutter/material.dart';

import '../data/habit_store.dart';
import '../../schedule/data/schedule_conflict_engine.dart';
import '../../schedule/presentation/widgets/conflict_resolution_dialog.dart';

class CreateHabitScreen extends StatefulWidget {
  final DateTime selectedDate;

  const CreateHabitScreen({
    super.key,
    required this.selectedDate,
  });

  @override
  State<CreateHabitScreen> createState() => _CreateHabitScreenState();
}

class _CreateHabitScreenState extends State<CreateHabitScreen> {
  static const Color primaryColor = Color(0xFF7256CB);

  final TextEditingController _titleController =
      TextEditingController();

  final TextEditingController _durationController =
      TextEditingController(text: '30');

  final ScheduleConflictEngine _conflictEngine =
      ScheduleConflictEngine();

  String _category = 'Personal Growth';
  String _priority = 'Medium';

  TimeOfDay _startTime = const TimeOfDay(
    hour: 8,
    minute: 0,
  );

  bool _isSaving = false;

  final List<String> _categories = [
    'Health',
    'Personal Growth',
    'Learning',
    'Productivity',
    'Other',
  ];

  final List<String> _priorities = [
    'High',
    'Medium',
    'Low',
  ];

  bool get _isPastDate {
    final selected = DateTime(
      widget.selectedDate.year,
      widget.selectedDate.month,
      widget.selectedDate.day,
    );

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    return selected.isBefore(today);
  }

  int get _startMinutes =>
      _startTime.hour * 60 + _startTime.minute;

  @override
  void dispose() {
    _titleController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  Future<void> _selectTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _startTime,
    );

    if (picked != null && mounted) {
      setState(() {
        _startTime = picked;
      });
    }
  }

  String _formatDate(DateTime date) {
    const months = [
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

    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  String _formatMinutes(int minutes) {
    final hour = (minutes ~/ 60) % 24;
    final minute = minutes % 60;

    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  // CONFLICT RESOLUTION
  Future<ConflictResolutionResult?> _resolveConflict({
    required Map<String, dynamic> targetHabit,
    required int proposedStartMinutes,
    required List<Map<String, dynamic>> dailyHabits,
  }) async {
    var currentStart = proposedStartMinutes;

    while (mounted) {
      final analysis = _conflictEngine.analyze(
        targetHabit: targetHabit,
        proposedStartMinutes: currentStart,
        dailyHabits: dailyHabits,
      );

      if (!analysis.hasConflict) {
        return ConflictResolutionResult(
          action: ConflictResolutionAction.acceptSuggestion,
          selectedStartMinutes: currentStart,
        );
      }

      final result = await showDialog<ConflictResolutionResult>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return ConflictResolutionDialog(
            targetHabit: targetHabit,
            proposedStartMinutes: currentStart,
            analysis: analysis,
            dailyHabits: dailyHabits,
          );
        },
      );

      if (!mounted || result == null) {
        return null;
      }

      switch (result.action) {
        case ConflictResolutionAction.acceptSuggestion:
          return result;

        case ConflictResolutionAction.chooseAnotherTime:
          if (result.selectedStartMinutes == null) {
            return null;
          }

          currentStart = result.selectedStartMinutes!;
          continue;

        case ConflictResolutionAction.keepOriginal:
          return result;
      }
    }

    return null;
  }

  // SAVE HABIT
  Future<void> _saveHabit() async {
    if (_isSaving) return;

    if (_isPastDate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'You cannot create a new habit for a past date.',
          ),
        ),
      );
      return;
    }

    final title = _titleController.text.trim();

    final duration = int.tryParse(
      _durationController.text.trim(),
    );

    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Habit name is required.'),
        ),
      );
      return;
    }

    if (duration == null || duration <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid duration.'),
        ),
      );
      return;
    }

    if (_startMinutes + duration > 1440) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This habit cannot extend beyond midnight.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      final targetHabit = <String, dynamic>{
        'title': title,
        'category': _category,
        'duration': duration,
        'startHour': _startTime.hour,
        'startMinute': _startTime.minute,
        'priority': _priority,
        'completed': false,
      };

      final dailyHabits = List<Map<String, dynamic>>.from(
        habitStore.habitsForDate(widget.selectedDate),
      );

      final result = await _resolveConflict(
        targetHabit: targetHabit,
        proposedStartMinutes: _startMinutes,
        dailyHabits: dailyHabits,
      );

      if (!mounted || result == null) {
        return;
      }

      final resolvedStart =
          result.selectedStartMinutes ?? _startMinutes;

      final allowConflicts =
          result.action == ConflictResolutionAction.keepOriginal;

      // Exclude the target habit itself from existing habit
      // proposals. Its selected time is handled separately.
      final existingHabitProposals =
          result.approvedProposals.where((proposal) {
        return !identical(proposal.habit, targetHabit);
      }).toList();

      final success = habitStore.applyScheduleTransaction(
        date: widget.selectedDate,
        targetTitle: title,
        targetCategory: _category,
        targetDuration: duration,
        targetStartMinutes: resolvedStart,
        targetPriority: _priority,
        proposals: existingHabitProposals,
        allowConflicts: allowConflicts,
      );

      if (!success) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Schedule could not be applied. '
              'Please review the selected times.',
            ),
          ),
        );

        return;
      }

      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save habit: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  // UI HELPERS

  Widget _buildLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
    );
  }

  Widget _buildField({
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: Colors.grey.shade200,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }

  Color _priorityColor(String priority) {
    switch (priority) {
      case 'High':
        return const Color(0xFFC62828);
      case 'Medium':
        return const Color(0xFFD97706);
      case 'Low':
        return const Color(0xFF64748B);
      default:
        return Colors.grey;
    }
  }

  Widget _buildPrioritySelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Priority'),
        Row(
          children: _priorities.map((priority) {
            final isSelected = _priority == priority;
            final color = _priorityColor(priority);

            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  right: priority == 'Low' ? 0 : 8,
                ),
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _priority = priority;
                    });
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? color.withOpacity(0.10)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected
                            ? color
                            : Colors.grey.shade200,
                        width: isSelected ? 1.5 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          priority,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: isSelected
                                ? color
                                : Colors.grey.shade700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // MAIN UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F7FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8F7FC),
        elevation: 0,
        foregroundColor: Colors.black,
        title: const Text(
          'Create Habit',
          style: TextStyle(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // DATE
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0ECFF),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_rounded,
                      color: primaryColor,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Scheduled for',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _formatDate(widget.selectedDate),
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // NAME
              _buildLabel('Habit Name'),
              _buildField(
                child: TextField(
                  controller: _titleController,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Read 10 pages',
                    border: InputBorder.none,
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // CATEGORY
              _buildLabel('Category'),
              _buildField(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _category,
                    isExpanded: true,
                    items: _categories.map((category) {
                      return DropdownMenuItem(
                        value: category,
                        child: Text(category),
                      );
                    }).toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() {
                          _category = value;
                        });
                      }
                    },
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // PRIORITY
              _buildPrioritySelector(),

              const SizedBox(height: 20),

              // DURATION
              _buildLabel('Duration (minutes)'),
              _buildField(
                child: TextField(
                  controller: _durationController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    hintText: '30',
                    border: InputBorder.none,
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // START TIME
              _buildLabel('Start Time'),
              InkWell(
                onTap: _selectTime,
                borderRadius: BorderRadius.circular(16),
                child: _buildField(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.access_time_rounded,
                          color: primaryColor,
                        ),
                        const SizedBox(width: 12),
                        Text(_startTime.format(context)),
                        const Spacer(),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.grey,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 28),

              if (_isPastDate)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    'New habits cannot be created for past dates.',
                    style: TextStyle(
                      color: Colors.red.shade700,
                      fontSize: 13,
                    ),
                  ),
                ),

              // SAVE
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isPastDate || _isSaving
                      ? null
                      : _saveHabit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor:
                        Colors.grey.shade300,
                    padding: const EdgeInsets.symmetric(
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Save Habit',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
