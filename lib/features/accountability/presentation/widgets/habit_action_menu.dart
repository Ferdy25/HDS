import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/accountability.dart';
import '../viewmodels/accountability_viewmodel.dart';
import '../../../focus/data/focus_lock_platform.dart';
import '../../../auth/presentation/feature_permissions.dart';
import '../../../focus/data/focus_session_providers.dart';
import '../../../focus/presentation/focus_lock_settings.dart';
import '../../../home/presentation/widgets/hds_dark_theme.dart';

Future<void> showHabitActionMenu(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> habit,
  DateTime date,
) async {
  final platform = ref.read(focusLockPlatformProvider);
  final vm = ref.read(accountabilityViewModelProvider);
  final target = AccountabilityTarget.fromHabit(habit, date);
  var status = await vm.repository.readStatus(target);
  if (!context.mounted) return;
  final now = DateTime.now();
  if (AccountabilityPolicy.isPending(status) &&
      AccountabilityPolicy.isDue(target, now)) {
    status = AccountabilityStatus.missed;
  }
  final pending = AccountabilityPolicy.isPending(status);
  final canRecover =
      status == AccountabilityStatus.missed &&
      AccountabilityPolicy.canRecover(target, now);
  final high = target.highPriority;
  final settings = vm.persistence.store.executionSettingsFor(habit);
  final raw = await ref
      .read(focusSessionViewModelProvider)
      .readProgress(target.occurrenceId);
  if (!context.mounted) return;
  final actual = raw['actualDurationMinutes'] as int? ?? 0;
  final original = habit['duration'] as int? ?? 0;
  final remaining = original - actual;
  final partial =
      !high &&
      status == AccountabilityStatus.completed &&
      raw['completionType'] == 'small_step' &&
      remaining > 0 &&
      actual > 0 &&
      AccountabilityPolicy.sameDay(target.date, now);
  if (status == AccountabilityStatus.completed && !partial) return;
  var busy = false;
  String? error;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: homeBackground,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    showDragHandle: true,
    builder: (sheetContext) => Theme(
      data: hdsDarkTheme(sheetContext),
      child: StatefulBuilder(
        builder: (context, setState) {
          Future<void> execute(AccountabilityAction action) async {
            if (busy) return;
            if (high &&
                [
                  AccountabilityAction.reschedule,
                  AccountabilityAction.skip,
                  AccountabilityAction.completeDirect,
                ].contains(action)) {
              return;
            }
            setState(() {
              busy = true;
              error = null;
            });
            try {
              if (FocusLockPlatform.supported &&
                  (high || settings['appLockEnabled'] == true) &&
                  (action == AccountabilityAction.start ||
                      action == AccountabilityAction.recover)) {
                await requestAppLockAccess(context, platform);
                if (!context.mounted) return;
                final problem = await platform.readinessProblem();
                if (problem != null) {
                  if (context.mounted) setState(() => error = problem);
                  return;
                }
              }
              int? minutes;
              if (!context.mounted) return;
              if (action == AccountabilityAction.reschedule) {
                final picked = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay(
                    hour: habit['startHour'] as int,
                    minute: habit['startMinute'] as int,
                  ),
                );
                if (picked == null || !context.mounted) return;
                minutes = picked.hour * 60 + picked.minute;
              }
              if (action == AccountabilityAction.skip) {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Skip habit?'),
                    content: const Text(
                      'Only this occurrence will be skipped.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Skip'),
                      ),
                    ],
                  ),
                );
                if (ok != true || !context.mounted) return;
              }
              final result = await vm.perform(
                target,
                action,
                startMinutes: minutes,
              );
              if (!context.mounted) return;
              if (result == null) {
                Navigator.pop(sheetContext);
                return;
              }
              setState(() => error = result);
            } catch (e) {
              if (context.mounted) {
                setState(
                  () => error = 'Unable to update habit. Check its schedule or permissions.',
                );
              }
            } finally {
              if (context.mounted) setState(() => busy = false);
            }
          }

          Future<void> smallStep(
            int minutes, {
            bool fullRemaining = false,
          }) async {
            if (busy || high) return;
            setState(() {
              busy = true;
              error = null;
            });
            try {
              if (FocusLockPlatform.supported &&
                  settings['appLockEnabled'] == true) {
                await requestAppLockAccess(context, platform);
                if (!context.mounted) return;
              }
              final focusVm = ref.read(focusSessionViewModelProvider);
              final result = fullRemaining
                  ? await focusVm.continueRemaining(target)
                  : await focusVm.startSmallStep(target, minutes);
              if (!context.mounted) return;
              if (result == null) {
                Navigator.pop(sheetContext);
                return;
              }
              setState(() => error = result);
            } catch (e) {
              if (context.mounted) {
                setState(() => error = 'Unable to start Small Step.');
              }
            } finally {
              if (context.mounted) setState(() => busy = false);
            }
          }

          Widget action(
            IconData icon,
            String label,
            VoidCallback? onPressed, {
            bool main = false,
          }) => Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: label,
                  child: Material(
                    color: main ? homeOrange : homeGlass,
                    shape: const CircleBorder(),
                    child: IconButton(
                      icon: Icon(icon),
                      color: main ? homeBackground : homeHighlight,
                      iconSize: main ? 38 : 24,
                      padding: EdgeInsets.all(main ? 21 : 13),
                      onPressed: onPressed,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  style: const TextStyle(fontSize: 12, color: hdsInk),
                ),
              ],
            ),
          );
          return PopScope(
            canPop: !busy,
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                habit['title']?.toString() ?? 'Habit',
                                style: const TextStyle(
                                  fontSize: 22,
                                  color: hdsInk,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                partial
                                    ? '$actual / $original min · Done (Small Step)'
                                    : '$original min · ${high ? "High" : "Low"} · ${accountabilityLabel(status)}',
                                style: const TextStyle(color: hdsMuted),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: busy
                              ? null
                              : () => Navigator.pop(sheetContext),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (!high && (pending || canRecover || partial))
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          if (!high && !partial)
                            action(
                              Icons.skip_next_rounded,
                              'Skip',
                              busy || !pending
                                  ? null
                                  : () => execute(AccountabilityAction.skip),
                            ),
                          action(
                            Icons.play_arrow_rounded,
                            partial ? 'Continue' : 'Play',
                            busy ||
                                    !AccountabilityPolicy.sameDay(
                                      target.date,
                                      DateTime.now(),
                                    )
                                ? null
                                : () {
                                    if (partial) {
                                      smallStep(0, fullRemaining: true);
                                    } else {
                                      execute(
                                        canRecover
                                            ? AccountabilityAction.recover
                                            : AccountabilityAction.start,
                                      );
                                    }
                                  },
                            main: true,
                          ),
                          if (!high && !partial)
                            action(
                              Icons.event_repeat,
                              'Reschedule',
                              busy || !pending
                                  ? null
                                  : () => execute(
                                      AccountabilityAction.reschedule,
                                    ),
                            ),
                        ],
                      ),
                    if (!high &&
                        AccountabilityPolicy.sameDay(target.date, now) &&
                        target.startAt != null &&
                        !now.isBefore(target.startAt!) &&
                        (partial ||
                            pending ||
                            status == AccountabilityStatus.missed ||
                            status == AccountabilityStatus.skipped) &&
                        (partial ? remaining >= 5 : original > 5)) ...[
                      const SizedBox(height: 24),
                      const Text(
                        'Start with something small.',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: hdsInk,
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => smallStep(5),
                        icon: const Icon(Icons.spa_outlined),
                        label: const Text('Start 5 minutes'),
                      ),
                    ],
                    if (high && pending)
                      const Text(
                        'Starts automatically at the scheduled time. App Lock requires selected apps and Android Accessibility permission.',
                        style: TextStyle(color: hdsMuted),
                      ),
                    if (high &&
                        (pending || status == AccountabilityStatus.missed) &&
                        FocusLockPlatform.supported)
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => showFocusLockSettings(context),
                        icon: const Icon(Icons.lock_outline),
                        label: const Text('App Lock settings'),
                      ),
                    if (AccountabilityPolicy.isActive(status))
                      const Text(
                        'Focus session is running. Return to the timer to manage it.',
                      ),
                    if (status == AccountabilityStatus.failed)
                      const Text('This habit failed.'),
                    if (status == AccountabilityStatus.missed &&
                        (high || !canRecover))
                      Text(
                        high
                            ? 'The scheduled High priority session was missed.'
                            : 'Full recovery has ended. Small Step may still be available.',
                      ),
                    if (error != null)
                      Text(error!, style: const TextStyle(color: Colors.red)),
                    if (busy) const LinearProgressIndicator(),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
