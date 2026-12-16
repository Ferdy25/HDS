import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../../domain/daily_insight.dart';

class DailyProgressCard extends ConsumerWidget {
  const DailyProgressCard({super.key, required this.selectedDate});
  final DateTime selectedDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(habitStorePersistenceProvider).store;
    final statusState = ref.watch(accountabilityStatusesProvider);
    final colors = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final statuses = statusState.asData?.value;
        final insight = statuses == null
            ? null
            : DailyInsight.fromStatuses(
                store
                    .habitsForDate(selectedDate)
                    .map((habit) => statusFromMap(habit, statuses)),
              );
        final (title, message, icon) = switch (insight?.suggestion) {
          DailySuggestion.plan => (
            'Plan one small habit',
            'Choose a manageable task to get started.',
            Icons.event_note_outlined,
          ),
          DailySuggestion.recover => (
            'Review missed habits',
            'Try a smaller next step or reschedule when appropriate.',
            Icons.refresh,
          ),
          DailySuggestion.continueFocus => (
            'Finish your current habit',
            'Focus on one activity before starting another.',
            Icons.timer_outlined,
          ),
          DailySuggestion.nextHabit => (
            'Take the next small step',
            'Pick one scheduled habit and start when ready.',
            Icons.play_circle_outline,
          ),
          DailySuggestion.reflect => (
            'All habits completed',
            'Review your progress. Journal reflection is optional.',
            Icons.check_circle_outline,
          ),
          DailySuggestion.review => (
            'Review your day',
            'Adjust future plans based on what worked for you.',
            Icons.track_changes,
          ),
          null => (
            'Progress unavailable',
            'Habit data remains on this device.',
            Icons.info_outline,
          ),
        };
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.track_changes, color: colors.primary, size: 25),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Daily Progress',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (insight != null)
                    Text(
                      '${insight.completed}/${insight.total}',
                      style: TextStyle(
                        color: colors.primary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                MaterialLocalizations.of(context)
                    .formatMediumDate(selectedDate),
                style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              if (insight == null)
                Text(
                  statusState.hasError
                      ? 'Progress unavailable. Habit data remains on this device.'
                      : 'Loading daily progress…',
                )
              else ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: insight.total == 0
                        ? 0.0
                        : insight.completed / insight.total,
                    minHeight: 8,
                    color: colors.primary,
                    backgroundColor: colors.surfaceContainerHighest,
                    semanticsLabel: 'Completed habits',
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    _metric(context, 'Completed', insight.completed),
                    _metric(context, 'Active', insight.active),
                    _metric(context, 'Pending', insight.pending),
                    _metric(context, 'Missed/failed', insight.missed),
                    if (insight.skipped > 0)
                      _metric(context, 'Skipped', insight.skipped),
                  ],
                ),
                const Divider(height: 22),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, color: colors.primary, size: 22),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            message,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _metric(BuildContext context, String label, int value) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$value ',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        TextSpan(
          text: label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
    style: const TextStyle(fontSize: 12),
  );
}
