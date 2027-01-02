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
        const ink = Color(0xFF20351F);
        const green = Color(0xFF426E29);
        final percent = insight == null || insight.total == 0
            ? 'N/A'
            : '${(fraction * 100).round()}%';
        final breakdown = insight != null
            ? insight.total == 0
                  ? 'No habits scheduled'
                  : '${insight.completed} Completed · ${insight.active} Active · ${insight.pending} Pending · ${insight.missed} Missed/Failed$skippedText'
            : statusState.hasError
            ? 'Progress unavailable. Habit data remains on this device.'
            : 'Loading daily progress…';
        return Semantics(
          label: insight == null
              ? 'Daily progress unavailable'
              : '${insight.completed} of ${insight.total} habits completed',
          child: Material(
            color: const Color(0xFFD9EBA1),
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: LayoutBuilder(
                builder: (context, box) {
                  final ringSize = box.maxWidth < 300 ? 76.0 : 91.0;
                  final ring = SizedBox.square(
                    dimension: ringSize,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        TweenAnimationBuilder<double>(
                          key: const ValueKey('daily-progress-ring'),
                          tween: Tween(end: fraction),
                          duration: homeReducedMotion(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 650),
                          curve: Curves.easeOutCubic,
                          builder: (context, progress, _) =>
                              CircularProgressIndicator(
                                value: progress,
                                strokeWidth: 9,
                                strokeCap: StrokeCap.round,
                                color: const Color(0xFF79AC2D),
                                backgroundColor: const Color(0xFFF4F8E5),
                              ),
                        ),
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                percent,
                                style: const TextStyle(
                                  color: ink,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                  final content = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.track_changes, size: 17, color: green),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Daily Progress',
                              style: TextStyle(
                                color: ink,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        breakdown,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 11,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 5),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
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
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Icon(icon, size: 14, color: green),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  title,
                                  style: const TextStyle(
                                    color: ink,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right,
                                size: 15,
                                color: green,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                  if (box.maxWidth < 220 ||
                      MediaQuery.textScalerOf(context).scale(14) > 25) {
                    return Column(
                      children: [ring, const SizedBox(height: 8), content],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: content),
                      const SizedBox(width: 12),
                      ring,
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
