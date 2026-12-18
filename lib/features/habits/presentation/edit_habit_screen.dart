import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'widgets/habit_palette.dart';
import '../../home/presentation/widgets/hds_dark_theme.dart';
import '../../focus/data/focus_lock_platform.dart';
import 'widgets/habit_wheel_time_picker.dart';

import 'package:flutter/material.dart';

import 'widgets/habit_execution_settings.dart';
import '../../auth/presentation/feature_permissions.dart';

import '../data/habit_store.dart';
import '../../schedule/data/schedule_conflict_engine.dart';
import '../../schedule/presentation/widgets/conflict_resolution_dialog.dart';

class EditHabitScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic> habit;
  final DateTime selectedDate;

  const EditHabitScreen({
    super.key,
    required this.habit,
    required this.selectedDate,
  });

  @override
  ConsumerState<EditHabitScreen> createState() => _EditHabitScreenState();
}

class _EditHabitScreenState extends ConsumerState<EditHabitScreen> {
  late final HabitStore habitStore = ref
      .read(habitStorePersistenceProvider)
      .store;

  static const Color primaryColor = homeOrange;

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
  bool _customDuration = false;

  final List<String> _categories = [
    'Health',
    'Work',
    'Personal Growth',
    'Learning',
    'Productivity',
    'Other',
  ];

  final List<String> _priorities = ['High', 'Low'];
  final Set<String> _permissionRequested = {};
  bool _priorityPermissionBusy = false;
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

