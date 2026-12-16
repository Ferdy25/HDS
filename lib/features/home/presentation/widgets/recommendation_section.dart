import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_providers.dart';
import '../../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../../domain/daily_insight.dart';

class RecommendationSection extends ConsumerWidget {
  const RecommendationSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(habitStorePersistenceProvider).store;
    final dateContext = ref.watch(workspaceDateProvider);
    final statusState = ref.watch(accountabilityStatusesProvider);
    return AnimatedBuilder(
      animation: Listenable.merge([store, dateContext]),
      builder: (context, _) {
        final statuses = statusState.asData?.value;
        if (statuses == null) {
          return Text(
            statusState.hasError
                ? 'Daily insights unavailable. Habit data remains on this device.'
                : 'Loading daily insights...',
          );
        }
        final habits = store.habitsForDate(dateContext.selectedDate);
        final insight = DailyInsight.fromStatuses(
          habits.map((habit) => statusFromMap(habit, statuses)),
        );
        final (title, message, icon) = switch (insight.suggestion) {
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
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Daily Insights',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFD0B9FF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${insight.completed}/${insight.total} completed · ${insight.active} active · ${insight.pending} pending',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${insight.missed} missed/failed · ${insight.skipped} skipped',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const Divider(),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, color: const Color(0xFF5630A1)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(message, style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Selected day · Local habit outcomes',
                    style: TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
