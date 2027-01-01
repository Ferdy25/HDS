import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../accountability/domain/accountability.dart';
import '../../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../../../focus/data/focus_session_providers.dart';
import '../../../focus/domain/focus_session.dart';
import 'liquid_fill_container.dart';
import 'hds_dark_theme.dart' show homeBreakTheme;

typedef FolderHabit = Map<String, dynamic>;

int _start(FolderHabit h) =>
    (h['startHour'] as int) * 60 + (h['startMinute'] as int);

/// Back to front. Work on a copy, never reorder the store's occurrences.
List<FolderHabit> orderFolders(
  Iterable<FolderHabit> items,
  Map<String, AccountabilityStatus> statuses,
  DateTime date,
  DateTime now,
) {
  final minute = DateUtils.isSameDay(date, now)
      ? now.hour * 60 + now.minute
      : 0;
  int rank(FolderHabit h) {
    final status = statusFromMap(h, statuses);
    if (status == AccountabilityStatus.completed) return 0;
    if (AccountabilityPolicy.isActive(status)) return 4;
    if (!AccountabilityPolicy.isPending(status)) return 1;
    return _start(h) + (h['duration'] as int? ?? 0) >= minute ? 3 : 2;
  }

  return items.toList()..sort((a, b) {
    final byStatus = rank(a).compareTo(rank(b));
    if (byStatus != 0) return byStatus;
    final time = _start(b).compareTo(_start(a));
    return time == 0 ? a['id'].toString().compareTo(b['id'].toString()) : time;
  });
}

Color folderColor(FolderHabit h, AccountabilityStatus status) =>
    switch (status) {
      AccountabilityStatus.completed => folderDone,
      AccountabilityStatus.missed ||
      AccountabilityStatus.failed ||
      AccountabilityStatus.skipped => Colors.white,
      _ => switch (h['category']) {
        'Personal Growth' => folderPurple,
        'Health' => folderYellow,
        'Learning' => folderDark,
        'Work' || 'Productivity' => folderLime,
        'Daily Routine' => folderBlue,
        _ => folderPink,
      },
    };

double folderStep(BuildContext context) {
  final tablet = MediaQuery.sizeOf(context).width >= 600;
  final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
  return (tablet ? 60.0 : 52.0) * scale.clamp(1, 3);
}

String _time(int minute) =>
    '${(minute ~/ 60 % 24).toString().padLeft(2, "0")}:${(minute % 60).toString().padLeft(2, "0")}';

