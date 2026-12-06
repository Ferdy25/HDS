import 'widgets/habit_wheel_time_picker.dart';

import 'package:flutter/material.dart';

import 'widgets/habit_execution_settings.dart';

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
  static const Color primaryColor = Color(0xFF7256CB);

  late TextEditingController _titleController;
  late TextEditingController _durationController;

  late DateTime _startDate; // schedule/occurrence anchor
  DateTime? _recurrenceStartDate;
  DateTime? _endDate;
  late String _category;
  late String _priority;
  late String _repeat;
  late String _scheduleMode;

  late TimeOfDay _startTime;
  late TimeOfDay _endTime;

  final Set<int> _selectedWeekdays = {};

  final ScheduleConflictEngine _conflictEngine = ScheduleConflictEngine();

  bool _isSaving = false;

  final List<String> _categories = [
    'Health',
    'Work',
    'Personal Growth',
    'Learning',
    'Productivity',
    'Other',
  ];

  final List<String> _priorities = ['High', 'Low'];
  Map<String, dynamic> _executionSettings = const {
    'reminderEnabled': true,
    'focusEnabled': false,
    'appLockEnabled': false,
    'antiInterventionEnabled': false,
  };

  final List<String> _repeatOptions = ['Once', 'Custom'];

  final List<String> _weekdayLabels = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  @override
  void initState() {
    super.initState();

    _titleController = TextEditingController(text: widget.habit['title'] ?? '');

    final initialDuration = widget.habit['duration'] ?? 60;

    _durationController = TextEditingController(
      text: initialDuration.toString(),
    );

    _category = widget.habit['category'] ?? 'Other';
    _priority = widget.habit['priority'] == 'High' ? 'High' : 'Low';
    _executionSettings = habitStore.executionSettingsFor(widget.habit);

    _repeat = widget.habit['repeat'] ?? 'Once';

    _scheduleMode = widget.habit['scheduleMode'] ?? 'Duration';

    _startDate = _parseDate(widget.habit['startDate'], widget.selectedDate);
    _recurrenceStartDate = widget.habit['startDate'] == null
        ? null
        : _parseDate(widget.habit['startDate'], widget.selectedDate);
    _endDate = widget.habit['endDate'] == null
        ? null
        : _parseDate(widget.habit['endDate'], widget.selectedDate);

    _startTime = TimeOfDay(
      hour: widget.habit['startHour'] ?? 8,
      minute: widget.habit['startMinute'] ?? 0,
    );

    final endHour = widget.habit['endHour'];
    final endMinute = widget.habit['endMinute'];

    if (endHour != null && endMinute != null) {
      _endTime = TimeOfDay(hour: endHour, minute: endMinute);
    } else {
      final total = _startMinutes + initialDuration;

      _endTime = TimeOfDay(
        hour: (total ~/ 60) % 24,
        minute: (total % 60).toInt(),
      );
    }

    final weekdays = widget.habit['weekdays'];

    if (weekdays is List) {
      _selectedWeekdays.addAll(weekdays.map((e) => e as int));
    }
  }

  DateTime _parseDate(dynamic value, DateTime fallback) {
    if (value is DateTime) {
      return DateTime(value.year, value.month, value.day);
    }

    if (value is String) {
      try {
        final parsed = DateTime.parse(value);

        return DateTime(parsed.year, parsed.month, parsed.day);
      } catch (_) {}
    }

    return DateTime(fallback.year, fallback.month, fallback.day);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  int get _startMinutes => _startTime.hour * 60 + _startTime.minute;

  int get _endMinutes => _endTime.hour * 60 + _endTime.minute;

  int? get _duration {
    if (_scheduleMode == 'Duration') {
      return int.tryParse(_durationController.text.trim());
    }

    final difference = _endMinutes - _startMinutes;

    if (difference <= 0) {
      return null;
    }

    return difference;
  }

  bool get _crossesMidnight {
    final duration = _duration;

    if (duration == null || duration <= 0) {
      return true;
    }

    return _startMinutes + duration > 1440;
  }

  // =========================================================
  // BUILD
  // =========================================================

  int _wizardStep = 0;

  static const _wizardTitles = [
    'Habit title',
    'Schedule',
    'Time & duration',
    'Category',
    'Priority',
    'Habit settings',
    'Review & save',
  ];

  void _nextWizardStep() {
    if (_isSaving) return;
    if (_wizardStep == 0 && _titleController.text.trim().isEmpty) {
      _showMessage('Enter a habit title.');
      return;
    }
    if (_wizardStep == 1 && _repeat == 'Custom') {
      if (_selectedWeekdays.isEmpty) {
        _showMessage('Select at least one day.');
        return;
      }
      if (_recurrenceStartDate != null &&
          _endDate != null &&
          _endDate!.isBefore(_recurrenceStartDate!)) {
        _showMessage('End date must not be before start date.');
        return;
      }
    }
    if (_wizardStep == 2 &&
        (_duration == null || _duration! <= 0 || _crossesMidnight)) {
      _showMessage('Choose a valid time and duration within the same day.');
      return;
    }
    FocusScope.of(context).unfocus();
    if (_wizardStep < _wizardTitles.length - 1) {
      setState(() => _wizardStep++);
    }
  }

  void _previousWizardStep() {
    if (_isSaving || _wizardStep == 0) return;
    FocusScope.of(context).unfocus();
    setState(() => _wizardStep--);
  }

  List<Widget> _wizardFields() {
    switch (_wizardStep) {
      case 0:
        return [
          _buildLabel('Habit title'),
          _buildField(
            child: TextField(
              controller: _titleController,
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _nextWizardStep(),
              decoration: const InputDecoration(
                hintText: 'e.g. Read 10 pages',
                border: InputBorder.none,
              ),
            ),
          ),
        ];
      case 1:
        return [
          _buildRepeatSection(),
          const SizedBox(height: 20),
          if (_repeat == 'Once') _buildStartDateSection(),
          if (_repeat == 'Custom') ...[
            _buildWeekdaySelector(),
            const SizedBox(height: 16),
            _buildOptionalRecurrenceDate(
              'Start Date (optional)',
              _recurrenceStartDate,
              true,
            ),
            const SizedBox(height: 12),
            _buildOptionalRecurrenceDate(
              'End Date (optional)',
              _endDate,
              false,
            ),
            const SizedBox(height: 12),
            const Text(
              'No end date means the habit continues on selected weekdays.',
            ),
          ],
        ];
      case 2:
        return [
          _buildLabel('Schedule Mode'),
          _buildScheduleModeSelector(),

          const SizedBox(height: 20),

          _buildLabel('Start Time'),
          _buildTimeSelector(
            time: _startTime,
            onTap: _selectStartTime,
            icon: Icons.access_time_rounded,
          ),

          const SizedBox(height: 20),

          if (_scheduleMode == 'Duration') ...[
            _buildLabel('Duration (minutes)'),
            _buildField(
              child: TextField(
                controller: _durationController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  hintText: '60',
                  border: InputBorder.none,
                ),
                onChanged: (_) {
                  setState(() {
                    final duration = int.tryParse(_durationController.text);

                    if (duration != null &&
                        duration > 0 &&
                        _startMinutes + duration <= 1440) {
                      final total = _startMinutes + duration;

                      _endTime = TimeOfDay(
                        hour: (total ~/ 60) % 24,
                        minute: total % 60,
                      );
                    }
                  });
                },
              ),
            ),
          ] else ...[
            _buildLabel('End Time'),
            _buildTimeSelector(
              time: _endTime,
              onTap: _selectEndTime,
              icon: Icons.flag_rounded,
            ),

            const SizedBox(height: 12),

            _buildDurationPreview(),
          ],
          const SizedBox(height: 20),
          _buildValidationMessages(),
        ];
      case 3:
        return [_buildLabel('Category'), _buildCategorySelector()];
      case 4:
        return [_buildPrioritySelector()];
      case 5:
        return [
          HabitExecutionSettings(
            priority: _priority,
            values: _executionSettings,
            enabled: !_isSaving,
            onChanged: (v) => setState(() => _executionSettings = v),
          ),
        ];
      default:
        return [
          _buildLabel('Habit'),
          Text(
            _titleController.text,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 20),
          _reviewRow(
            'Schedule',
            _repeat == 'Once' ? _formatDate(_startDate) : 'Custom',
          ),
          if (_repeat == 'Custom') ...[
            _reviewRow(
              'Days',
              (List<int>.from(
                _selectedWeekdays,
              )..sort()).map((d) => _weekdayLabels[d - 1]).join(', '),
            ),
            _reviewRow(
              'Start date',
              _recurrenceStartDate == null
                  ? 'Immediately'
                  : _formatDate(_recurrenceStartDate!),
            ),
            _reviewRow(
              'End date',
              _endDate == null ? 'No end date' : _formatDate(_endDate!),
            ),
          ],
          _reviewRow('Start time', _startTime.format(context)),
          _reviewRow('Duration', '${_duration ?? 0} minutes'),
          if (_scheduleMode == 'End Time')
            _reviewRow('End time', _endTime.format(context)),
          _reviewRow('Category', _category),
          _reviewRow('Priority', _priority),
          _reviewRow(
            'Reminder',
            _executionSettings['reminderEnabled'] != false ? 'On' : 'Off',
          ),
          _reviewRow(
            'Focus session',
            _priority == 'High' || _executionSettings['focusEnabled'] == true
                ? 'On'
                : 'Off',
          ),
          _reviewRow(
            'App lock',
            _priority == 'High' || _executionSettings['appLockEnabled'] == true
                ? 'On'
                : 'Off',
          ),
          _reviewRow(
            'Anti-intervention',
            (_priority == 'High' || _executionSettings['focusEnabled'] == true)
                ? 'On'
                : 'Off',
          ),
          const SizedBox(height: 16),
          _buildValidationMessages(),
        ];
    }
  }

  Widget _reviewRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: Colors.grey)),
        ),
        Expanded(child: Text(value, textAlign: TextAlign.end)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8F4),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFF8F4),
        foregroundColor: Colors.black,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: _isSaving
              ? null
              : () {
                  if (_wizardStep == 0) {
                    Navigator.maybePop(context);
                  } else {
                    _previousWizardStep();
                  }
                },
        ),
        title: const Text('Edit Habit'),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Step ${_wizardStep + 1} of ${_wizardTitles.length}'),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: (_wizardStep + 1) / _wizardTitles.length,
                    color: primaryColor,
                    backgroundColor: const Color(0xFFFFE8CF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _wizardTitles[_wizardStep],
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey(_wizardStep),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _wizardFields(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(
                children: [
                  if (_wizardStep > 0) ...[
                    OutlinedButton(
                      onPressed: _isSaving ? null : _previousWizardStep,
                      child: const Text('Back'),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: _wizardStep == _wizardTitles.length - 1
                        ? _buildSaveButton()
                        : FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: primaryColor,
                              padding: const EdgeInsets.symmetric(vertical: 16),
                            ),
                            onPressed: _isSaving ? null : _nextWizardStep,
                            child: const Text('Next'),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
  // =========================================================
  // START DATE
  // =========================================================

  Widget _buildStartDateSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Start Date'),

        InkWell(
          onTap: _selectStartDate,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFF0ECFF),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.calendar_today_rounded, color: primaryColor),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Habit starts on',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),

                      const SizedBox(height: 4),

                      Text(
                        _formatDate(_startDate),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),

                const Icon(Icons.chevron_right_rounded, color: Colors.grey),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _selectStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (picked == null || !mounted) return;

    setState(() {
      _startDate = DateTime(picked.year, picked.month, picked.day);
    });
  }

  Widget _buildOptionalRecurrenceDate(
    String label,
    DateTime? value,
    bool isStart,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel(label),
        InkWell(
          onTap: () => _pickOptionalDate(isStart),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF0ECFF),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(Icons.calendar_today_rounded, color: primaryColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    value == null
                        ? (isStart
                              ? 'Starts immediately (no start date)'
                              : 'No end date')
                        : _formatDate(value),
                  ),
                ),
                if (value != null)
                  IconButton(
                    icon: const Icon(Icons.clear),
                    tooltip: 'Clear date',
                    onPressed: () => setState(() {
                      if (isStart)
                        _recurrenceStartDate = null;
                      else
                        _endDate = null;
                    }),
                  ),
                const Icon(Icons.chevron_right_rounded, color: Colors.grey),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pickOptionalDate(bool isStart) async {
    final current = isStart ? _recurrenceStartDate : _endDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart)
        _recurrenceStartDate = DateTime(picked.year, picked.month, picked.day);
      else
        _endDate = DateTime(picked.year, picked.month, picked.day);
    });
  }

  // =========================================================
  // REPEAT
  // =========================================================

  Widget _buildRepeatSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Repeat'),

        _buildField(
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _repeat,
              isExpanded: true,
              items: _repeatOptions.map((option) {
                return DropdownMenuItem(value: option, child: Text(option));
              }).toList(),
              onChanged: (value) {
                if (value == null) return;

                setState(() {
                  _repeat = value;

                  if (_repeat == 'Custom' && _selectedWeekdays.isEmpty) {
                    _selectedWeekdays.add(_startDate.weekday);
                  }
                });
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWeekdaySelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Repeat on'),

        Row(
          children: List.generate(7, (index) {
            final weekday = index + 1;

            final selected = _selectedWeekdays.contains(weekday);

            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: index == 6 ? 0 : 5),
                child: InkWell(
                  onTap: () {
                    setState(() {
                      if (selected) {
                        _selectedWeekdays.remove(weekday);
                      } else {
                        _selectedWeekdays.add(weekday);
                      }
                    });
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: selected ? primaryColor : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? primaryColor : Colors.grey.shade300,
                      ),
                    ),
                    child: Text(
                      _weekdayLabels[index],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: selected ? Colors.white : Colors.grey.shade700,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ],
    );
  }

  // =========================================================
  // CATEGORY
  // =========================================================

  Widget _buildCategorySelector() {
    return _buildField(
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _category,
          isExpanded: true,
          items: _categories.map((category) {
            return DropdownMenuItem(value: category, child: Text(category));
          }).toList(),
          onChanged: (value) {
            if (value == null) return;

            setState(() {
              _category = value;
            });
          },
        ),
      ),
    );
  }

  // =========================================================
  // PRIORITY
  // =========================================================

  Widget _buildPrioritySelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Priority'),

        Row(
          children: _priorities.map((priority) {
            final selected = _priority == priority;
            final color = _priorityColor(priority);

            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: priority == 'Low' ? 0 : 8),
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _priority = priority;
                    });
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: selected
                          ? color.withValues(alpha: 0.10)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected ? color : Colors.grey.shade200,
                        width: selected ? 1.5 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          priority,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: selected ? color : Colors.grey.shade700,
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

  // =========================================================
  // SCHEDULE MODE
  // =========================================================

  Widget _buildScheduleModeSelector() {
    return Row(
      children: [
        _buildModeOption('Duration'),

        const SizedBox(width: 12),

        _buildModeOption('End Time'),
      ],
    );
  }

  Widget _buildModeOption(String mode) {
    final selected = _scheduleMode == mode;

    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            if (mode == _scheduleMode) return;

            if (mode == 'End Time') {
              final duration = int.tryParse(_durationController.text);

              if (duration != null && duration > 0) {
                final end = _startMinutes + duration;

                if (end <= 1440) {
                  _endTime = TimeOfDay(
                    hour: (end ~/ 60) % 24,
                    minute: end % 60,
                  );
                }
              }

              _scheduleMode = 'End Time';
            } else {
              final difference = _endMinutes - _startMinutes;

              if (difference > 0) {
                _durationController.text = difference.toString();
              }

              _scheduleMode = 'Duration';
            }
          });
        },
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFF0ECFF) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? primaryColor : Colors.grey.shade200,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Text(
            mode,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: selected ? primaryColor : Colors.grey.shade700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDurationPreview() {
    final duration = _duration;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0ECFF),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(Icons.timelapse_rounded, color: primaryColor),

          const SizedBox(width: 10),

          Expanded(
            child: Text(
              duration == null
                  ? 'Invalid end time'
                  : 'Duration: $duration minutes',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // TIME
  // =========================================================

  Widget _buildTimeSelector({
    required TimeOfDay time,
    required VoidCallback onTap,
    required IconData icon,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: _buildField(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: primaryColor),

              const SizedBox(width: 12),

              Text(time.format(context)),

              const Spacer(),

              const Icon(Icons.chevron_right_rounded, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _selectStartTime() async {
    final picked = await showHabitWheelTimePicker(
      context: context,
      initialTime: _startTime,
    );

    if (picked == null || !mounted) return;

    setState(() {
      _startTime = picked;

      if (_scheduleMode == 'Duration') {
        final duration = int.tryParse(_durationController.text);

        if (duration != null && duration > 0) {
          final end = _startMinutes + duration;

          if (end <= 1440) {
            _endTime = TimeOfDay(hour: (end ~/ 60) % 24, minute: end % 60);
          }
        }
      }
    });
  }

  Future<void> _selectEndTime() async {
    final picked = await showHabitWheelTimePicker(
      context: context,
      initialTime: _endTime,
    );

    if (picked == null || !mounted) return;

    setState(() {
      _endTime = picked;
    });
  }

  // =========================================================
  // CONFLICT RESOLUTION
  // =========================================================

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

  // =========================================================
  // VALIDATION
  // =========================================================

  Widget _buildValidationMessages() {
    final messages = <String>[];

    if (_repeat == 'Custom' && _selectedWeekdays.isEmpty) {
      messages.add('Select at least one day for Custom recurrence.');
    }

    if (_scheduleMode == 'End Time' && _endMinutes <= _startMinutes) {
      messages.add('End Time must be later than Start Time.');
    }

    if (_crossesMidnight) {
      messages.add('This habit cannot extend beyond midnight.');
    }

    if (messages.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: messages.map((message) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              message,
              style: TextStyle(color: Colors.red.shade700, fontSize: 13),
            ),
          );
        }).toList(),
      ),
    );
  }

  bool _validate() {
    if (_titleController.text.trim().isEmpty) {
      _showMessage('Habit name is required.');
      return false;
    }

    if (_repeat == 'Custom' &&
        _recurrenceStartDate == null &&
        _endDate != null &&
        _endDate!.isBefore(
          DateTime(
            DateTime.now().year,
            DateTime.now().month,
            DateTime.now().day,
          ),
        )) {
      _showMessage('End Date cannot be in the past when Start Date is unset.');
      return false;
    }

    if (_repeat == 'Custom' &&
        _recurrenceStartDate != null &&
        _endDate != null &&
        _endDate!.isBefore(_recurrenceStartDate!)) {
      _showMessage('End Date cannot be earlier than Start Date.');
      return false;
    }

    if (_repeat == 'Custom' && _selectedWeekdays.isEmpty) {
      _showMessage('Select at least one weekday.');
      return false;
    }

    if (_scheduleMode == 'End Time' && _endMinutes <= _startMinutes) {
      _showMessage('End Time must be later than Start Time.');
      return false;
    }

    final duration = _duration;

    if (duration == null || duration <= 0) {
      _showMessage('Enter a valid duration.');
      return false;
    }

    if (_startMinutes + duration > 1440) {
      _showMessage('This habit cannot extend beyond midnight.');
      return false;
    }

    return true;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // =========================================================
  // SAVE
  // =========================================================

  Map<String, dynamic> _buildDraftHabit(int duration) {
    return Map<String, dynamic>.from(widget.habit)
      ..['title'] = _titleController.text.trim()
      ..['category'] = _category
      ..['duration'] = duration
      ..['startHour'] = _startTime.hour
      ..['startMinute'] = _startTime.minute
      ..['priority'] = _priority
      ..addAll(normalizeHabitSettings(_executionSettings, _priority));
  }

  String? _findRecurringMasterId() {
    final occurrenceId = widget.habit['id']?.toString();
    if (occurrenceId == null || occurrenceId.isEmpty) return null;

    for (final master in habitStore.recurringHabits) {
      final masterId = master['id']?.toString();
      if (masterId != null && occurrenceId.startsWith('${masterId}__')) {
        return masterId;
      }
    }

    return null;
  }

  Future<void> _saveHabit() async {
    if (_isSaving) return;
    if (!_validate()) return;

    final duration = _duration!;

    setState(() {
      _isSaving = true;
    });

    try {
      final targetHabit = _buildDraftHabit(duration)
        ..['repeat'] = _repeat
        ..['scheduleMode'] = _scheduleMode
        ..['startDate'] = _repeat == 'Custom'
            ? (_recurrenceStartDate?.toIso8601String())
            : _startDate.toIso8601String()
        ..['endDate'] = _endDate?.toIso8601String()
        ..['weekdays'] = _repeat == 'Custom'
            ? (_selectedWeekdays.toList()..sort())
            : <int>[];

      final masterId = _findRecurringMasterId();

      // Recurring edit applies directly to the master series.
      if (masterId != null) {
        bool success;
        if (_repeat == 'Once') {
          success = habitStore.convertRecurringToOnce(
            masterId,
            occurrenceDate: widget.selectedDate,
            updatedHabit: targetHabit,
          );
        } else {
          success = habitStore.updateRecurringHabit(
            masterId,
            title: targetHabit['title'],
            category: targetHabit['category'],
            duration: duration,
            startHour: _startTime.hour,
            startMinute: _startTime.minute,
            priority: _priority,
            executionSettings: normalizeHabitSettings(
              _executionSettings,
              _priority,
            ),
            repeat: _repeat,
            startDate: _recurrenceStartDate,
            clearStartDate: _recurrenceStartDate == null,
            endDate: _endDate,
            clearEndDate: _endDate == null,
            weekdays: _selectedWeekdays.toList()..sort(),
            scheduleMode: _scheduleMode,
            endHour: _scheduleMode == 'End Time' ? _endTime.hour : null,
            endMinute: _scheduleMode == 'End Time' ? _endTime.minute : null,
          );
        }
        if (!success) {
          _showMessage('Unable to save recurring habit.');
          return;
        }
        if (!mounted) return;
        Navigator.pop(context);
        return;
      }

      // Non-recurring habit: retain the existing conflict-resolution flow.
      final dailyHabits = habitStore
          .habitsForDate(widget.selectedDate)
          .map((habit) => Map<String, dynamic>.from(habit))
          .toList();

      final targetIndex = dailyHabits.indexWhere(
        (habit) => _conflictEngine.sameHabit(habit, widget.habit),
      );

      if (targetIndex == -1) {
        throw Exception('The habit could not be found on the selected date.');
      }

      dailyHabits[targetIndex] = Map<String, dynamic>.from(targetHabit);

      final result = await _resolveConflict(
        targetHabit: targetHabit,
        proposedStartMinutes: _startMinutes,
        dailyHabits: dailyHabits,
      );

      if (!mounted || result == null) return;

      final resolvedStart = result.selectedStartMinutes ?? _startMinutes;
      final allowConflicts =
          result.action == ConflictResolutionAction.keepOriginal;
      final approvedProposals =
          result.action == ConflictResolutionAction.acceptSuggestion
          ? result.approvedProposals
          : <ScheduleChangeProposal>[];

      final simulatedSchedule = _conflictEngine.buildSimulatedSchedule(
        dailyHabits: dailyHabits,
        targetHabit: targetHabit,
        targetStartMinutes: resolvedStart,
        proposals: approvedProposals,
      );

      final remainingConflicts = _conflictEngine.detectScheduleConflicts(
        simulatedSchedule: simulatedSchedule,
      );

      if (!allowConflicts && remainingConflicts.isNotEmpty) {
        _showMessage('The proposed schedule still contains conflicts.');
        return;
      }

      final filteredProposals = approvedProposals.where((proposal) {
        return !_conflictEngine.sameHabit(proposal.habit, widget.habit);
      }).toList();

      final success = habitStore.applyEditScheduleTransaction(
        date: widget.selectedDate,
        targetHabit: targetHabit,
        targetStartMinutes: resolvedStart,
        proposals: filteredProposals,
        allowConflicts: allowConflicts,
      );

      if (!success) {
        _showMessage(
          'Unable to apply schedule changes. The schedule may have changed or contains conflicts.',
        );
        return;
      }

      // Once -> Custom must promote the saved daily habit into a recurrence master.
      if (_repeat == 'Custom') {
        final promoted = habitStore.convertOnceToCustom(
          onceHabitId: targetHabit['id'].toString(),
          sourceDate: widget.selectedDate,
          startDate: _recurrenceStartDate,
          endDate: _endDate,
          weekdays: _selectedWeekdays.toList()..sort(),
        );
        if (!promoted) {
          _showMessage('Schedule saved, but recurrence conversion failed.');
          return;
        }
      }

      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        _showMessage('Unable to save habit: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  // =========================================================
  // UI HELPERS
  // =========================================================

  Widget _buildLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    );
  }

  Widget _buildField({required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.grey.shade200),
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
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

    return '${date.day} ${months[date.month - 1]} '
        '${date.year}';
  }

  // =========================================================
  // SAVE BUTTON
  // =========================================================

  Widget _buildSaveButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _isSaving ? null : _saveHabit,
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.grey.shade300,
          padding: const EdgeInsets.symmetric(vertical: 16),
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
                'Save Changes',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
      ),
    );
  }
}
