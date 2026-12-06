import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/accountability.dart';
import '../viewmodels/accountability_viewmodel.dart';
import '../../../focus/data/focus_lock_platform.dart';
import '../../../focus/presentation/focus_lock_settings.dart';
import '../../../habits/presentation/widgets/habit_execution_settings.dart';
import '../../../reminder/data/habit_reminder_service.dart';

Future<void> showHabitActionMenu(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> habit,
  DateTime date,
) async {
  final vm = ref.read(accountabilityViewModelProvider);
  final reminder = ref.read(habitReminderServiceProvider);
  final target = AccountabilityTarget.fromHabit(habit, date);
  var status = await vm.repository.readStatus(target);
  if (!context.mounted) return;
  final now = DateTime.now();
  if (AccountabilityPolicy.isPending(status) &&
      AccountabilityPolicy.isDue(target, now))
    status = AccountabilityStatus.missed;
  final pending = AccountabilityPolicy.isPending(status);
  final canRecover =
      status == AccountabilityStatus.missed &&
      AccountabilityPolicy.canRecover(target, now);
  final high = target.highPriority;
  var settings = vm.persistence.store.executionSettingsFor(habit);
  var busy = false;
  String? error;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setState) {
        Future<void> execute(AccountabilityAction action) async {
          if (busy) return;
          if (high &&
              [
                AccountabilityAction.reschedule,
                AccountabilityAction.skip,
                AccountabilityAction.completeDirect,
              ].contains(action))
            return;
          setState(() {
            busy = true;
            error = null;
          });
          try {
            if (settings['appLockEnabled'] == true &&
                (action == AccountabilityAction.start ||
                    action == AccountabilityAction.recover)) {
              final problem = await FocusLockPlatform().readinessProblem();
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
                  content: const Text('Only this occurrence will be skipped.'),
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
            if (context.mounted)
              setState(
                () => error = 'Unable to update habit. Check its schedule or permissions.',
              );
          } finally {
            if (context.mounted) setState(() => busy = false);
          }
        }

        Future<void> saveSettings(Map<String, dynamic> value) async {
          if (busy || high) return;
          setState(() {
            busy = true;
            error = null;
          });
          try {
            if (!vm.persistence.store.setExecutionSettings(
              target.occurrenceId,
              target.date,
              value,
            ))
              throw StateError('Habit unavailable');
            await vm.persistence.flush();
            if (context.mounted) setState(() => settings = value);
            await reminder.sync();
          } catch (e) {
            if (context.mounted)
              setState(() => error = 'Unable to synchronize settings.');
          } finally {
            if (context.mounted) setState(() => busy = false);
          }
        }

        return PopScope(
          canPop: !busy,
          child: SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.80,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      habit['title']?.toString() ?? 'Habit',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${habit['duration']} min · ${high ? 'High' : 'Low'} · ${accountabilityLabel(status)}',
                    ),
                    const SizedBox(height: 16),
                    if (high && (pending || canRecover)) ...[
                      const Text(
                        'High priority: Focus Session and App Lock are required. No break, skip or reschedule.',
                      ),
                      if (FocusLockPlatform.supported)
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () => showFocusLockSettings(context),
                          icon: const Icon(Icons.apps),
                          label: const Text('Choose apps & permissions'),
                        ),
                    ],
                    if (!high && (pending || canRecover))
                      HabitExecutionSettings(
                        priority: 'Low',
                        values: settings,
                        enabled: !busy,
                        onChanged: saveSettings,
                      ),
                    if (pending || canRecover) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed:
                            busy ||
                                (!canRecover &&
                                    !AccountabilityPolicy.sameDay(
                                      target.date,
                                      DateTime.now(),
                                    ))
                            ? null
                            : () => execute(
                                settings['focusEnabled'] == true
                                    ? (canRecover
                                          ? AccountabilityAction.recover
                                          : AccountabilityAction.start)
                                    : AccountabilityAction.completeDirect,
                              ),
                        icon: Icon(
                          settings['focusEnabled'] == true
                              ? Icons.play_arrow
                              : Icons.check_circle_outline,
                        ),
                        label: Text(
                          settings['focusEnabled'] == true
                              ? (canRecover ? 'Start Recovery' : 'Start Habit')
                              : 'Complete Habit',
                        ),
                      ),
                      if (pending && !high) ...[
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () => execute(AccountabilityAction.reschedule),
                          icon: const Icon(Icons.edit_calendar),
                          label: const Text('Reschedule'),
                        ),
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () => execute(AccountabilityAction.skip),
                          icon: const Icon(Icons.skip_next),
                          label: const Text('Skip Habit'),
                        ),
                      ],
                    ],
                    if (AccountabilityPolicy.isActive(status))
                      const Text(
                        'Focus is running. The timer completes this habit automatically.',
                      ),
                    if (status == AccountabilityStatus.completed)
                      const Text('Habit completed.'),
                    if (status == AccountabilityStatus.skipped)
                      const Text('This occurrence was skipped.'),
                    if (status == AccountabilityStatus.failed)
                      const Text('This habit failed.'),
                    if (status == AccountabilityStatus.missed && !canRecover)
                      const Text('The recovery period has ended.'),
                    if (!high && (pending || canRecover))
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () async {
                                try {
                                  final message = await reminder
                                      .requestPermissions(exact: true);
                                  if (context.mounted)
                                    setState(() => error = message);
                                } catch (e) {
                                  if (context.mounted)
                                    setState(
                                      () => error = 'Unable to request notification permissions.',
                                    );
                                }
                              },
                        icon: const Icon(Icons.notifications_outlined),
                        label: const Text('Notification permissions'),
                      ),
                    if (error != null)
                      Text(error!, style: const TextStyle(color: Colors.red)),
                    if (busy) const LinearProgressIndicator(),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.pop(sheetContext),
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