class HabitFolder extends ConsumerWidget {
  const HabitFolder({
    super.key,
    required this.habit,
    required this.date,
    required this.expanded,
    required this.onOpen,
    this.onMore,
    this.actions,
    this.busy = false,
    this.behind,
  });
  final FolderHabit habit;
  final DateTime date;
  final bool expanded, busy;
  final VoidCallback onOpen;
  final VoidCallback? onMore;
  final Widget? actions;
  final Color? behind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = statusFromMap(
      habit,
      ref.watch(accountabilityStatusesProvider).asData?.value ?? const {},
    );
    final active = AccountabilityPolicy.isActive(status);
    final done = status == AccountabilityStatus.completed;
    final id = habit['id'] as String;
    final planned = habit['duration'] as int? ?? 0;
    final title = habit['title']?.toString() ?? 'Habit';
    final category = habit['category']?.toString() ?? 'Other';
    final icon = switch (category) {
      'Health' => Icons.fitness_center,
      'Work' || 'Productivity' => Icons.computer,
      'Learning' => Icons.school_outlined,
      'Daily Routine' => Icons.track_changes,
      _ => Icons.menu_book_outlined,
    };
    final color = folderColor(habit, status);
    final dark = color == folderPurple || color == folderDark || done;
    final ink = status == AccountabilityStatus.failed
        ? folderError
        : dark
        ? Colors.white
        : homeBackground;
    final tablet = MediaQuery.sizeOf(context).width >= 600;
    final popup = actions != null;
    final duration = homeReducedMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 380);
    final period =
        '${_time(_start(habit))} – ${_time(_start(habit) + planned)}';
    final snapshot = active || done
        ? ref.watch(
                habitFocusProgressProvider.select((s) => s.asData?.value[id]),
              ) ??
              const <String, dynamic>{}
        : const <String, dynamic>{};
    final local = active
        ? ref.watch(activeFocusSessionProvider).asData?.value
        : null;
    final now = active
        ? ref.watch(focusProgressClockProvider).asData?.value ?? DateTime.now()
        : DateTime.now();
    final remote = active && snapshot['remoteView'] == true;
    final session = remote
        ? FocusSession(
            target: AccountabilityTarget(
              occurrenceId: id,
              habitId: habit['masterId']?.toString() ?? id,
              date: date,
              snapshot: snapshot,
            ),
            startedAt: AccountabilityPolicy.focusStartedAt(snapshot, now),
            deadline: AccountabilityPolicy.focusDeadline(snapshot, now),
            breakUntil: DateTime.tryParse(
              snapshot['focusBreakUntil']?.toString() ?? '',
            )?.toLocal(),
          )
        : local?.id == id
        ? local
        : null;
    final remaining = session?.remainingAt(now);
    final fraction = session == null || session.durationMinutes <= 0
        ? 1.0
        : planned <= 0
        ? (1 - session.progressAt(now)).clamp(0.0, 1.0).toDouble()
        : (1 -
                  ((snapshot['actualDurationMinutes'] as int? ?? 0) +
                          session.progressAt(now) * session.durationMinutes) /
                      planned)
              .clamp(0.0, 1.0)
              .toDouble();
    final label = active
        ? '${session?.isOnBreakAt(now) == true
              ? "Break"
              : session?.isExpiredAt(now) == true
              ? "Awaiting result"
              : "Active"}${remote ? " · synced" : ""}'
        : done
        ? 'Done'
        : accountabilityLabel(status);
    final size = tablet ? 15.0 : 13.0;
    final check = Semantics(
      checked: done,
      child: IconButton(
        tooltip: done ? 'Completed' : 'Completion options',
        color: ink,
        disabledColor: ink,
        onPressed: done || busy
            ? null
            : () async {
                if (session != null &&
                    !remote &&
                    session.isExpiredAt(DateTime.now())) {
                  final error = await ref
                      .read(focusSessionViewModelProvider)
                      .complete(session);
                  if (!context.mounted) return;
                  if (error != null) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(error)));
                  } else if (popup) {
                    Navigator.pop(context);
                  }
                } else if (!popup) {
                  onOpen();
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Completion is recorded when your focus timer finishes.',
                      ),
                    ),
                  );
                }
              },
        icon: AnimatedSwitcher(
          duration: duration,
          child: Icon(
            done ? Icons.check_circle : Icons.circle_outlined,
            key: ValueKey(done),
            size: 24,
          ),
        ),
      ),
    );
    Widget heading(bool large) => Text(
      title,
      maxLines: large ? null : 1,
      overflow: large ? null : TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: large ? (tablet ? 30 : 25) : (tablet ? 18 : 15),
        height: 1.22,
        fontWeight: FontWeight.w700,
        decoration: done ? TextDecoration.lineThrough : null,
        decorationColor: ink,
      ),
    );
    Widget detail(IconData glyph, String key, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(glyph, color: ink, size: size + 4),
          const SizedBox(width: 9),
          Expanded(child: Text(key)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    final store = ref.watch(habitStorePersistenceProvider).store;
    final settings = expanded
        ? store.executionSettingsFor(habit)
        : const <String, dynamic>{};
    final dateLabel = MaterialLocalizations.of(context).formatShortDate(date);
    final line = Text(
      period,
      style: TextStyle(fontSize: size - 1, height: 1.2),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final body = DefaultTextStyle(
      style: TextStyle(
        fontFamily: 'Poppins',
        color: ink,
        fontSize: size,
        height: 1.35,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          expanded ? 6 : 0,
          6,
          expanded ? 12 : 0,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: folderStep(context),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: Colors.white,
                    child: Icon(
                      icon,
                      size: 18,
                      color: status == AccountabilityStatus.failed
                          ? ink
                          : homeBackground,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: expanded
                        ? Text(
                            '$category  /  $label',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          )
                        : LayoutBuilder(
                            builder: (ctx, box) =>
                                box.maxWidth >
                                    MediaQuery.textScalerOf(ctx).scale(212)
                                ? Row(
                                    children: [
                                      Expanded(child: heading(false)),
                                      line,
                                    ],
                                  )
                                : Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [heading(false), line],
                                  ),
                          ),
                  ),
                  check,
                  if (popup)
                    IconButton(
                      tooltip: 'Close',
                      color: ink,
                      onPressed: busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ),
            if (expanded) ...[
              Padding(
                padding: const EdgeInsets.only(right: 11, top: 5, bottom: 10),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runSpacing: 6,
                  spacing: 10,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        heading(true),
                        const SizedBox(height: 3),
                        Text(period),
                      ],
                    ),
                    if (remaining != null)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${(fraction * 100).round()}%',
                            style: TextStyle(
                              fontSize: tablet ? 26 : 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text('${(remaining.inSeconds / 60).ceil()} min left'),
                        ],
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  children: [
                    detail(
                      Icons.calendar_today_outlined,
                      'Schedule',
                      '${habit["isOccurrence"] == true ? "Recurring" : "Once"} · $dateLabel',
                    ),
                    detail(
                      Icons.timer_outlined,
                      'Duration',
                      planned % 60 == 0 && planned > 0
                          ? '${planned ~/ 60} h'
                          : '$planned min',
                    ),
                    if (snapshot['completionType'] == 'small_step')
                      detail(
                        Icons.spa_outlined,
                        'Small Step',
                        '${snapshot["actualDurationMinutes"] ?? 0} / $planned min',
                      ),
                    detail(
                      Icons.flag_outlined,
                      'Priority',
                      habit['priority']?.toString() ?? 'Low',
                    ),
                    detail(
                      Icons.notifications_none,
                      'Reminder',
                      store.reminderEnabledFor(habit) ? 'On' : 'Off',
                    ),
                    detail(
                      Icons.timelapse,
                      'Focus session',
                      settings['focusEnabled'] == true ? 'On' : 'Off',
                    ),
                    detail(
                      Icons.lock_outline,
                      'App Lock',
                      settings['appLockEnabled'] == true ? 'On' : 'Off',
                    ),
                  ],
                ),
              ),
              if (popup) ...[
                const SizedBox(height: 18),
                if (active &&
                    session != null &&
                    !remote &&
                    !session.highPriority &&
                    !session.isExpiredAt(now))
                  _BreakControl(
                    session: session,
                    paused: session.isOnBreakAt(now),
                    accent: dark ? Colors.white : color,
                  ),
                Theme(
                  data: Theme.of(context).copyWith(
                    textTheme: Theme.of(context).textTheme.apply(
                      fontFamily: 'Poppins',
                      bodyColor: ink,
                      displayColor: ink,
                    ),
                    outlinedButtonTheme: OutlinedButtonThemeData(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ink,
                        backgroundColor: dark
                            ? const Color(0xff444547)
                            : const Color(0x30ffffff),
                        side: BorderSide.none,
                      ),
                    ),
                  ),
                  child: actions!,
                ),
              ],
            ] else
              const SizedBox(height: 22),
          ],
        ),
      ),
    );
    final surface = LiquidFillContainer(
      fraction: fraction,
      vertical: true,
      track: Colors.transparent,
      fill: active ? color : Colors.transparent,
      radius: 22,
      animateWave: active,
      child: popup ? SingleChildScrollView(child: body) : body,
    );
    final paper = active
        ? (dark ? const Color(0xFF29282A) : const Color(0xFFE9EADC)).withValues(
            alpha: popup
                ? 1
                : behind == null
                ? .92
                : .76,
          )
        : color;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: AnimatedContainer(
        duration: duration,
        color: paper,
        child: popup
            ? surface
            : Semantics(
                label: '$title, $label, $period',
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onOpen,
                  onLongPress: onMore,
                  child: surface,
                ),
              ),
      ),
    );
  }
}

