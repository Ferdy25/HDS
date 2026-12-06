import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../habits/data/habit_store.dart';
import '../../../accountability/domain/accountability.dart';
import '../../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../../../focus/data/focus_session_providers.dart';

class DailyProgressCard extends ConsumerWidget {
  const DailyProgressCard({super.key, required this.selectedDate});
  final DateTime selectedDate;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statuses =
        ref.watch(accountabilityStatusesProvider).asData?.value ??
        const <String, AccountabilityStatus>{};
    final progress =
        ref.watch(habitFocusProgressProvider).asData?.value ??
        const <String, Map<String, dynamic>>{};
    return AnimatedBuilder(
      animation: habitStore,
      builder: (context, _) {
        final habits = habitStore.habitsForDate(selectedDate);
        final total = habits.length;
        final completed = habits.where((h) {
          final status = statusFromMap(h, statuses);
          final credited = progress[h['id']]?['creditedMinutes'] as int? ?? 0;
          return status == AccountabilityStatus.completed ||
              (AccountabilityPolicy.isActive(status) && credited > 0);
        }).length;
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0C332211),
                blurRadius: 7,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.track_changes,
                color: Color(0xFFF68B13),
                size: 27,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Daily Progress',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        Text(
                          '$completed/$total',
                          style: const TextStyle(
                            color: Color(0xFF22B63A),
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Text(' Habit', style: TextStyle(fontSize: 11)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: total == 0 ? 0.0 : completed / total,
                        minHeight: 8,
                        color: const Color(0xFF22B63A),
                        backgroundColor: const Color(0xFFE5E5E5),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '$completed of $total habits completed',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
