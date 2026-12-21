import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/home/domain/daily_insight.dart';

void main() {
  test('empty day has a planning suggestion', () {
    final result = DailyInsight.fromStatuses([]);
    expect(result.total, 0);
    expect(result.suggestion, DailySuggestion.plan);
  });
  test('active and partial progress are not completed outcomes', () {
    final result = DailyInsight.fromStatuses(AccountabilityStatus.values);
    expect(result.total, 8);
    expect(result.completed, 1);
    expect(result.active, 2);
    expect(result.pending, 2);
    expect(result.missed, 2);
    expect(result.skipped, 1);
    expect(result.suggestion, DailySuggestion.continueFocus);
  });
  test('missed work suggests review; journal never affects completion', () {
    expect(
      DailyInsight.fromStatuses([
        AccountabilityStatus.missed,
        AccountabilityStatus.scheduled,
      ]).suggestion,
      DailySuggestion.recover,
    );
    expect(
      DailyInsight.fromStatuses([AccountabilityStatus.completed]).suggestion,
      DailySuggestion.reflect,
    );
    expect(
      DailyInsight.fromStatuses([AccountabilityStatus.skipped]).suggestion,
      DailySuggestion.review,
    );
  });
}