class _BreakControl extends ConsumerWidget {
  const _BreakControl({
    required this.session,
    required this.paused,
    required this.accent,
  });
  final FocusSession session;
  final bool paused;
  final Color accent;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filled(
          style: IconButton.styleFrom(
            backgroundColor: folderDark,
            foregroundColor: accent,
            minimumSize: const Size.square(48),
          ),
          tooltip: paused ? 'Resume focus' : 'Pause focus',
          icon: Icon(paused ? Icons.play_arrow : Icons.pause, size: 25),
          onPressed: () async {
            final vm = ref.read(focusSessionViewModelProvider);
            final stopped = DateTime.now();
            String? error;
            if (paused) {
              error = await vm.resume(session);
            } else {
              final choices = await vm.availableBreaks(session, stopped);
              if (!context.mounted) return;
              if (choices.isEmpty) {
                error = 'No break fits before the next habit.';
              } else {
                final minutes = await showDialog<int>(
                  context: context,
                  builder: (ctx) => Theme(
                    data: homeBreakTheme(ctx),
                    child: AlertDialog(
                      title: const Text('Take a break'),
                      elevation: 0,
                      surfaceTintColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      content: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final m in choices)
                            FilledButton.tonal(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xffd9eba1),
                                foregroundColor: const Color(0xff20351f),
                              ),
                              onPressed: () => Navigator.pop(ctx, m),
                              child: Text('$m min'),
                            ),
                        ],
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ),
                );
                if (minutes == null || !context.mounted) return;
                error = await vm.pause(
                  session,
                  minutes: minutes,
                  stoppedAt: stopped,
                );
              }
            }
            if (!context.mounted) return;
            if (error == null) {
              Navigator.pop(context);
            } else {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(error)));
            }
          },
        ),
        Text(paused ? 'Resume' : 'Pause'),
      ],
    ),
  );
}
