import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'widgets/habit_palette.dart';
import 'widgets/habit_wheel_time_picker.dart';

import 'package:flutter/material.dart';

import 'widgets/habit_execution_settings.dart';
import '../../auth/presentation/feature_permissions.dart';

import '../data/habit_store.dart';
import '../../schedule/data/schedule_conflict_engine.dart';
import '../../schedule/presentation/widgets/conflict_resolution_dialog.dart';

class CreateHabitScreen extends ConsumerStatefulWidget {
  final DateTime selectedDate;

  const CreateHabitScreen({super.key, required this.selectedDate});

  @override
  ConsumerState<CreateHabitScreen> createState() => _CreateHabitScreenState();
}

class _CreateHabitScreenState extends ConsumerState<CreateHabitScreen> {
  late final HabitStore habitStore = ref
      .read(habitStorePersistenceProvider)
      .store;

  static const Color primaryColor = HabitPalette.accent;

  final TextEditingController _titleController = TextEditingController();

  final TextEditingController _durationController = TextEditingController(
    text: '60',
  );

  final ScheduleConflictEngine _conflictEngine = ScheduleConflictEngine();

  late DateTime _startDate; // Selected schedule/conflict anchor
  DateTime? _recurrenceStartDate;
  DateTime? _endDate;

  String _category = 'Personal Growth';
  String _priority = 'Low';
  String _repeat = 'Once';
  String _scheduleMode = 'Duration';

  final Set<int> _selectedWeekdays = {};

  late TimeOfDay _startTime;
  late TimeOfDay _endTime;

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

    _startDate = DateTime(
      widget.selectedDate.year,
      widget.selectedDate.month,
      widget.selectedDate.day,
    );

    final now = DateTime.now();

    _startTime = TimeOfDay(hour: now.hour, minute: now.minute);

    // Default duration: 60 minutes.
    // Clamp it so the default schedule never crosses midnight.
    final startMinutes = now.hour * 60 + now.minute;

    final defaultDuration = startMinutes + 60 <= 1440
        ? 60
        : 1440 - startMinutes;

    _durationController.text = defaultDuration.toString();

    final endMinutes = startMinutes + defaultDuration;

    _endTime = TimeOfDay(
      hour: (endMinutes ~/ 60) % 24,
      minute: endMinutes % 60,
    );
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

    final calculated = _endMinutes - _startMinutes;

    if (calculated <= 0) {
      return null;
    }

