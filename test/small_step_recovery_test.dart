import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/accountability/data/drift_accountability_repository.dart';

void main() {
  final day = DateTime(2026, 12, 6, 9);
  AccountabilityTarget target(String priority, {int? small}) =>
      AccountabilityTarget(
        occurrenceId: 'a',
        habitId: 'a',
        date: day,
        snapshot: {
          'priority': priority,
          'duration': 60,
          'startHour': 9,
          'startMinute': 0,
          if (small != null) 'smallStepMinutes': small,
        },
      );
  test(
    'Small Step retains original goal and completes only on timer expiry',
    () async {
      final db = HdsDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      var now = day.add(const Duration(minutes: 10));
      final r = DriftAccountabilityRepository(db, clock: () => now);
      final small = target('Low', small: 5);
      expect(await r.transition(small, AccountabilityAction.start), true);
      expect(await r.transition(small, AccountabilityAction.complete), false);
      now = now.add(const Duration(minutes: 5));
      expect(
        await r.transition(target('Low'), AccountabilityAction.complete),
        true,
      );
      final row = (await db.select(db.habitOccurrences).get()).single;
      final s = jsonDecode(row.snapshotJson!);
      expect(row.status, 'completed');
      expect(s['completionType'], 'small_step');
      expect(s['duration'], 60);
      expect(s['actualDurationMinutes'], 5);
    },
  );
  test('High priority refuses a reduced target', () async {
    final db = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final r = DriftAccountabilityRepository(db, clock: () => day);
    expect(
      await r.transition(target('High', small: 5), AccountabilityAction.start),
      false,
    );
  });
  test('Skipped Low occurrence can recover as Small Step', () async {
    final db = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final r = DriftAccountabilityRepository(
      db,
      clock: () => day.add(const Duration(minutes: 20)),
    );
    expect(await r.transition(target('Low'), AccountabilityAction.skip), true);
    expect(
      await r.transition(
        target('Low', small: 10),
        AccountabilityAction.recover,
      ),
      true,
    );
    expect(await r.readStatus(target('Low')), AccountabilityStatus.recovery);
  });
  test(
    'Small Step cannot start before schedule or with invalid duration',
    () async {
      final db = HdsDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final r = DriftAccountabilityRepository(
        db,
        clock: () => day.subtract(const Duration(minutes: 1)),
      );
      expect(
        await r.transition(target('Low', small: 5), AccountabilityAction.start),
        false,
      );
      expect(
        await r.transition(target('Low', small: 3), AccountabilityAction.start),
        false,
      );
    },
  );

  test(
    'Small Step continuation accumulates time without changing original target',
    () async {
      final db = HdsDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      var now = day;
      final r = DriftAccountabilityRepository(db, clock: () => now);
      expect(
        await r.transition(target('Low', small: 5), AccountabilityAction.start),
        true,
      );
      now = now.add(const Duration(minutes: 5));
      expect(
        await r.transition(target('Low'), AccountabilityAction.complete),
        true,
      );
      expect(
        await r.transition(
          target('Low', small: 5),
          AccountabilityAction.recover,
        ),
        true,
      );
      now = now.add(const Duration(minutes: 5));
      expect(
        await r.transition(target('Low'), AccountabilityAction.complete),
        true,
      );
      final partial = jsonDecode(
        (await db.select(db.habitOccurrences).get()).single.snapshotJson!,
      );
      expect(partial['actualDurationMinutes'], 10);
      expect(partial['completionType'], 'small_step');
      final remaining = AccountabilityTarget(
        occurrenceId: 'a',
        habitId: 'a',
        date: day,
        snapshot: {...target('Low').snapshot, 'sessionDurationMinutes': 50},
      );
      expect(await r.transition(remaining, AccountabilityAction.recover), true);
      now = now.add(const Duration(minutes: 50));
      expect(
        await r.transition(target('Low'), AccountabilityAction.complete),
        true,
      );
      final row = (await db.select(db.habitOccurrences).get()).single;
      final full = jsonDecode(row.snapshotJson!);
      expect(row.status, 'completed');
      expect(full['duration'], 60);
      expect(full['actualDurationMinutes'], 60);
      expect(full['completionType'], 'full');
    },
  );
  test('Stopping a continuation preserves previously earned Done', () async {
    final db = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    var now = day;
    final r = DriftAccountabilityRepository(db, clock: () => now);
    expect(
      await r.transition(target('Low', small: 5), AccountabilityAction.start),
      true,
    );
    now = now.add(const Duration(minutes: 5));
    expect(
      await r.transition(target('Low'), AccountabilityAction.complete),
      true,
    );
    expect(
      await r.transition(target('Low', small: 5), AccountabilityAction.recover),
      true,
    );
    now = now.add(const Duration(minutes: 1));
    expect(
      await r.transition(target('Low'), AccountabilityAction.cancelSession),
      true,
    );
    final row = (await db.select(db.habitOccurrences).get()).single;
    expect(row.status, 'completed');
    expect(jsonDecode(row.snapshotJson!)['actualDurationMinutes'], 5);
  });
  test(
    'High cannot use continuation even if a prior Low Small Step exists',
    () async {
      final db = HdsDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      var now = day;
      final r = DriftAccountabilityRepository(db, clock: () => now);
      expect(
        await r.transition(target('Low', small: 5), AccountabilityAction.start),
        true,
      );
      now = now.add(const Duration(minutes: 5));
      expect(
        await r.transition(target('Low'), AccountabilityAction.complete),
        true,
      );
      expect(
        await r.transition(
          target('High', small: 5),
          AccountabilityAction.recover,
        ),
        false,
      );
    },
  );
  test(
    'Low can finish one remaining minute after original schedule end',
    () async {
      final db = HdsDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      var now = day;
      final r = DriftAccountabilityRepository(db, clock: () => now);
      AccountabilityTarget six({int? segment}) => AccountabilityTarget(
        occurrenceId: 'a',
        habitId: 'a',
        date: day,
        snapshot: {
          'priority': 'Low',
          'duration': 6,
          'startHour': 9,
          'startMinute': 0,
          if (segment != null) 'sessionDurationMinutes': segment,
        },
      );
      expect(
        await r.transition(six(segment: 5), AccountabilityAction.start),
        true,
      );
      now = day.add(const Duration(minutes: 5));
      expect(await r.transition(six(), AccountabilityAction.complete), true);
      now = day.add(const Duration(minutes: 7));
      expect(
        await r.transition(six(segment: 1), AccountabilityAction.recover),
        true,
      );
      now = now.add(const Duration(minutes: 1));
      expect(await r.transition(six(), AccountabilityAction.complete), true);
      final row = (await db.select(db.habitOccurrences).get()).single;
      expect(row.status, 'completed');
      expect(jsonDecode(row.snapshotJson!)['actualDurationMinutes'], 6);
      expect(jsonDecode(row.snapshotJson!)['completionType'], 'full');
    },
  );
}
