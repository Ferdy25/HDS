import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../../domain/daily_insight.dart';
import 'liquid_fill_container.dart';

class DailyProgressCard extends ConsumerWidget {
  const DailyProgressCard({super.key, required this.selectedDate});
  final DateTime selectedDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(habitStorePersistenceProvider).store;
    final statusState = ref.watch(accountabilityStatusesProvider);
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
        final skippedText = insight != null && insight.skipped > 0
            ? ' · ${insight.skipped} Skipped'
            : '';
        final fraction = insight == null || insight.total == 0
            ? 0.0
            : insight.completed / insight.total;
        return Semantics(
          label: insight == null
              ? 'Daily progress unavailable'
              : '${insight.completed} of ${insight.total} habits completed',
          child: LiquidFillContainer(
            fraction: fraction,
            track: const Color(0xFF302B28),
            fill: const Color(0xFF9E4100),
            highlight: const Color(0xFFB04B00),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.track_changes,
                        color: homeHighlight,
                        size: 21,
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'Daily Progress',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      Text(
                        insight == null || insight.total == 0
                            ? '—'
                            : '${(fraction * 100).round()}%',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (insight != null)
                    Text(
                      insight.total == 0
                          ? 'No habits scheduled'
                          : '${insight.completed} Completed · ${insight.active} Active · ${insight.pending} Pending · ${insight.missed} Missed/Failed$skippedText',
                      style: const TextStyle(fontSize: 11, color: Colors.white),
                    )
                  else
                    Text(
                      statusState.hasError
                          ? 'Progress unavailable. Habit data remains on this device.'
                          : 'Loading daily progress…',
                      style: const TextStyle(fontSize: 11, color: Colors.white),
                    ),
                  const SizedBox(height: 3),
                  InkWell(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                        backgroundColor: homeGlass,
                        title: Text(
                          title,
                          style: const TextStyle(color: Colors.white),
                        ),
                        content: Text(
                          message,
                          style: const TextStyle(color: Colors.white),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text(
                              'Close',
                              style: TextStyle(color: homeHighlight),
                            ),
                          ),
                        ],
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(icon, size: 13, color: Colors.white),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right,
                          color: Colors.white,
                          size: 14,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
