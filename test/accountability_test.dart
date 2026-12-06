import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/accountability/data/drift_accountability_repository.dart';

void main() {
  late HdsDatabase db;
  late DriftAccountabilityRepository repo;
  late DateTime now;
  late AccountabilityTarget target;
  setUp(() {
    now = DateTime(2026, 12, 5, 8);
    db = HdsDatabase.forTesting(NativeDatabase.memory());
    repo = DriftAccountabilityRepository(db, clock: () => now);
    target = AccountabilityTarget(
      occurrenceId: 'a',
      habitId: 'a',
      date: now,
      snapshot: const {
        'title': 'Study',
        'duration': 30,
        'startHour': 8,
        'startMinute': 0,
      },
    );
  });
  tearDown(() async => db.close());
  test('Focus starts and can complete when deadline passes', () async {
    expect(await repo.transition(target, AccountabilityAction.start), isTrue);
    now = now.add(const Duration(minutes: 30));
    expect(
      await repo.transition(target, AccountabilityAction.complete),
      isTrue,
    );
    expect(
      (await db.select(db.habitOccurrences).get()).single.status,
      'completed',
    );
    expect(await db.select(db.habitEvents).get(), hasLength(2));
    expect(
      (await db.select(db.habitCompletions).get()).single.completedAt,
      isNotNull,
    );
  });
  test(
    'Cannot complete focus before starting',
    () async => expect(
      await repo.transition(target, AccountabilityAction.complete),
      isFalse,
    ),
  );
  test('Duplicate start is rejected', () async {
    expect(await repo.transition(target, AccountabilityAction.start), isTrue);
    expect(await repo.transition(target, AccountabilityAction.start), isFalse);
    expect(await db.select(db.habitEvents).get(), hasLength(1));
  });
  test('Skipped habit cannot start', () async {
    expect(await repo.transition(target, AccountabilityAction.skip), isTrue);
    expect(await repo.transition(target, AccountabilityAction.start), isFalse);
  });
  test('To-do mode completes directly without focus session', () async {
    expect(
      await repo.transition(target, AccountabilityAction.completeDirect),
      isTrue,
    );
    expect(await repo.readStatus(target), AccountabilityStatus.completed);
    expect(await db.select(db.habitCompletions).get(), hasLength(1));
  });
}
