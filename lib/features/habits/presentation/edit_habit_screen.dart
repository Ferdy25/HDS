import 'package:flutter/material.dart';

import '../data/habit_store.dart';
import '../../schedule/data/schedule_conflict_engine.dart';
import '../../schedule/presentation/widgets/conflict_resolution_dialog.dart';

class EditHabitScreen extends StatefulWidget {
  final Map<String, dynamic> habit;
  final DateTime selectedDate;

  const EditHabitScreen({
    super.key,
    required this.habit,
    required this.selectedDate,
  });

  @override
  State<EditHabitScreen> createState() => _EditHabitScreenState();
}

class _EditHabitScreenState extends State<EditHabitScreen> {
  static const Color primaryColor = Color(0xFF8B7CF6);

  late TextEditingController nameController;
  late TextEditingController durationController;

  late String selectedCategory;
  late String selectedPriority;
  late TimeOfDay selectedTime;

  final ScheduleConflictEngine _conflictEngine =
      ScheduleConflictEngine();

  bool _isSaving = false;

  final List<String> categories = [
    'Health',
    'Personal Growth',
    'Learning',
    'Productivity',
    'Other',
  ];

  final List<String> priorities = [
    'High',
    'Medium',
    'Low',
  ];

  @override
  void initState() {
    super.initState();

    nameController = TextEditingController(
      text: widget.habit['title'] ?? '',
    );

    durationController = TextEditingController(
      text: widget.habit['duration'].toString(),
    );

    selectedCategory = widget.habit['category'] ?? 'Other';
    selectedPriority = widget.habit['priority'] ?? 'Medium';

    selectedTime = TimeOfDay(
      hour: widget.habit['startHour'] ?? 8,
      minute: widget.habit['startMinute'] ?? 0,
    );
  }

  @override
  void dispose() {
    nameController.dispose();
    durationController.dispose();
    super.dispose();
  }

  int get _startMinutes =>
      selectedTime.hour * 60 + selectedTime.minute;

  Future<void> pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: selectedTime,
    );

    if (picked != null && mounted) {
      setState(() {
        selectedTime = picked;
      });
    }
  }

  Color priorityColor(String priority) {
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

  Map<String, dynamic> _buildDraftHabit(int duration) {
    // Keep the original habit ID.
    return Map<String, dynamic>.from(widget.habit)
      ..['title'] = nameController.text.trim()
      ..['category'] = selectedCategory
      ..['duration'] = duration
      ..['startHour'] = selectedTime.hour
      ..['startMinute'] = selectedTime.minute
      ..['priority'] = selectedPriority;
  }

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

  Future<void> saveHabit() async {
    if (_isSaving) return;

    final name = nameController.text.trim();
    final duration = int.tryParse(
      durationController.text.trim(),
    );

    if (name.isEmpty || duration == null || duration <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please enter a valid habit name and duration.',
          ),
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
      final targetHabit = _buildDraftHabit(duration);

      // Retrieve the selected day's habits.
      final dailyHabits = habitStore
          .habitsForDate(widget.selectedDate)
          .map((habit) => Map<String, dynamic>.from(habit))
          .toList();

      // Locate the original target by ID.
      final targetIndex = dailyHabits.indexWhere(
        (habit) => _conflictEngine.sameHabit(
          habit,
          widget.habit,
        ),
      );

      if (targetIndex == -1) {
        throw Exception(
          'The habit could not be found on the selected date.',
        );
      }

      // Replace the target in the simulation.
      dailyHabits[targetIndex] =
          Map<String, dynamic>.from(targetHabit);

      // Resolve conflicts.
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
          result.action ==
              ConflictResolutionAction.keepOriginal;

      final approvedProposals =
          result.action ==
                  ConflictResolutionAction.acceptSuggestion
              ? result.approvedProposals
              : <ScheduleChangeProposal>[];

      // Simulate the complete schedule before committing.
      final simulatedSchedule =
          _conflictEngine.buildSimulatedSchedule(
        dailyHabits: dailyHabits,
        targetHabit: targetHabit,
        targetStartMinutes: resolvedStart,
        proposals: approvedProposals,
      );

      final remainingConflicts =
          _conflictEngine.detectScheduleConflicts(
        simulatedSchedule: simulatedSchedule,
      );

      if (!allowConflicts &&
          remainingConflicts.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'The proposed schedule still contains conflicts.',
            ),
          ),
        );
        return;
      }

      // Exclude the target itself from cascade proposals.
      final filteredProposals =
          approvedProposals.where((proposal) {
        return !_conflictEngine.sameHabit(
          proposal.habit,
          widget.habit,
        );
      }).toList();

      // Atomic transaction: edit target + approved cascade.
      final success =
          habitStore.applyEditScheduleTransaction(
        date: widget.selectedDate,
        targetHabit: targetHabit,
        targetStartMinutes: resolvedStart,
        proposals: filteredProposals,
        allowConflicts: allowConflicts,
      );

      if (!success) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Unable to apply schedule changes. '
                'The schedule may have changed or contains conflicts.',
              ),
            ),
          );
        }

        return;
      }

      if (!mounted) return;

      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Unable to save habit: $e'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontWeight: FontWeight.w600,
      ),
    );
  }

  InputDecoration _inputDecoration({
    String? hint,
  }) {
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F7FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8F7FC),
        elevation: 0,
        foregroundColor: Colors.black87,
        title: const Text(
          'Edit Habit',
          style: TextStyle(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildLabel('Habit Name'),
            const SizedBox(height: 8),

            TextField(
              controller: nameController,
              decoration: _inputDecoration(
                hint: 'Enter habit name',
              ),
            ),

            const SizedBox(height: 24),

            _buildLabel('Category'),
            const SizedBox(height: 8),

            DropdownButtonFormField<String>(
              initialValue: selectedCategory,
              decoration: _inputDecoration(),
              items: categories.map((category) {
                return DropdownMenuItem(
                  value: category,
                  child: Text(category),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    selectedCategory = value;
                  });
                }
              },
            ),

            const SizedBox(height: 24),

            _buildLabel('Priority'),
            const SizedBox(height: 8),

            DropdownButtonFormField<String>(
              initialValue: selectedPriority,
              decoration: _inputDecoration(),
              items: priorities.map((priority) {
                return DropdownMenuItem(
                  value: priority,
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: priorityColor(priority),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(priority),
                    ],
                  ),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    selectedPriority = value;
                  });
                }
              },
            ),

            const SizedBox(height: 8),

            const Text(
              'Priority determines how important this habit is '
              'when schedule conflicts occur.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey,
              ),
            ),

            const SizedBox(height: 24),

            _buildLabel('Duration (minutes)'),
            const SizedBox(height: 8),

            TextField(
              controller: durationController,
              keyboardType: TextInputType.number,
              decoration: _inputDecoration(
                hint: 'Duration in minutes',
              ),
            ),

            const SizedBox(height: 24),

            _buildLabel('Start Time'),
            const SizedBox(height: 8),

            InkWell(
              onTap: pickTime,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 18,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.access_time),
                    const SizedBox(width: 12),

                    Text(
                      selectedTime.format(context),
                      style: const TextStyle(
                        fontSize: 16,
                      ),
                    ),

                    const Spacer(),

                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 40),

            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed: _isSaving ? null : saveHabit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      Colors.grey.shade300,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Save Changes',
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
    );
  }
}