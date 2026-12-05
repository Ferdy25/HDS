import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/accountability/data/drift_accountability_repository.dart';

void main() {
  late HdsDatabase db;
  late DriftAccountabilityRepository repository;
  late AccountabilityTarget target;

  setUp(() {
    db = HdsDatabase.forTesting(NativeDatabase.memory());

    repository = DriftAccountabilityRepository(db);

    target = AccountabilityTarget(
      occurrenceId: 'occurrence-001',
      habitId: 'habit-001',
      date: DateTime(2026, 12, 5),
      snapshot: const {'title': 'Learn Flutter', 'duration': 45},
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('Scheduled habit can start and complete', () async {
    expect(
      await repository.transition(target, AccountabilityAction.start),
      isTrue,
    );

    expect(
      await repository.transition(target, AccountabilityAction.complete),
      isTrue,
    );

    final rows = await db.select(db.habitOccurrences).get();

    expect(rows.single.status, 'completed');

    final events = await db.select(db.habitEvents).get();

    expect(events.length, 2);

    final completions = await db.select(db.habitCompletions).get();

    expect(completions.length, 1);
    expect(completions.single.completedAt, isNotNull);
  });

  test('Cannot complete before starting', () async {
    expect(
      await repository.transition(target, AccountabilityAction.complete),
      isFalse,
    );
  });

  test('Duplicate start is rejected', () async {
    await repository.transition(target, AccountabilityAction.start);

    expect(
      await repository.transition(target, AccountabilityAction.start),
      isFalse,
    );

    final events = await db.select(db.habitEvents).get();

    expect(events.length, 1);
  });

  test('Skipped habit cannot start', () async {
    expect(
      await repository.transition(target, AccountabilityAction.skip),
      isTrue,
    );

    expect(
      await repository.transition(target, AccountabilityAction.start),
      isFalse,
    );
  });
}