    return calculated;
  }

  bool get _isPastDate {
    final now = DateTime.now();

    final today = DateTime(now.year, now.month, now.day);

    return _startDate.isBefore(today);
  }

  // Determine the effective schedule date.
  // If today's selected time has already passed,
  // roll forward to the next applicable date.
  DateTime get _effectiveStartDate {
    if (_repeat == 'Once') {
      return DateTime(_startDate.year, _startDate.month, _startDate.day);
    }
    final now = DateTime.now();
    final anchor =
        _recurrenceStartDate ?? DateTime(now.year, now.month, now.day);
    var candidate = DateTime(anchor.year, anchor.month, anchor.day);
    if (_selectedWeekdays.isNotEmpty) {
      while (!_selectedWeekdays.contains(candidate.weekday)) {
        candidate = DateTime(
          candidate.year,
          candidate.month,
          candidate.day + 1,
        );
      }
    }
    return candidate;
  }

  bool get _crossesMidnight {
    final duration = _duration;

    if (duration == null || duration <= 0) {
      return true;
    }

    return _startMinutes + duration > 1440;
  }

  List<Widget> _titleFields() => [
    const Text(
      'Habit name',
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: HabitPalette.ink,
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
          color: HabitPalette.ink,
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
        style: TextStyle(color: HabitPalette.muted, fontSize: 13),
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

  Future<void> _showSavedHabit(String action, String date) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        icon: const Icon(
          Icons.check_circle_outline,
          color: HabitPalette.green,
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
                color: HabitPalette.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              date,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: HabitPalette.muted),
            ),
          ],
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: HabitPalette.accent,
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  int _wizardStep = 0;
  static const _wizardTitles = [
    'Habit & category',
    'Schedule',
    'Time & duration',
    'Priority & settings',
    'Review',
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
      if (_endDate != null && _effectiveStartDate.isAfter(_endDate!)) {
        _showMessage('No selected weekday falls inside this date range.');
        return;
      }
    }
    if (_wizardStep == 2 &&
        (_duration == null || _duration! <= 0 || _crossesMidnight)) {
      _showMessage('Choose a valid time and duration within the same day.');
      return;
    }
    FocusScope.of(context).unfocus();
    if (_wizardStep < 4) setState(() => _wizardStep++);
  }

  void _previousWizardStep() {
    if (_isSaving || _wizardStep == 0) return;
    FocusScope.of(context).unfocus();
    setState(() => _wizardStep--);
  }

  String _summaryDate() => _repeat == 'Once'
      ? _formatDate(_effectiveStartDate)
      : '${_formatDate(_effectiveStartDate)}${_endDate == null ? '' : ' – ${_formatDate(_endDate!)}'}';
  List<Widget> _reviewFields() {
    final values = normalizeHabitSettings(_executionSettings, _priority);
    return [
      Text(
        _titleController.text.trim(),
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: HabitPalette.ink,
        ),
      ),
      const SizedBox(height: 14),
      for (final entry in <(String, String)>[
        ('Category', _category),
        ('Repeat', _repeat),
        ('Date', _summaryDate()),
        if (_repeat == 'Custom')
          (
            'Days',
            (List<int>.from(
              _selectedWeekdays,
            )..sort()).map((d) => _weekdayLabels[d - 1]).join(', '),
          ),
        ('Start time', _startTime.format(context)),
        ('Duration', '${_duration ?? 0} min'),
        if (_scheduleMode == 'End Time') ('End time', _endTime.format(context)),
        ('Priority', _priority),
        ('Reminder', values['reminderEnabled'] == true ? 'On' : 'Off'),
        ('Focus session', values['focusEnabled'] == true ? 'On' : 'Off'),
        ('App lock', values['appLockEnabled'] == true ? 'On' : 'Off'),
        (
          'Anti-intervention',
          values['focusEnabled'] == true ? 'Automatic' : 'Off',
        ),
      ])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  entry.$1,
                  style: const TextStyle(
                    color: HabitPalette.muted,
                    fontSize: 13,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  entry.$2,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 12),
      _buildValidationMessages(),
    ];
  }

  List<Widget> _wizardFields() => switch (_wizardStep) {
    0 => _titleFields(),
    1 => _scheduleFields(),
    2 => _timeFields(),
    3 => _priorityFields(),
    _ => _reviewFields(),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: HabitPalette.surface,
    appBar: AppBar(
      backgroundColor: HabitPalette.surface,
      surfaceTintColor: HabitPalette.surface,
      elevation: 0,
      foregroundColor: HabitPalette.ink,
      title: const Text('Create Habit'),
      leading: IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back),
        onPressed: _isSaving
            ? null
            : () {
                if (_wizardStep > 0) {
                  _previousWizardStep();
                } else {
                  Navigator.maybePop(context);
                }
              },
      ),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Column(
              children: [
                Text(
                  'Step ${_wizardStep + 1} of ${_wizardTitles.length}',
                  style: const TextStyle(
                    color: HabitPalette.muted,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: (_wizardStep + 1) / _wizardTitles.length,
                  minHeight: 5,
                  color: HabitPalette.accent,
                  backgroundColor: HabitPalette.line,
                  borderRadius: BorderRadius.circular(3),
                ),
                const SizedBox(height: 20),
                Text(
                  _wizardTitles[_wizardStep],
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                    color: HabitPalette.ink,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                key: ValueKey(_wizardStep),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 32)
                        .clamp(0.0, double.infinity)
                        .toDouble(),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _wizardFields(),
                      ),
                    ),
                  ),
                ),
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
                  child: _wizardStep == 4
                      ? _buildSaveButton()
                      : FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: HabitPalette.accent,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 15),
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
              color: const Color(0xFFFFDBA6),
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
    final now = DateTime.now();

    final today = DateTime(now.year, now.month, now.day);

    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate.isBefore(today) ? today : _startDate,
      firstDate: today,
      lastDate: DateTime(2100),
    );

    if (picked != null && mounted) {
      setState(() {
        _startDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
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
              color: const Color(0xFFFFDBA6),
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
                : HabitPalette.line,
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
            final isSelected = _priority == priority;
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
                      color: isSelected
                          ? const Color(0xFFFFDBA6)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected ? color : Colors.grey.shade200,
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
                            color: isSelected ? color : Colors.grey.shade700,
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
        return const Color(0xFF9F2029);
      case 'Medium':
        return const Color(0xFFD97706);
      case 'Low':
        return const Color(0xFF166837);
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
            color: selected ? const Color(0xFFFFDBA6) : Colors.white,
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
        color: const Color(0xFFFFDBA6),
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
    if (_repeat == 'Custom' &&
        _endDate != null &&
        _effectiveStartDate.isAfter(_endDate!)) {
      _showMessage('No selected weekday falls inside this date range.');
      return false;
    }
    final title = _titleController.text.trim();

    if (title.isEmpty) {
      _showMessage('Habit name is required.');
      return false;
    }

    if (_isPastDate) {
      _showMessage('You cannot create a habit for a past date.');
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

  Future<void> _saveHabit() async {
    if (_isSaving || _priorityPermissionBusy) return;

    if (!_validate()) return;

    final duration = _duration!;

    setState(() {
      _isSaving = true;
    });

    try {
      final requested = normalizeHabitSettings(_executionSettings, _priority);
      await requestHabitFeaturePermissions(context, {
        for (final key in [
          'reminderEnabled',
          'appLockEnabled',
          'antiInterventionEnabled',
        ])
          key: requested[key] == true && !_permissionRequested.contains(key),
      });
      if (!mounted) return;
      final title = _titleController.text.trim();

      final effectiveDate = _effectiveStartDate;

      final targetHabit = <String, dynamic>{
        'title': title,
        'category': _category,
        'duration': duration,
        'startHour': _startTime.hour,
        'startMinute': _startTime.minute,
        'priority': _priority,
        'completed': false,
        'repeat': _repeat,
        'startDate': _repeat == 'Custom' && _recurrenceStartDate == null
            ? null
            : habitStore.dateKey(
                _repeat == 'Custom' ? _recurrenceStartDate! : effectiveDate,
              ),
        'endDate': _repeat == 'Custom' && _endDate != null
            ? habitStore.dateKey(_endDate!)
            : null,
        'weekdays': _selectedWeekdays.toList(),
        'scheduleMode': _scheduleMode,
        'endHour': _endTime.hour,
        'endMinute': _endTime.minute,
      };

      // Conflict check is based on the effective date.
      final dailyHabits = List<Map<String, dynamic>>.from(
        habitStore.habitsForDate(effectiveDate),
      );

      final result = await _resolveConflict(
        targetHabit: targetHabit,
        proposedStartMinutes: _startMinutes,
        dailyHabits: dailyHabits,
      );

      if (!mounted || result == null) {
        return;
      }

      final resolvedStart = result.selectedStartMinutes ?? _startMinutes;

      final allowConflicts =
          result.action == ConflictResolutionAction.keepOriginal;

      final existingHabitProposals = result.approvedProposals.where((proposal) {
        return !identical(proposal.habit, targetHabit);
      }).toList();

      // Recalculate end-time metadata after time shifts.
      final resolvedEnd = resolvedStart + duration;

      final success = habitStore.applyScheduleTransaction(
        date: effectiveDate,
        targetTitle: title,
        targetCategory: _category,
        targetDuration: duration,
        targetStartMinutes: resolvedStart,
        targetPriority: _priority,
        executionSettings: normalizeHabitSettings(
          _executionSettings,
          _priority,
        ),
        proposals: existingHabitProposals,
        allowConflicts: allowConflicts,
        repeat: _repeat,
        startDate: _repeat == 'Custom' ? _recurrenceStartDate : effectiveDate,
        endDate: _repeat == 'Custom' ? _endDate : null,
        weekdays: _selectedWeekdays.toList(),
        scheduleMode: _scheduleMode,
        endHour: (resolvedEnd ~/ 60) % 24,
        endMinute: resolvedEnd % 60,
      );

      if (!success) {
        if (!mounted) return;

        _showMessage(
          'Schedule could not be applied. '
          'Please review the selected times.',
        );

        return;
      }

      if (mounted) {
        await _showSavedHabit('Habit created', _formatDate(effectiveDate));
        if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      if (!mounted) return;

      _showMessage('Failed to save habit: $e');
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
                'Save Habit',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
      ),
    );
  }
}
