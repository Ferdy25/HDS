
class ScheduleConflict {
  final Map<String, dynamic> habit;
  final Map<String, dynamic>? conflictingHabit;
  final int overlapStart;
  final int overlapEnd;

  const ScheduleConflict({
    required this.habit,
    this.conflictingHabit,
    required this.overlapStart,
    required this.overlapEnd,
  });

  int get overlapDuration => overlapEnd - overlapStart;
}

class ScheduleChangeProposal {
  final Map<String, dynamic> habit;
  final int originalStartMinutes;
  final int proposedStartMinutes;

  const ScheduleChangeProposal({
    required this.habit,
    required this.originalStartMinutes,
    required this.proposedStartMinutes,
  });

  int get duration => habit['duration'] as int;

  int get proposedEndMinutes =>
      proposedStartMinutes + duration;
}

class ConflictAnalysis {
  final bool hasConflict;
  final List<ScheduleConflict> conflicts;
  final List<ScheduleChangeProposal> proposals;
  final bool targetHabitNeedsRescheduling;

  const ConflictAnalysis({
    required this.hasConflict,
    required this.conflicts,
    required this.proposals,
    required this.targetHabitNeedsRescheduling,
  });

  bool get hasSuggestion => proposals.isNotEmpty;
}

class ScheduleConflictEngine {
  static const int minutesPerDay = 1440;
  static const int searchInterval = 15;

  // --------------------------------------------------
  // PRIORITY
  // --------------------------------------------------

  int priorityRank(String? priority) {
    switch (priority) {
      case 'High':
        return 3;
      case 'Medium':
        return 2;
      case 'Low':
        return 1;
      default:
        return 2;
    }
  }

  // --------------------------------------------------
  // TIME HELPERS
  // --------------------------------------------------

  int getStartMinutes(Map<String, dynamic> habit) {
    return (habit['startHour'] as int) * 60 +
        (habit['startMinute'] as int);
  }

  int getEndMinutes(Map<String, dynamic> habit) {
    return getStartMinutes(habit) +
        (habit['duration'] as int);
  }

  Map<String, dynamic> copyWithStart(
    Map<String, dynamic> habit,
    int startMinutes,
  ) {
    return {
      ...habit,
      'startHour': startMinutes ~/ 60,
      'startMinute': startMinutes % 60,
    };
  }

  bool overlaps(
    int startA,
    int endA,
    int startB,
    int endB,
  ) {
    return startA < endB && startB < endA;
  }

  // --------------------------------------------------
  // HABIT IDENTITY
  // --------------------------------------------------

  bool sameHabit(
    Map<String, dynamic> a,
    Map<String, dynamic> b,
  ) {
    final idA = a['id']?.toString();
    final idB = b['id']?.toString();

    if (idA != null && idB != null) {
      return idA == idB;
    }

    return identical(a, b);
  }

  // --------------------------------------------------
  // BASIC CONFLICT DETECTION
  // --------------------------------------------------

  List<ScheduleConflict> detectConflicts({
    required int proposedStartMinutes,
    required int targetDuration,
    required List<Map<String, dynamic>> dailyHabits,
    Map<String, dynamic>? targetHabit,
  }) {
    final proposedEnd =
        proposedStartMinutes + targetDuration;

    final conflicts = <ScheduleConflict>[];

    for (final habit in dailyHabits) {
      if (targetHabit != null &&
          sameHabit(habit, targetHabit)) {
        continue;
      }

      final existingStart = getStartMinutes(habit);
      final existingEnd = getEndMinutes(habit);

      if (!overlaps(
        proposedStartMinutes,
        proposedEnd,
        existingStart,
        existingEnd,
      )) {
        continue;
      }

      final overlapStart =
          proposedStartMinutes > existingStart
              ? proposedStartMinutes
              : existingStart;

      final overlapEnd =
          proposedEnd < existingEnd
              ? proposedEnd
              : existingEnd;

      conflicts.add(
        ScheduleConflict(
          habit: habit,
          overlapStart: overlapStart,
          overlapEnd: overlapEnd,
        ),
      );
    }

    conflicts.sort((a, b) {
      return priorityRank(
        b.habit['priority']?.toString(),
      ).compareTo(
        priorityRank(
          a.habit['priority']?.toString(),
        ),
      );
    });

    return conflicts;
  }

  // --------------------------------------------------
  // CASCADING / SIMULATION CONFLICT DETECTION
  //
  // This method evaluates the ENTIRE simulated schedule.
  // It does not automatically change any real habit.
  // --------------------------------------------------

