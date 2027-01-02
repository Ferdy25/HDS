import 'hds_dark_theme.dart' show hdsDarkTheme;
import 'habit_folder.dart';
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
import '../../../habits/presentation/widgets/habit_form_revision.dart';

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

  String? _extractedId;
  final _folderAnchors = <String, GlobalKey>{};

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
    'Delete' => const Color(0xFFFF686B),
    'Edit' => const Color(0xFFAE96F7),
    _ => folderYellow,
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
    final result = await Navigator.push<HabitSavedResult>(
      context,
      MaterialPageRoute<HabitSavedResult>(
        builder: (context) => Theme(
          data: hdsDarkTheme(context).copyWith(textTheme: hdsDarkTheme(context).textTheme.apply(fontFamily: 'Poppins')),
          child: EditHabitScreen(
            habit: draft,
            selectedDate: widget.selectedDate,
            occurrenceOnly: scope == "today",
          ),
        ),
      ),
    );
    if (!mounted || result == null) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await showHabitSavedOnHome(context, result);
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
            ink: const Color(0xFF141517),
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
                                : const Color(0xFFD4D9D7),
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
              ink: const Color(0xFF141517),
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
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Container(
            key: ValueKey('home-swipe-$label'),
            width: 66,
            height: 66,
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
                  Icon(icon, color: homeBackground, size: 18),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: homeBackground,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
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
              ink: const Color(0xFF141517),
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

  @override
  Widget build(BuildContext context) {
    final statuses =
        ref.watch(accountabilityStatusesProvider).asData?.value ??
        const <String, AccountabilityStatus>{};
    final date = widget.selectedDate;
    final sortedHabits = orderFolders(
      habitStore.habitsForDate(date),
      statuses,
      date,
      DateTime.now(),
    );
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

    final ids = sortedHabits.map((h) => h['id'].toString()).toSet();
    _folderAnchors.removeWhere((id, _) => id != _extractedId && !ids.contains(id));
    final front = sortedHabits.last;
    final step = folderStep(context);
    final motion = homeReducedMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 390);
    return SlidableAutoCloseBehavior(
      child: Stack(
        children: [
          if (sortedHabits.length > 1)
            Positioned.fill(
              top: step * (sortedHabits.length - 1),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    color: folderColor(
                      sortedHabits[sortedHabits.length - 2],
                      statusFromMap(
                        sortedHabits[sortedHabits.length - 2],
                        statuses,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          for (final (index, habit) in sortedHabits.indexed)
            AnimatedPadding(
              key: ValueKey('folder-${habit['id']}'),
              duration: motion,
              curve: Curves.easeInOutCubic,
              padding: EdgeInsets.only(top: step * index),
              child: Builder(
                builder: (anchor) {
                  final expanded = identical(habit, front);
                  final id = habit['id'].toString();
                  final sourceKey = _folderAnchors.putIfAbsent(id, GlobalKey.new);
                  Rect? rect() {
                    final render = sourceKey.currentContext?.findRenderObject();
                    return render is RenderBox && render.attached && render.hasSize
                        ? render.localToGlobal(Offset.zero) & render.size : null;
                  }
                  Future<void> open() async {
                    if (_extractedId != null) return;
                    final source = rect();
                    final detailKey = GlobalKey();
                    Size? detailSize() {
                      final render = detailKey.currentContext?.findRenderObject();
                      return render is RenderBox && render.attached && render.hasSize ? render.size : null;
                    }
                    setState(() => _extractedId = id);
                    try {
                      await showHabitActionMenu(
                        context, ref, habit, date,
                        origin: source,
                        returnOrigin: rect,
                        detailSize: detailSize,
                        folder: (ctx, actions, busy) => SafeArea(
                          child: Center(child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 536),
                              child: Material(key: detailKey, type: MaterialType.transparency,
                                child: HabitFolder(
                                  habit: habit, date: date, expanded: true,
                                  actions: actions, busy: busy, onOpen: open,
                                ),
                              ),
                            ),
                          )),
                        ),
                      );
                    } finally {
                      if (mounted) setState(() => _extractedId = null);
                    }
                  }

                  return AnimatedSize(
                    duration: motion,
                    alignment: Alignment.topCenter,
                    curve: Curves.easeInOutCubic,
                    child: LayoutBuilder(
                      builder: (ctx, constraints) => _HomeSwipeRow(
                        key: ValueKey(habit["id"]),
                        startActionPane: ActionPane(
                          motion: const DrawerMotion(),
                          extentRatio: (74 / constraints.maxWidth)
                              .clamp(.15, .40)
                              .toDouble(),
                          children: [
                            buildActionButton(
                              backgroundColor: _actionColor('Edit'),
                              icon: Icons.edit,
                              label: 'Edit',
                              onPressed: () => handleEditHabit(habit),
                            ),
                          ],
                        ),
                        endActionPane: ActionPane(
                          motion: const DrawerMotion(),
                          extentRatio: (148 / constraints.maxWidth)
                              .clamp(.30, .75)
                              .toDouble(),
                          children: [
                            buildActionButton(
                              backgroundColor: _actionColor('Archive'),
                              icon: Icons.archive_outlined,
                              label: 'Archive',
                              onPressed: () => archiveHabit(habit),
                            ),
                            buildActionButton(
                              backgroundColor: _actionColor('Delete'),
                              icon: Icons.delete_outline,
                              label: 'Delete',
                              onPressed: () => deleteHabit(habit),
                            ),
                          ],
                        ),

                        child: Visibility(
                          key: sourceKey,
                          visible: _extractedId != id,
                          maintainSize: true,
                          maintainAnimation: true,
                          maintainState: true,
                          child: HabitFolder(
                          habit: habit,
                          date: date,
                          expanded: expanded,
                          onOpen: open,
                          onMore: () => _accessibleActions(habit),
                          behind: index == 0
                              ? null
                              : folderColor(
                                  sortedHabits[index - 1],
                                  statusFromMap(
                                    sortedHabits[index - 1],
                                    statuses,
                                  ),
                                ),
                        ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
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
