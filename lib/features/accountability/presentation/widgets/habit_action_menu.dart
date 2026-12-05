import '../../../reminder/data/habit_reminder_service.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/accountability.dart';
import '../viewmodels/accountability_viewmodel.dart';

Future<void> showHabitActionMenu(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> habit,
  DateTime date,
) async {
  final target = AccountabilityTarget.fromHabit(habit, date);
  final vm = ref.read(accountabilityViewModelProvider);

  var status = await vm.repository.readStatus(target);

  if (!context.mounted) return;

  final now = DateTime.now();

  if (AccountabilityPolicy.isPending(status) &&
      AccountabilityPolicy.isDue(target, now)) {
    status = AccountabilityStatus.missed;
  }

  final canRecover =
      status == AccountabilityStatus.missed &&
      AccountabilityPolicy.canRecover(target, now);

  final reminder = ref.read(habitReminderServiceProvider);
  var reminderEnabled = reminder.isEnabled(habit);

  var busy = false;
  String? error;

  await showModalBottomSheet<void>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    showDragHandle: true,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          Future<void> execute(AccountabilityAction action) async {
            if (busy) return;

            int? minutes;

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
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Skip habit?'),
                  content: const Text('Only this occurrence will be skipped.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Skip'),
                    ),
                  ],
                ),
              );

              if (confirmed != true || !context.mounted) return;
            }

            setState(() {
              busy = true;
              error = null;
            });

            try {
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
            } catch (_) {
              if (context.mounted) {
                setState(() {
                  error = 'Unable to save. Check the schedule for conflicts.';
                });
              }
            } finally {
              if (context.mounted) {
                setState(() => busy = false);
              }
            }
          }

          final pending = AccountabilityPolicy.isPending(status);

          return PopScope(
            canPop: !busy,
            child: SafeArea(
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
                    const SizedBox(height: 6),
                    Text(
                      '${habit['duration']} min - ${accountabilityLabel(status)}',
                      style: const TextStyle(color: Colors.grey),
                    ),
                    const SizedBox(height: 20),

                    if (pending) ...[
                      FilledButton.icon(
                        onPressed:
                            busy ||
                                !AccountabilityPolicy.sameDay(
                                  target.date,
                                  DateTime.now(),
                                )
                            ? null
                            : () => execute(AccountabilityAction.start),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Start Habit'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => execute(AccountabilityAction.reschedule),
                        icon: const Icon(Icons.edit_calendar),
                        label: const Text('Reschedule'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => execute(AccountabilityAction.skip),
                        icon: const Icon(Icons.skip_next_rounded),
                        label: const Text('Skip Habit'),
                      ),
                    ],

                    if (status == AccountabilityStatus.inProgress ||
                        status == AccountabilityStatus.recovery)
                      FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => execute(AccountabilityAction.complete),
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Complete Habit'),
                      ),

                    if (canRecover)
                      FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => execute(AccountabilityAction.recover),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Start Recovery'),
                      ),

                    if (status == AccountabilityStatus.missed && !canRecover)
                      const Text('The recovery period has ended.'),

                    if (status == AccountabilityStatus.completed)
                      const Text('Great job! This habit is completed.'),

                    if (status == AccountabilityStatus.skipped)
                      const Text('This occurrence was skipped.'),

                    const Divider(height: 24),

                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(
                        reminderEnabled
                            ? Icons.notifications_active_outlined
                            : Icons.notifications_off_outlined,
                      ),
                      title: const Text('Habit Reminder'),
                      subtitle: Text(
                        habit['isOccurrence'] == true
                            ? 'Applies to all occurrences'
                            : 'Notify at scheduled start time',
                      ),
                      value: reminderEnabled,
                      onChanged: busy
                          ? null
                          : (value) async {
                              setState(() {
                                busy = true;
                                error = null;
                              });

                              try {
                                await reminder.setEnabled(
                                  occurrenceId: target.occurrenceId,
                                  date: target.date,
                                  enabled: value,
                                );

                                if (!context.mounted) return;

                                setState(() {
                                  reminderEnabled = value;
                                });
                              } catch (_) {
                                if (context.mounted) {
                                  setState(() {
                                    reminderEnabled = reminder.isEnabled(habit);
                                    error =
                                        'Reminder could not be synchronized.';
                                  });
                                }
                              } finally {
                                if (context.mounted) {
                                  setState(() => busy = false);
                                }
                              }
                            },
                    ),

                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              setState(() {
                                busy = true;
                                error = null;
                              });

                              try {
                                final message = await reminder
                                    .requestPermissions(exact: true);

                                if (context.mounted) {
                                  setState(() => error = message);
                                }
                              } catch (_) {
                                if (context.mounted) {
                                  setState(() {
                                    error = 'Unable to request permissions.';
                                  });
                                }
                              } finally {
                                if (context.mounted) {
                                  setState(() => busy = false);
                                }
                              }
                            },
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Notification permissions'),
                    ),

                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(error!, style: const TextStyle(color: Colors.red)),
                    ],

                    if (busy) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                    ],

                    const SizedBox(height: 8),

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
          );
        },
      );
    },
  );
}