  List<ScheduleConflict> detectScheduleConflicts({
    required List<Map<String, dynamic>> simulatedSchedule,
  }) {
    final conflicts = <ScheduleConflict>[];

    for (var i = 0; i < simulatedSchedule.length; i++) {
      final habitA = simulatedSchedule[i];

      final startA = getStartMinutes(habitA);
      final endA = getEndMinutes(habitA);

      for (var j = i + 1; j < simulatedSchedule.length; j++) {
        final habitB = simulatedSchedule[j];

        if (sameHabit(habitA, habitB)) {
          continue;
        }

        final startB = getStartMinutes(habitB);
        final endB = getEndMinutes(habitB);

        if (!overlaps(
          startA,
          endA,
          startB,
          endB,
        )) {
          continue;
        }

        final overlapStart =
            startA > startB ? startA : startB;

        final overlapEnd =
            endA < endB ? endA : endB;

        conflicts.add(
          ScheduleConflict(
            habit: habitA,
            conflictingHabit: habitB,
            overlapStart: overlapStart,
            overlapEnd: overlapEnd,
          ),
        );
      }
    }

    return conflicts;
  }

  // --------------------------------------------------
  // SIMULATION SCHEDULE
  //
  // Creates a temporary schedule using proposals.
  // Original habits are NOT modified.
  // --------------------------------------------------

  List<Map<String, dynamic>> buildSimulatedSchedule({
    required List<Map<String, dynamic>> dailyHabits,
    required Map<String, dynamic> targetHabit,
    required int targetStartMinutes,
    required List<ScheduleChangeProposal> proposals,
  }) {
    final simulated = <Map<String, dynamic>>[];

    for (final habit in dailyHabits) {
      var startMinutes = getStartMinutes(habit);

      final matchingProposal = proposals.where(
        (proposal) => sameHabit(proposal.habit, habit),
      );

      if (matchingProposal.isNotEmpty) {
        startMinutes =
            matchingProposal.first.proposedStartMinutes;
      }

      simulated.add(
        copyWithStart(habit, startMinutes),
      );
    }

    // The target is not necessarily in the original store.
    final targetAlreadyExists = simulated.any(
      (habit) => sameHabit(habit, targetHabit),
    );

    if (targetAlreadyExists) {
      final index = simulated.indexWhere(
        (habit) => sameHabit(habit, targetHabit),
      );

      simulated[index] = copyWithStart(
        simulated[index],
        targetStartMinutes,
      );
    } else {
      simulated.add(
        copyWithStart(
          targetHabit,
          targetStartMinutes,
        ),
      );
    }

    return simulated;
  }

  // --------------------------------------------------
  // CASCADE VALIDATION
  //
  // Evaluates the schedule after user-selected changes.
  // This is the method the interactive planner will use.
  // --------------------------------------------------

  List<ScheduleConflict> analyzeSimulatedSchedule({
    required List<Map<String, dynamic>> dailyHabits,
    required Map<String, dynamic> targetHabit,
    required int targetStartMinutes,
    required List<ScheduleChangeProposal> proposals,
  }) {
    final simulatedSchedule = buildSimulatedSchedule(
      dailyHabits: dailyHabits,
      targetHabit: targetHabit,
      targetStartMinutes: targetStartMinutes,
      proposals: proposals,
    );

    return detectScheduleConflicts(
      simulatedSchedule: simulatedSchedule,
    );
  }

  // --------------------------------------------------
  // FREE SLOT SEARCH
  //
  // Searches against the provided occupied schedule.
  // The schedule passed here should be the SIMULATED
  // schedule when used by the cascading planner.
  // --------------------------------------------------

  int? findAvailableSlot({
    required int duration,
    required List<Map<String, dynamic>> occupiedHabits,
    required int startingSearchMinutes,
    Map<String, dynamic>? excludedHabit,
  }) {
    if (duration <= 0 || duration > minutesPerDay) {
      return null;
    }

    final start = startingSearchMinutes.clamp(
      0,
      minutesPerDay,
    );

    bool isAvailable(int candidate) {
      if (candidate < 0 ||
          candidate + duration > minutesPerDay) {
        return false;
      }

      for (final habit in occupiedHabits) {
        if (excludedHabit != null &&
            sameHabit(habit, excludedHabit)) {
          continue;
        }

        final existingStart = getStartMinutes(habit);
        final existingEnd = getEndMinutes(habit);

        if (overlaps(
          candidate,
          candidate + duration,
          existingStart,
          existingEnd,
        )) {
          return false;
        }
      }

      return true;
    }

    // Search forward first.
    for (
      var candidate = start;
      candidate + duration <= minutesPerDay;
      candidate += searchInterval
    ) {
      if (isAvailable(candidate)) {
        return candidate;
      }
    }

    // Then search earlier in the day.
    for (
      var candidate = 0;
      candidate < start;
      candidate += searchInterval
    ) {
      if (candidate + duration > start) {
        continue;
      }

      if (isAvailable(candidate)) {
        return candidate;
      }
    }

    return null;
  }

