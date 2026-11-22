
import 'package:flutter/material.dart';

import '../../data/schedule_conflict_engine.dart';

enum ConflictResolutionAction {
  acceptSuggestion,
  chooseAnotherTime,
  keepOriginal,
}

class ConflictResolutionResult {
  final ConflictResolutionAction action;
  final int? selectedStartMinutes;
  final List<ScheduleChangeProposal> approvedProposals;

  const ConflictResolutionResult({
    required this.action,
    this.selectedStartMinutes,
    this.approvedProposals = const [],
  });
}

class ConflictResolutionDialog extends StatefulWidget {
  final Map<String, dynamic> targetHabit;
  final int proposedStartMinutes;
  final ConflictAnalysis analysis;
  final List<Map<String, dynamic>> dailyHabits;

  const ConflictResolutionDialog({
    super.key,
    required this.targetHabit,
    required this.proposedStartMinutes,
    required this.analysis,
    this.dailyHabits = const [],
  });

  @override
  State<ConflictResolutionDialog> createState() =>
      _ConflictResolutionDialogState();
}

class _ConflictResolutionDialogState
    extends State<ConflictResolutionDialog> {
  static const Color primaryColor = Color(0xFF7256CB);

  final ScheduleConflictEngine _engine =
      ScheduleConflictEngine();

  late int _targetStartMinutes;
  late List<_EditableProposal> _editableProposals;

  @override
  void initState() {
    super.initState();

    _targetStartMinutes = widget.proposedStartMinutes;

    // Filter target habit from the initial proposals.
    // The target is represented separately in the planner.
    _editableProposals = widget.analysis.proposals
        .where((proposal) => !_isTarget(proposal.habit))
        .map(
          (proposal) => _EditableProposal(
            proposal: proposal,
            selected: true,
            startMinutes: proposal.proposedStartMinutes,
          ),
        )
        .toList();

    _refreshCascadeCandidates();
  }

  // --------------------------------------------------
  // TIME HELPERS
  // --------------------------------------------------

  String formatMinutes(int minutes) {
    final hour = (minutes ~/ 60) % 24;
    final minute = minutes % 60;

    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  TimeOfDay toTimeOfDay(int minutes) {
    return TimeOfDay(
      hour: (minutes ~/ 60) % 24,
      minute: minutes % 60,
    );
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

  Future<int?> pickTime(int currentMinutes) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: toTimeOfDay(currentMinutes),
    );

    if (picked == null) return null;

    return picked.hour * 60 + picked.minute;
  }

  // --------------------------------------------------
  // HABIT IDENTITY
  // --------------------------------------------------

  bool _sameHabit(
    Map<String, dynamic> a,
    Map<String, dynamic> b,
  ) {
    final idA = a['id']?.toString();
    final idB = b['id']?.toString();

    // IDs are definitive when both habits have IDs.
    if (idA != null && idB != null) {
      return idA == idB;
    }

    // Same reference.
    if (identical(a, b)) return true;

    // A newly-created target may be copied during
    // simulation before it receives a persistent ID.
    final titleA = a['title']?.toString();
    final titleB = b['title']?.toString();

    final categoryA = a['category']?.toString();
    final categoryB = b['category']?.toString();

    final durationA = a['duration'];
    final durationB = b['duration'];

    final priorityA = a['priority']?.toString();
    final priorityB = b['priority']?.toString();

    if (titleA == null ||
        titleB == null ||
        categoryA == null ||
        categoryB == null ||
        durationA == null ||
        durationB == null) {
      return false;
    }

    return titleA == titleB &&
        categoryA == categoryB &&
        durationA == durationB &&
        priorityA == priorityB;
  }

  bool _isTarget(Map<String, dynamic> habit) {
    return _sameHabit(habit, widget.targetHabit);
  }

  _EditableProposal? _proposalForHabit(
    Map<String, dynamic> habit,
  ) {
    for (final item in _editableProposals) {
      if (_sameHabit(item.proposal.habit, habit)) {
        return item;
      }
    }

    return null;
  }

  bool _hasProposalForHabit(
    Map<String, dynamic> habit,
  ) {
    return _proposalForHabit(habit) != null;
  }

  // --------------------------------------------------
  // PROPOSAL HELPERS
  // --------------------------------------------------

  List<ScheduleChangeProposal> get _selectedProposals {
    return _editableProposals
        .where((item) => item.selected)
        .map(
          (item) => ScheduleChangeProposal(
            habit: item.proposal.habit,
            originalStartMinutes:
                item.proposal.originalStartMinutes,
            proposedStartMinutes: item.startMinutes,
          ),
        )
        .toList();
  }

  int? _selectedStartForHabit(
    Map<String, dynamic> habit,
  ) {
    final item = _proposalForHabit(habit);

    if (item != null && item.selected) {
      return item.startMinutes;
    }

    return null;
  }

  int _startForHabit(
    Map<String, dynamic> habit,
  ) {
    final proposed = _selectedStartForHabit(habit);

    if (proposed != null) {
      return proposed;
    }

    return _engine.getStartMinutes(habit);
  }

  int get _effectiveTargetStart {
    final targetProposal =
        _proposalForHabit(widget.targetHabit);

    if (targetProposal != null &&
        targetProposal.selected) {
      return targetProposal.startMinutes;
    }

    return _targetStartMinutes;
  }

  // --------------------------------------------------
  // SIMULATION
  // --------------------------------------------------

  List<Map<String, dynamic>> get _simulatedSchedule {
    return _engine.buildSimulatedSchedule(
      dailyHabits: widget.dailyHabits,
      targetHabit: widget.targetHabit,
      targetStartMinutes: _effectiveTargetStart,
      proposals: _selectedProposals,
    );
  }

  List<ScheduleConflict> get _liveConflicts {
    return _engine.detectScheduleConflicts(
      simulatedSchedule: _simulatedSchedule,
    );
  }

  // --------------------------------------------------
  // CASCADE DISCOVERY
  // --------------------------------------------------

  void _refreshCascadeCandidates() {
    final simulated = _simulatedSchedule;

    final liveConflicts =
        _engine.detectScheduleConflicts(
      simulatedSchedule: simulated,
    );

    final affectedHabits =
        <Map<String, dynamic>>[];

    // Collect all habits involved in current conflicts.
    for (final conflict in liveConflicts) {
      affectedHabits.add(conflict.habit);

      if (conflict.conflictingHabit != null) {
        affectedHabits.add(
          conflict.conflictingHabit!,
        );
      }
    }

    // Deduplicate the affected list.
    final uniqueAffectedHabits =
        <Map<String, dynamic>>[];

    for (final habit in affectedHabits) {
      final duplicate = uniqueAffectedHabits.any(
        (existing) => _sameHabit(existing, habit),
      );

      if (!duplicate) {
        uniqueAffectedHabits.add(habit);
      }
    }

    // Generate cascade proposals.
    for (final habit in uniqueAffectedHabits) {
      // Target habit is handled separately.
      if (_isTarget(habit)) continue;

      // Do not duplicate an existing proposal.
      if (_hasProposalForHabit(habit)) continue;

      final originalStart =
          _engine.getStartMinutes(habit);

      final duration = habit['duration'] as int;

      // Build occupied schedule excluding the habit
      // we are attempting to move.
      final occupied = simulated.where(
        (other) => !_sameHabit(other, habit),
      ).toList();

      final suggestedStart =
          _engine.findAvailableSlot(
        duration: duration,
        occupiedHabits: occupied,
        startingSearchMinutes: originalStart + 15,
      );

      if (suggestedStart == null ||
          suggestedStart == originalStart) {
        continue;
      }

      _editableProposals.add(
        _EditableProposal(
          proposal: ScheduleChangeProposal(
            habit: habit,
            originalStartMinutes: originalStart,
            proposedStartMinutes: suggestedStart,
          ),
          selected: false,
          startMinutes: suggestedStart,
          cascadeCandidate: true,
        ),
      );
    }
  }

  void _onProposalChanged() {
    _refreshCascadeCandidates();

    if (mounted) {
      setState(() {});
    }
  }

  // --------------------------------------------------
  // VALIDATION
  // --------------------------------------------------

  bool _validateSelectedSchedule() {
    final simulated = _simulatedSchedule;

    // Validate time boundaries.
    for (final habit in simulated) {
      final start = _engine.getStartMinutes(habit);
      final end = _engine.getEndMinutes(habit);

      if (start < 0 ||
          end > 1440 ||
          end <= start) {
        return false;
      }
    }

    // No overlapping intervals allowed.
    return _engine.detectScheduleConflicts(
      simulatedSchedule: simulated,
    ).isEmpty;
  }

  // --------------------------------------------------
  // TARGET TIME
  // --------------------------------------------------

  Future<void> chooseTargetTime() async {
    final picked = await pickTime(
      _effectiveTargetStart,
    );

    if (picked == null || !mounted) return;

    Navigator.of(context).pop(
      ConflictResolutionResult(
        action:
            ConflictResolutionAction.chooseAnotherTime,
        selectedStartMinutes: picked,
      ),
    );
  }

  // --------------------------------------------------
  // UI HELPERS
  // --------------------------------------------------

  Widget _buildPriorityBadge(String priority) {
    final color = priorityColor(priority);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        priority.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 11,
        letterSpacing: 0.6,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  // --------------------------------------------------
  // LIVE CONFLICT LIST
  // --------------------------------------------------

  Widget _buildLiveConflictItem(
    ScheduleConflict conflict,
  ) {
    final habitA = conflict.habit;
    final habitB = conflict.conflictingHabit;

    if (habitB == null) {
      return const SizedBox.shrink();
    }

    final startA =
        _engine.getStartMinutes(habitA);

    final endA =
        _engine.getEndMinutes(habitA);

    final startB =
        _engine.getStartMinutes(habitB);

    final endB =
        _engine.getEndMinutes(habitB);

    final overlapDuration =
        conflict.overlapEnd -
        conflict.overlapStart;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F7FC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.grey.shade200,
        ),
      ),
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  habitA['title']?.toString() ??
                      'Habit',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              _buildPriorityBadge(
                habitA['priority']?.toString() ??
                    'Medium',
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${formatMinutes(startA)} – '
            '${formatMinutes(endA)}',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.sync_alt_rounded,
                size: 16,
                color: Colors.red,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  habitB['title']?.toString() ??
                      'Habit',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              _buildPriorityBadge(
                habitB['priority']?.toString() ??
                    'Medium',
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${formatMinutes(startB)} – '
            '${formatMinutes(endB)}',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '$overlapDuration minutes overlap',
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFFC62828),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // PROPOSAL CARD
  // --------------------------------------------------

  Widget _buildProposalCard(int index) {
    final item = _editableProposals[index];
    final proposal = item.proposal;
    final habit = proposal.habit;

    final priority =
        habit['priority']?.toString() ??
        'Medium';

    final title =
        habit['title']?.toString() ??
        'Habit';

    final originalStart =
        proposal.originalStartMinutes;

    final originalEnd =
        originalStart + proposal.duration;

    final newStart = item.startMinutes;
    final newEnd = newStart + proposal.duration;

    final isTarget = _isTarget(habit);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: item.selected
            ? const Color(0xFFE8F5E9)
            : item.cascadeCandidate
                ? const Color(0xFFFFF8E1)
                : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: item.selected
              ? Colors.green.shade200
              : item.cascadeCandidate
                  ? Colors.amber.shade300
                  : Colors.grey.shade300,
        ),
      ),
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Checkbox(
                value: item.selected,
                onChanged: (value) {
                  setState(() {
                    item.selected =
                        value ?? false;
                  });

                  _onProposalChanged();
                },
                activeColor: primaryColor,
              ),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              _buildPriorityBadge(priority),
            ],
          ),
          Padding(
            padding:
                const EdgeInsets.only(left: 12),
            child: Text(
              item.cascadeCandidate
                  ? 'New cascade conflict'
                  : isTarget
                      ? 'New habit'
                      : 'Existing habit',
              style: TextStyle(
                fontSize: 11,
                color: Colors.grey.shade600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding:
                const EdgeInsets.only(left: 12),
            child: Text(
              'Original: '
              '${formatMinutes(originalStart)} – '
              '${formatMinutes(originalEnd)}',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade600,
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (item.selected)
            Padding(
              padding:
                  const EdgeInsets.only(left: 12),
              child: InkWell(
                onTap: () async {
                  final picked = await pickTime(
                    item.startMinutes,
                  );

                  if (picked == null ||
                      !mounted) {
                    return;
                  }

                  setState(() {
                    item.startMinutes = picked;
                  });

                  _onProposalChanged();
                },
                borderRadius:
                    BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius:
                        BorderRadius.circular(10),
                    border: Border.all(
                      color:
                          Colors.green.shade200,
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.access_time_rounded,
                        size: 17,
                        color: Colors.green,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${formatMinutes(newStart)} – '
                          '${formatMinutes(newEnd)}',
                          style: const TextStyle(
                            fontWeight:
                                FontWeight.w700,
                            color:
                                Color(0xFF166534),
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.edit_outlined,
                        size: 16,
                        color: Colors.green,
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Padding(
              padding:
                  const EdgeInsets.only(left: 12),
              child: Text(
                'Suggested: '
                '${formatMinutes(newStart)} – '
                '${formatMinutes(newEnd)}',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade700,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Padding(
            padding:
                const EdgeInsets.only(left: 12),
            child: Text(
              '${proposal.duration} minutes · '
              'Duration preserved',
              style: TextStyle(
                fontSize: 11,
                color: item.selected
                    ? Colors.green.shade800
                    : Colors.grey.shade600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // TARGET CARD
  // --------------------------------------------------

  Widget _buildTargetCard() {
    final target = widget.targetHabit;

    final title =
        target['title']?.toString() ??
        'Habit';

    final priority =
        target['priority']?.toString() ??
        'Medium';

    final duration =
        target['duration'] as int;

    final end =
        _effectiveTargetStart + duration;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0ECFF),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          const Text(
            'NEW HABIT',
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w700,
              color: primaryColor,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              _buildPriorityBadge(priority),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${formatMinutes(_effectiveTargetStart)} – '
            '${formatMinutes(end)}',
            style: const TextStyle(
              fontSize: 13,
              color: primaryColor,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '$duration minutes',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade700,
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // VALIDATION MESSAGE
  // --------------------------------------------------

  Widget _buildValidationMessage(
    bool valid,
  ) {
    final conflicts = _liveConflicts;

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: valid
            ? const Color(0xFFE8F5E9)
            : const Color(0xFFFFEBEE),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          Icon(
            valid
                ? Icons.check_circle_outline
                : Icons.warning_amber_rounded,
            color:
                valid ? Colors.green : Colors.red,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              valid
                  ? 'The simulated schedule has no '
                      'overlapping intervals.'
                  : '${conflicts.length} conflict(s) '
                      'remain in the simulated schedule. '
                      'Select or adjust additional '
                      'habits to resolve them.',
              style: TextStyle(
                fontSize: 12,
                color: valid
                    ? Colors.green.shade800
                    : Colors.red.shade800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // BUILD
  // --------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final valid = _validateSelectedSchedule();
    final conflicts = _liveConflicts;

    return Dialog(
      insetPadding:
          const EdgeInsets.symmetric(horizontal: 20),
      shape: RoundedRectangleBorder(
        borderRadius:
            BorderRadius.circular(24),
      ),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment:
                CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color:
                          const Color(0xFFFFF3E0),
                      borderRadius:
                          BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      color:
                          Color(0xFFD97706),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Schedule Planner',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Choose which habits to reschedule. '
                'New conflicts will appear as you change times.',
                style: TextStyle(
                  color: Colors.grey.shade700,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),

              _buildTargetCard(),

              const SizedBox(height: 18),

              _sectionTitle('LIVE CONFLICTS'),

              const SizedBox(height: 10),

              if (conflicts.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color:
                        const Color(0xFFE8F5E9),
                    borderRadius:
                        BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'No conflicts detected in the '
                    'current simulation.',
                    style: TextStyle(
                      color: Colors.green,
                      fontSize: 12,
                    ),
                  ),
                )
              else
                ...conflicts.map(
                  _buildLiveConflictItem,
                ),

              const SizedBox(height: 18),

              _sectionTitle(
                'RESCHEDULING OPTIONS',
              ),

              const SizedBox(height: 10),

              if (_editableProposals.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color:
                        const Color(0xFFFFF3E0),
                    borderRadius:
                        BorderRadius.circular(16),
                  ),
                  child: const Text(
                    'No rescheduling proposals are available.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFF92400E),
                    ),
                  ),
                )
              else
                ...List.generate(
                  _editableProposals.length,
                  _buildProposalCard,
                ),

              _buildValidationMessage(valid),

              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: valid
                      ? () {
                          Navigator.of(context).pop(
                            ConflictResolutionResult(
                              action:
                                  ConflictResolutionAction
                                      .acceptSuggestion,
                              selectedStartMinutes:
                                  _effectiveTargetStart,
                              approvedProposals:
                                  _selectedProposals,
                            ),
                          );
                        }
                      : null,
                  style:
                      ElevatedButton.styleFrom(
                    backgroundColor:
                        primaryColor,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor:
                        Colors.grey.shade300,
                    elevation: 0,
                    padding:
                        const EdgeInsets.symmetric(
                      vertical: 14,
                    ),
                    shape:
                        RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    _selectedProposals.isEmpty
                        ? 'Confirm Schedule'
                        : 'Approve Selected Changes',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 10),

              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: chooseTargetTime,
                  style:
                      OutlinedButton.styleFrom(
                    foregroundColor:
                        primaryColor,
                    padding:
                        const EdgeInsets.symmetric(
                      vertical: 14,
                    ),
                    shape:
                        RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Change New Habit Time',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 10),

              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).pop(
                      const ConflictResolutionResult(
                        action:
                            ConflictResolutionAction
                                .keepOriginal,
                      ),
                    );
                  },
                  child: const Text(
                    'Keep Original Schedule',
                    style: TextStyle(
                      color: Colors.grey,
                    ),
                  ),
                ),
              ),

              Center(
                child: TextButton(
                  onPressed: () =>
                      Navigator.of(context).pop(),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(
                      color: Colors.grey,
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

// --------------------------------------------------
// EDITABLE PROPOSAL
// --------------------------------------------------

class _EditableProposal {
  final ScheduleChangeProposal proposal;
  bool selected;
  int startMinutes;
  final bool cascadeCandidate;

  _EditableProposal({
    required this.proposal,
    required this.selected,
    required this.startMinutes,
    this.cascadeCandidate = false,
  });
}
