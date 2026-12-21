import '../../../focus/domain/focus_session.dart';
import 'hds_dark_theme.dart' show hdsDarkTheme;
import '../../../habits/presentation/widgets/habit_palette.dart';
import 'liquid_fill_container.dart';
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

  IconData getCategoryIcon(String category) => switch (category) {
    'Health' => Icons.fitness_center,
    'Daily Routine' => Icons.track_changes,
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

  Future<T?> _modal<T>(Widget Function(BuildContext) builder) {
    final reduced = homeReducedMotion(context);
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: const Color(0x8C000000),
      transitionDuration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 225),
      pageBuilder: (dialogContext, animation, secondary) => SafeArea(
        child: Center(
          child: Dialog(
            backgroundColor: const Color(0xFF25272A),
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 16,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 390),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: builder(dialogContext),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (context, animation, secondary, child) =>
          FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: .96, end: 1).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
              child: child,
            ),
          ),
    );
  }

  Color _actionColor(String action) => switch (action) {
    'Delete' => const Color(0xFFC51D25),
    'Edit' => const Color(0xFF76B5F4),
    _ => homeOrange,
  };
  IconData _actionIcon(String action) => switch (action) {
    'Delete' => Icons.delete_outline,
    'Edit' => Icons.edit_outlined,
    _ => Icons.archive_outlined,
  };
  Widget _heading(String action, String title, String message) => Column(
    children: [
      CircleAvatar(
        backgroundColor: const Color(0xFF393A3D),
        foregroundColor: _actionColor(action),
        child: Icon(_actionIcon(action)),
      ),
      const SizedBox(height: 9),
      Text(
        title,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFFD0D0D0), fontSize: 13),
      ),
    ],
  );
  Widget _button(
    String label,
    Color background,
    VoidCallback onPressed, {
    Color ink = Colors.white,
  }) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: ink,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
      onPressed: onPressed,
      child: Text(label, textAlign: TextAlign.center),
    ),
  );

  Future<void> handleEditHabit(Map<String, dynamic> habit) async {
    if (!mounted) {
      return;
    }
    final masterId = recurringMasterId(habit);
    final repeated = habit['isOccurrence'] == true && masterId != null;
    final scope = repeated ? await chooseRecurringScope('Edit') : 'single';
    if (!mounted || scope == null) {
      return;
    }
    if (!repeated) {
      final ok = await showConfirmationDialog(
        title: 'Edit ${habit["title"]}?',
        message: 'Review the details before saving.',
        confirmLabel: 'Edit',
      );
      if (!mounted || !ok) {
        return;
      }
    }
    final live = ref.read(activeFocusSessionProvider).asData?.value;
    if (live != null &&
        (live.id == habit['id'] ||
            (scope == 'series' && live.target.habitId == masterId))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Finish the active session before editing.'),
        ),
      );
      return;
    }
    final draft = Map<String, dynamic>.from(habit);
    if (scope == 'series') {
      final master = habitStore.recurringHabits
          .where((item) => item['id'] == masterId)
          .firstOrNull;
      if (master == null) {
        return;
      }
      draft
        ..clear()
        ..addAll(master)
        ..['id'] = habit['id']
        ..['masterId'] = masterId
        ..['isOccurrence'] = true;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Theme(
          data: hdsDarkTheme(context),
          child: EditHabitScreen(
            habit: draft,
            selectedDate: widget.selectedDate,
            occurrenceOnly: scope == "today",
          ),
        ),
      ),
    );
  }

  Future<bool> showConfirmationDialog({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final result = await _modal<bool>(
      (c) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _heading(confirmLabel, title, message),
          const SizedBox(height: 20),
          _button(
            confirmLabel == 'Edit' ? 'Continue to edit' : '$confirmLabel habit',
            _actionColor(confirmLabel),
            () => Navigator.pop(c, true),
            ink: confirmLabel == 'Delete'
                ? Colors.white
                : const Color(0xFF141517),
          ),
          const SizedBox(height: 8),
          _button(
            'Cancel',
            const Color(0xFF393A3D),
            () => Navigator.pop(c, false),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<String?> chooseRecurringScope(String action) async {
    var scope = 'today';
    return _modal<String>(
      (c) => StatefulBuilder(
        builder: (context, setLocal) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _heading(
              action,
              '$action habit',
              'Which occurrence do you want to ${action.toLowerCase()}?',
            ),
            const SizedBox(height: 12),
            for (final option in ['today', 'series']) ...[
              Material(
                color: scope == option
                    ? const Color(0xFF414143)
                    : const Color(0xFF303134),
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setLocal(() => scope = option),
                  child: Semantics(
                    selected: scope == option,
                    button: true,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            scope == option
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            color: scope == option
                                ? _actionColor(action)
                                : const Color(0xFFA5A5A5),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  option == 'today'
                                      ? 'Today only'
                                      : 'All occurrences',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  option == 'today'
                                      ? 'Only the selected occurrence'
                                      : 'Entire habit series',
                                  style: const TextStyle(
                                    color: Color(0xFFD0D0D0),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            _button(
              'Continue',
              _actionColor(action),
              () => Navigator.pop(c, scope),
              ink: action == 'Delete' ? Colors.white : const Color(0xFF141517),
            ),
            const SizedBox(height: 5),
            _button('Cancel', const Color(0xFF393A3D), () => Navigator.pop(c)),
          ],
        ),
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

  bool _actionBusy = false;
  Future<void> archiveHabit(Map<String, dynamic> habit) =>
      _mutateHabit(habit, archive: true);
  Future<void> deleteHabit(Map<String, dynamic> habit) =>
      _mutateHabit(habit, archive: false);

  Future<void> _mutateHabit(
    Map<String, dynamic> habit, {
    required bool archive,
  }) async {
    if (_actionBusy || !mounted) {
      return;
    }
    _actionBusy = true;
    final date = widget.selectedDate;
    final persistence = ref.read(habitStorePersistenceProvider);
    final action = archive ? 'Archive' : 'Delete';
    try {
      final masterId = recurringMasterId(habit);
      final recurring = habit['isOccurrence'] == true && masterId != null;
      final scope = recurring ? await chooseRecurringScope(action) : 'today';
      if (scope == null || !mounted) {
        return;
      }
      final title = habit['title']?.toString() ?? 'Habit';
      final label = scope == 'series'
          ? 'all occurrences'
          : 'the selected occurrence (${MaterialLocalizations.of(context).formatMediumDate(date)})';
      final confirmed = await showConfirmationDialog(
        title: '$action $title?',
        message:
            '$action $label. ${archive ? 'Archived habits are available from Home.' : 'Review this action before confirming. This cannot be undone.'}',
        confirmLabel: action,
      );
      if (!confirmed || !mounted) {
        return;
      }
      final live = ref.read(activeFocusSessionProvider).asData?.value;
      if (live != null &&
          (live.id == habit['id'] ||
              (scope == 'series' && live.target.habitId == masterId))) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Finish the active session first.')),
        );
        return;
      }
      if (archive) {
        if (scope == 'series' && masterId != null) {
          habitStore.archiveRecurringHabit(masterId);
        } else {
          habitStore.archiveHabit(habit, date);
        }
      } else {
        if (scope == 'series' && masterId != null) {
          habitStore.deleteRecurringHabit(masterId);
        } else {
          habitStore.deleteHabit(habit, date: date);
        }
      }
      await persistence.flush();
      if (habitStore.habitsForDate(date).any((h) => h['id'] == habit['id'])) {
        throw StateError(
          'Habit operation did not remove the selected occurrence',
        );
      }
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$title ${archive ? 'archived' : 'deleted'}.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to confirm that the change was saved. Reopen this workspace before trying again.',
            ),
          ),
        );
      }
    } finally {
      _actionBusy = false;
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
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 18),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _accessibleActions(Map<String, dynamic> habit) async {
    final action = await _modal<String>(
      (c) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _heading(
            'Edit',
            habit['title']?.toString() ?? 'Habit',
            'Habit actions',
          ),
          const SizedBox(height: 12),
          for (final action in ['Edit', 'Archive', 'Delete']) ...[
            _button(
              action,
              _actionColor(action),
              () => Navigator.pop(c, action),
              ink: action == 'Delete' ? Colors.white : const Color(0xFF141517),
            ),
            const SizedBox(height: 8),
          ],
          _button('Cancel', const Color(0xFF393A3D), () => Navigator.pop(c)),
        ],
      ),
    );
    if (!mounted) {
      return;
    }
    switch (action) {
      case 'Edit':
        await handleEditHabit(habit);
        break;
      case 'Archive':
        await archiveHabit(habit);
        break;
      case 'Delete':
        await deleteHabit(habit);
        break;
      default:
        break;
    }
  }

  Color _liquid(String category) => switch (category) {
    'Work' => const Color(0xFF245E85),
    'Personal Growth' => const Color(0xFF226747),
    'Daily Routine' || 'Learning' => const Color(0xFF604095),
    'Health' => const Color(0xFF27654F),
    _ => HabitPalette.foreground(category),
  };
  Color _categoryIconColor(String category) => switch (category) {
    'Work' => const Color(0xFF76B5F4),
    'Personal Growth' || 'Health' => const Color(0xFFBCE5C9),
    'Daily Routine' || 'Learning' => const Color(0xFFC9B8F4),
    _ => HabitPalette.fill(category),
  };

  Widget buildHabitCard({
    required Map<String, dynamic> habit,
    required bool isLast,
    required WidgetRef ref,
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
    final localSession = ref.watch(activeFocusSessionProvider).asData?.value;
    final mirror =
        snapshot['remoteView'] == true && AccountabilityPolicy.isActive(status);
    final running = mirror
        ? FocusSession(
            target: AccountabilityTarget(
              occurrenceId: id!,
              habitId: habit['masterId']?.toString() ?? id,
              date: widget.selectedDate,
              snapshot: snapshot,
            ),
            startedAt: AccountabilityPolicy.focusStartedAt(
              snapshot,
              DateTime.now(),
            ),
            deadline: AccountabilityPolicy.focusDeadline(
              snapshot,
              DateTime.now(),
            ),
            breakUntil: DateTime.tryParse(
              snapshot['focusBreakUntil']?.toString() ?? '',
            )?.toLocal(),
          )
        : localSession;
    final live = running != null && running.id == id;
    final now = live
        ? (ref.watch(focusProgressClockProvider).asData?.value ??
              DateTime.now())
        : DateTime.now();
    final measured = live
        ? actual + running.progressAt(now) * running.durationMinutes
        : actual.toDouble();
    final active = AccountabilityPolicy.isActive(status);
    final completed = status == AccountabilityStatus.completed;
    final failed = status == AccountabilityStatus.failed;
    final missed = status == AccountabilityStatus.missed;
    final skipped = status == AccountabilityStatus.skipped;
    final light = failed || missed || skipped;
    final category = habit['category']?.toString() ?? 'Other';
    final color = _liquid(category);
    final ink = failed
        ? const Color(0xFFC51D25)
        : light
        ? const Color(0xFF252525)
        : completed
        ? const Color(0xFFA5A5A5)
        : Colors.white;
    final double? fraction = completed
        ? 1.0
        : light
        ? 0.0
        : planned <= 0
        ? null
        : active
        ? (1 - measured / planned).clamp(0.0, 1.0).toDouble()
        : 1.0;
    final statusLabel = completed
        ? 'Done'
        : active
        ? mirror
              ? (running!.isOnBreakAt(now)
                    ? 'Break · synced'
                    : running.isExpiredAt(now)
                    ? 'Awaiting result'
                    : 'Active · synced')
              : 'Active'
        : AccountabilityPolicy.isPending(status)
        ? 'Pending'
        : accountabilityLabel(status);
    final priorityLabel = habit['priority'] == 'High' ? 'High' : 'Low';
    final timeLabel = active ? ' remaining' : '';
    final fractionLabel = fraction == null
        ? ''
        : ', ${(fraction * 100).round()} percent$timeLabel';
    final habitTitle = habit['title']?.toString() ?? 'Habit';
    final start = TimeOfDay(
      hour: habit['startHour'] as int,
      minute: habit['startMinute'] as int,
    );
    final end = calculateEndTime(start, planned);
    final timingInk = failed ? const Color(0xFFFF777B) : Colors.white;
    final nodeColor = failed
        ? const Color(0xFFC51D25)
        : completed
        ? const Color(0xFF6FB787)
        : active
        ? homeOrange
        : missed || skipped
        ? const Color(0xFFA5A5A5)
        : _categoryIconColor(category);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (!isLast)
            Positioned(
              left: 55,
              top: 25,
              bottom: -24,
              width: 2,
              child: CustomPaint(painter: _TimelineDashPainter()),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 45,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatTime(start),
                        style: TextStyle(
                          color: timingInk,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        formatTime(end),
                        style: TextStyle(
                          color: failed ? timingInk : const Color(0xFFB9B9B9),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: 22,
                height: 59,
                child: Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    Positioned(
                      top: 17,
                      child: Container(
                        width: 17,
                        height: 17,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: active || completed || failed
                              ? nodeColor
                              : homeBackground,
                          border: Border.all(color: nodeColor, width: 1.4),
                        ),
                        child: completed
                            ? const Icon(
                                Icons.check,
                                size: 12,
                                color: Color(0xFF174B2A),
                              )
                            : failed
                            ? const Icon(
                                Icons.close,
                                size: 12,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: _HomeSwipeRow(
                  key: ValueKey(id),
                  startActionPane: ActionPane(
                    motion: const DrawerMotion(),
                    extentRatio: .29,
                    children: [
                      buildActionButton(
                        backgroundColor: const Color(0xFF245E85),
                        icon: Icons.edit,
                        label: 'Edit',
                        onPressed: () => handleEditHabit(habit),
                      ),
                    ],
                  ),
                  endActionPane: ActionPane(
                    motion: const DrawerMotion(),
                    extentRatio: .58,
                    children: [
                      buildActionButton(
                        backgroundColor: const Color(0xFF9E4100),
                        icon: Icons.archive_outlined,
                        label: 'Archive',
                        onPressed: () => archiveHabit(habit),
                      ),
                      buildActionButton(
                        backgroundColor: const Color(0xFFC51D25),
                        icon: Icons.delete_outline,
                        label: 'Delete',
                        onPressed: () => deleteHabit(habit),
                      ),
                    ],
                  ),
                  child: LiquidFillContainer(
                    fraction: light || completed ? 0 : fraction ?? 1,
                    track: completed
                        ? const Color(0xFF343536)
                        : light
                        ? Colors.white
                        : const Color(0xFF242C38),
                    fill: color,
                    highlight: Color.lerp(color, Colors.white, .07),
                    animateWave: active && fraction != null,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () => showHabitActionMenu(
                          context,
                          this.ref,
                          habit,
                          widget.selectedDate,
                        ),
                        onLongPress: () => _accessibleActions(habit),
                        child: Semantics(
                          label:
                              '$habitTitle, $category, $statusLabel, $planned minutes, $priorityLabel priority$fractionLabel',
                          onLongPress: () => _accessibleActions(habit),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 59),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 17,
                                  backgroundColor: failed
                                      ? const Color(0xFFF8D6D9)
                                      : completed
                                      ? const Color(0xFF4A5750)
                                      : _categoryIconColor(category),
                                  child: Icon(
                                    failed
                                        ? Icons.track_changes
                                        : getCategoryIcon(category),
                                    size: 20,
                                    color: failed
                                        ? ink
                                        : completed
                                        ? const Color(0xFFB9C8BD)
                                        : color,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        habit['title']?.toString() ?? 'Habit',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: ink,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          decoration: completed
                                              ? TextDecoration.lineThrough
                                              : null,
                                          decorationColor: ink,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '$category · $statusLabel',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: ink,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (fraction != null) ...[
                                  const SizedBox(width: 5),
                                  Text(
                                    '${(fraction * 100).round()}%',
                                    style: TextStyle(
                                      color: ink,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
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
          color: homeGlass,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Column(
          children: [
            Icon(Icons.event_note_rounded, size: 36, color: Color(0xFFB7B7B7)),
            SizedBox(height: 10),
            Text(
              'No habits scheduled for this day.',
              style: TextStyle(color: Color(0xFFD0D0D0), fontSize: 13),
            ),
          ],
        ),
      );
    }

    return SlidableAutoCloseBehavior(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...List.generate(sortedHabits.length, (index) {
            return Consumer(
              key: ValueKey(sortedHabits[index]['id']),
              builder: (context, ref, _) => buildHabitCard(
                habit: sortedHabits[index],
                isLast: index == sortedHabits.length - 1,
                ref: ref,
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _TimelineDashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF777779)
      ..strokeWidth = 1.4;
    for (double y = 0; y < size.height; y += 7) {
      canvas.drawLine(
        Offset(size.width / 2, y),
        Offset(size.width / 2, (y + 4).clamp(0.0, size.height).toDouble()),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TimelineDashPainter oldDelegate) => false;
}

// Non-destructive reveal with outside-tap closure, independent of habit actions.
class _HomeSwipeRow extends StatefulWidget {
  const _HomeSwipeRow({
    super.key,
    required this.startActionPane,
    required this.endActionPane,
    required this.child,
  });
  final ActionPane startActionPane;
  final ActionPane endActionPane;
  final Widget child;
  @override
  State<_HomeSwipeRow> createState() => _HomeSwipeRowState();
}

class _HomeSwipeRowState extends State<_HomeSwipeRow>
    with SingleTickerProviderStateMixin {
  late final SlidableController _controller = SlidableController(this);
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TapRegion(
    onTapOutside: (_) {
      if (_controller.ratio != 0) {
        _controller.close(
          duration: homeReducedMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 230),
        );
      }
    },
    child: Slidable(
      controller: _controller,
      groupTag: 'hds-home-habits',
      closeOnScroll: true,
      startActionPane: widget.startActionPane,
      endActionPane: widget.endActionPane,
      child: widget.child,
    ),
  );
}