  // --------------------------------------------------
  // INITIAL ANALYSIS
  //
  // Generates initial candidate proposals.
  // The planner will later allow users to modify these
  // and dynamically discover cascade conflicts.
  // --------------------------------------------------

  ConflictAnalysis analyze({
    required Map<String, dynamic> targetHabit,
    required int proposedStartMinutes,
    required List<Map<String, dynamic>> dailyHabits,
  }) {
    final targetDuration =
        targetHabit['duration'] as int;

    final conflicts = detectConflicts(
      proposedStartMinutes: proposedStartMinutes,
      targetDuration: targetDuration,
      dailyHabits: dailyHabits,
      targetHabit: targetHabit,
    );

    if (conflicts.isEmpty) {
      return const ConflictAnalysis(
        hasConflict: false,
        conflicts: [],
        proposals: [],
        targetHabitNeedsRescheduling: false,
      );
    }

    final targetPriority = priorityRank(
      targetHabit['priority']?.toString(),
    );

    final lowerPriorityConflicts = conflicts.where(
      (conflict) {
        return priorityRank(
              conflict.habit['priority']?.toString(),
            ) <
            targetPriority;
      },
    ).toList();

    final equalOrHigherConflicts = conflicts.where(
      (conflict) {
        return priorityRank(
              conflict.habit['priority']?.toString(),
            ) >=
            targetPriority;
      },
    ).toList();

    final proposals = <ScheduleChangeProposal>[];

    // --------------------------------------------------
    // Target needs to move if it conflicts with a habit
    // having equal or higher priority.
    // --------------------------------------------------

    if (equalOrHigherConflicts.isNotEmpty) {
      final occupied = dailyHabits.where(
        (habit) => !sameHabit(habit, targetHabit),
      ).toList();

      final suggestedStart = findAvailableSlot(
        duration: targetDuration,
        occupiedHabits: occupied,
        startingSearchMinutes:
            proposedStartMinutes + searchInterval,
      );

      if (suggestedStart != null &&
          suggestedStart != proposedStartMinutes) {
        proposals.add(
          ScheduleChangeProposal(
            habit: targetHabit,
            originalStartMinutes: proposedStartMinutes,
            proposedStartMinutes: suggestedStart,
          ),
        );
      }

      return ConflictAnalysis(
        hasConflict: true,
        conflicts: conflicts,
        proposals: proposals,
        targetHabitNeedsRescheduling: true,
      );
    }

    // --------------------------------------------------
    // Target is higher priority.
    // Generate candidate proposals for lower priority
    // existing habits. These are suggestions ONLY.
    // --------------------------------------------------

    final occupiedHabits = <Map<String, dynamic>>[
      ...dailyHabits.where(
        (habit) => !sameHabit(habit, targetHabit),
      ),
    ];

    // Reserve the new target's proposed time.
    occupiedHabits.add(
      copyWithStart(
        targetHabit,
        proposedStartMinutes,
      ),
    );

    // Lowest priority gets first consideration.
    lowerPriorityConflicts.sort((a, b) {
      return priorityRank(
        a.habit['priority']?.toString(),
      ).compareTo(
        priorityRank(
          b.habit['priority']?.toString(),
        ),
      );
    });

    for (final conflict in lowerPriorityConflicts) {
      final habit = conflict.habit;
      final originalStart = getStartMinutes(habit);
      final duration = habit['duration'] as int;

      final suggestedStart = findAvailableSlot(
        duration: duration,
        occupiedHabits: occupiedHabits,
        startingSearchMinutes:
            originalStart + searchInterval,
        excludedHabit: habit,
      );

      if (suggestedStart == null) {
        continue;
      }

      if (suggestedStart == originalStart) {
        continue;
      }

      proposals.add(
        ScheduleChangeProposal(
          habit: habit,
          originalStartMinutes: originalStart,
          proposedStartMinutes: suggestedStart,
        ),
      );

      // Reserve the candidate proposal in this analysis.
      occupiedHabits.add(
        copyWithStart(
          habit,
          suggestedStart,
        ),
      );
    }

    return ConflictAnalysis(
      hasConflict: true,
      conflicts: conflicts,
      proposals: proposals,
      targetHabitNeedsRescheduling: false,
    );
  }
}