  List<Widget> _titleFields() => [
    const Text(
      'Habit name',
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: hdsInk,
      ),
    ),
    const SizedBox(height: 8),
    _buildField(
      child: TextField(
        controller: _titleController,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: hdsInk,
        ),
        decoration: const InputDecoration(
          hintText: 'e.g. Read 10 pages',
          border: InputBorder.none,
        ),
      ),
    ),
    const SizedBox(height: 24),
    _buildLabel('Category'),
    _buildCategorySelector(),
  ];

  List<Widget> _scheduleFields() => [
    _buildRepeatSection(),
    const SizedBox(height: 16),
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
      _buildOptionalRecurrenceDate('End Date (optional)', _endDate, false),
      const SizedBox(height: 12),
      const Text(
        'No end date means the habit repeats on your selected days.',
        style: TextStyle(color: hdsMuted, fontSize: 13),
      ),
    ],
  ];

  List<Widget> _timeFields() => [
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
      _buildLabel('Duration'),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final minutes in [1, 15, 30, 45, 60, 90])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(
                    minutes == 60
                        ? '1h'
                        : minutes == 90
                        ? '1.5h'
                        : '${minutes}m',
                  ),
                  selected: !_customDuration && _duration == minutes,
                  onSelected: (_) => setState(() {
                    _customDuration = false;
                    _durationController.text = '$minutes';
                    final end = _startMinutes + minutes;
                    _endTime = TimeOfDay(
                      hour: (end ~/ 60) % 24,
                      minute: end % 60,
                    );
                  }),
                ),
              ),
            ChoiceChip(
              label: const Text('Custom'),
              selected:
                  _customDuration ||
                  ![1, 15, 30, 45, 60, 90].contains(_duration),
              onSelected: (_) => setState(() => _customDuration = true),
            ),
          ],
        ),
      ),
      if (_customDuration || ![1, 15, 30, 45, 60, 90].contains(_duration)) ...[
        const SizedBox(height: 8),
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
      ],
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
    const SizedBox(height: 16),
    _buildValidationMessages(),
  ];

  List<Widget> _priorityFields() => [
    _buildPrioritySelector(),
    const SizedBox(height: 20),
    HabitExecutionSettings(
      priority: _priority,
      values: _executionSettings,
      enabled: !_isSaving,
      onChanged: (v) => setState(() => _executionSettings = v),
      onPermissionRequested: (key) {
        if (key == 'focusEnabled' || key == 'appLockEnabled') {
          _permissionRequested.addAll([
            'appLockEnabled',
            'antiInterventionEnabled',
          ]);
        } else {
          _permissionRequested.add(key);
        }
      },
    ),
  ];

  Widget _section(String title, List<Widget> fields) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: homeGlass,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: hdsInk,
          ),
        ),
        const SizedBox(height: 16),
        ...fields,
      ],
    ),
  );

  Future<void> _showSavedHabit(String action, String date) async {
    final persistence = ref.read(habitStorePersistenceProvider);
    await persistence.flush();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: homeGlass,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        icon: const Icon(
          Icons.check_circle_outline,
          color: Color(0xFF8FD9A6),
          size: 38,
        ),
        title: Text(action, textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _titleController.text.trim(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: hdsInk,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              date,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: hdsMuted),
            ),
          ],
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: homeOrange,
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: homeBackground,
    appBar: AppBar(
      backgroundColor: homeBackground,
      surfaceTintColor: homeBackground,
      foregroundColor: hdsInk,
      elevation: 0,
      title: const Text('Edit Habit'),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _section('Habit & category', _titleFields()),
                      const SizedBox(height: 12),
                      _section('Schedule', _scheduleFields()),
                      const SizedBox(height: 12),
                      _section('Time & duration', _timeFields()),
                      const SizedBox(height: 12),
                      _section('Priority & settings', _priorityFields()),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: _buildSaveButton(),
          ),
        ],
      ),
    ),
  );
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
              color: hdsSelected,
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
              color: hdsSelected,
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
                      if (isStart) {
                        _recurrenceStartDate = null;
                      } else {
                        _endDate = null;
                      }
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
      if (isStart) {
        _recurrenceStartDate = DateTime(picked.year, picked.month, picked.day);
      } else {
        _endDate = DateTime(picked.year, picked.month, picked.day);
      }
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
                      color: selected ? primaryColor : hdsField,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? primaryColor : hdsLine,
                      ),
                    ),
                    child: Text(
                      _weekdayLabels[index],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: selected ? homeBackground : hdsMuted,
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

  Widget _buildCategorySelector() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final category in <String>{..._categories, _category})
        ChoiceChip(
          label: Text(
            category,
            style: TextStyle(
              color: HabitPalette.foreground(category),
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          selected: _category == category,
          backgroundColor: HabitPalette.fill(category),
          selectedColor: HabitPalette.fill(category),
          disabledColor: HabitPalette.fill(category),
          checkmarkColor: HabitPalette.foreground(category),
          showCheckmark: true,
          elevation: 0,
          pressElevation: 0,
          side: BorderSide(
            color: _category == category
                ? HabitPalette.foreground(category)
                : hdsLine,
            width: _category == category ? 2 : 1,
          ),
          onSelected: _isSaving
              ? null
              : (_) => setState(() => _category = category),
        ),
    ],
  );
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
                  onTap: () async {
                    if (_priorityPermissionBusy || _isSaving) return;
                    final newlyHigh = priority == 'High' && _priority != 'High';
                    setState(() => _priority = priority);
                    if (!newlyHigh) return;
                    _priorityPermissionBusy = true;
                    _permissionRequested.addAll([
                      'appLockEnabled',
                      'antiInterventionEnabled',
                    ]);
                    try {
                      await requestHabitFeaturePermissions(context, {
                        'appLockEnabled': true,
                      });
                    } finally {
                      _priorityPermissionBusy = false;
                    }
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: selected ? hdsSelected : hdsField,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected ? color : hdsLine,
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
                            color: selected ? color : hdsMuted,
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
        return const Color(0xFFFF9C9F);

      case 'Medium':
        return const Color(0xFFD97706);

      case 'Low':
        return const Color(0xFF8FD9A6);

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
            color: selected ? hdsSelected : hdsField,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? primaryColor : hdsLine,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Text(
            mode,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: selected ? primaryColor : hdsMuted,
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
        color: hdsSelected,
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

              Text(
                '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
              ),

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
        color: const Color(0xFF48272C),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: messages.map((message) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              message,
              style: TextStyle(color: const Color(0xFFFFB4AB), fontSize: 13),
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
    if (_isSaving || _priorityPermissionBusy) return;
    if (!_validate()) return;

    final duration = _duration!;

    setState(() {
      _isSaving = true;
    });

    try {
      final requested = normalizeHabitSettings(_executionSettings, _priority);
      final previous = habitStore.executionSettingsFor(widget.habit);
      await requestHabitFeaturePermissions(context, {
        for (final key in [
          'reminderEnabled',
          'appLockEnabled',
          'antiInterventionEnabled',
        ])
          key:
              requested[key] == true &&
              previous[key] != true &&
              !_permissionRequested.contains(key),
      });
      if (!mounted) return;
      if (_priority == 'High' && FocusLockPlatform.supported) {
        final problem = await ref
            .read(focusLockPlatformProvider)
            .readinessProblem();
        if (!mounted) return;
        if (problem != null) {
          _showMessage(problem);
          return;
        }
      }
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
        await _showSavedHabit(
          'Habit updated',
          _formatDate(
            _repeat == 'Custom'
                ? (_recurrenceStartDate ?? widget.selectedDate)
                : widget.selectedDate,
          ),
        );
        if (mounted) Navigator.pop(context);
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
      await _showSavedHabit(
        'Habit updated',
        _formatDate(
          _repeat == 'Custom'
              ? (_recurrenceStartDate ?? widget.selectedDate)
              : widget.selectedDate,
        ),
      );
      if (mounted) Navigator.pop(context);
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
        color: hdsField,
        border: Border.all(color: hdsLine),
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
          foregroundColor: homeBackground,
          disabledBackgroundColor: hdsLine,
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
                  color: homeBackground,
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
