import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/accountability/data/drift_accountability_repository.dart';
import 'package:hds/features/focus/domain/focus_session.dart';
import 'package:hds/features/focus/domain/focus_lock_window.dart';

void main() {
  final start = DateTime(2026, 12, 5, 8);
  AccountabilityTarget target(String p) => AccountabilityTarget(
    occurrenceId: 'a',
    habitId: 'a',
    date: start,
    snapshot: {'priority': p, 'duration': 30, 'startHour': 8, 'startMinute': 0},
  );
  test('High blocks manual completion, skip and reschedule', () async {
    final db = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final r = DriftAccountabilityRepository(db, clock: () => start);
    for (final a in [
      AccountabilityAction.completeDirect,
      AccountabilityAction.skip,
      AccountabilityAction.reschedule,
    ]) {
      expect(await r.transition(target('High'), a), isFalse);
    }
    expect(
      await r.transition(target('High'), AccountabilityAction.start),
      isTrue,
    );
    expect(
      await r.transition(
        target('High'),
        AccountabilityAction.pauseFocus,
        breakUntil: start.add(const Duration(minutes: 1)),
      ),
      isFalse,
    );
    expect(
      await r.transition(target('High'), AccountabilityAction.rescheduleFocus),
      isFalse,
    );
    expect(
      await r.transition(target('High'), AccountabilityAction.cancelSession),
      isTrue,
    );
    expect(await r.readStatus(target('High')), AccountabilityStatus.failed);
  });
  test('Break lengths fit independently', () {
    final s = FocusSession(target: target('Low'), startedAt: start);
    final at = start.add(const Duration(minutes: 10));
    final bound = start.add(const Duration(minutes: 35));
    expect(
      s.canFitBreak(at, bound, duration: const Duration(minutes: 1)),
      isTrue,
    );
    expect(
      s.canFitBreak(at, bound, duration: const Duration(minutes: 5)),
      isTrue,
    );
    expect(
      s.canFitBreak(at, bound, duration: const Duration(minutes: 7)),
      isFalse,
    );
    expect(
      FocusSession(
        target: target('High'),
        startedAt: start,
      ).canFitBreak(at, bound),
      isFalse,
    );
  });
  test('Break measured from stop timestamp, not selection timestamp', () async {
    final db = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    var now = start;
    final r = DriftAccountabilityRepository(db, clock: () => now);
    final t = target('Low');
    await r.transition(t, AccountabilityAction.start);
    final stopped = start.add(const Duration(minutes: 10));
    now = stopped.add(const Duration(seconds: 20));
    expect(
      await r.transition(
        t,
        AccountabilityAction.pauseFocus,
        pausedAt: stopped,
        breakUntil: stopped.add(const Duration(minutes: 1)),
      ),
      isTrue,
    );
    final row = (await db.select(db.habitOccurrences).get()).single;
    expect(
      row.snapshotJson,
      contains(start.add(const Duration(minutes: 31)).toIso8601String()),
    );
  });
  test('High lock window does not expose break request', () {
    final t = AccountabilityTarget(
      occurrenceId: 'a',
      habitId: 'a',
      date: start,
      snapshot: const {
        'priority': 'High',
        'appLockEnabled': true,
        'duration': 30,
      },
    );
    final w = FocusLockWindow.fromSession(
      FocusSession(target: t, startedAt: start),
      start,
    )!;
    expect(w.toArguments()['allowBreak'], false);
  });
}
