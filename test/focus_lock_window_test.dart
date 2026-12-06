import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/focus/domain/focus_session.dart';
import 'package:hds/features/focus/domain/focus_lock_window.dart';

void main() {
  final start = DateTime(2026, 12, 5, 8);
  FocusSession session({bool enabled = true, DateTime? breakUntil}) =>
      FocusSession(
        target: AccountabilityTarget(
          occurrenceId: 'h1',
          habitId: 'h1',
          date: start,
          snapshot: {'duration': 30, 'appLockEnabled': enabled},
        ),
        startedAt: start,
        deadline: start.add(const Duration(minutes: 30)),
        breakUntil: breakUntil,
      );
  test('No focus session means no App Lock', () {
    expect(FocusLockWindow.fromSession(null, start), isNull);
  });
  test('App Lock requires explicit opt in', () {
    expect(FocusLockWindow.fromSession(session(enabled: false), start), isNull);
  });
  test('Break temporarily unlocks and then resumes automatically', () {
    final end = start.add(const Duration(minutes: 5));
    final lock = FocusLockWindow.fromSession(session(breakUntil: end), start)!;
    expect(lock.blocksAt(start), isFalse);
    expect(lock.blocksAt(end), isTrue);
    expect(lock.toArguments()['breakUntil'], end.millisecondsSinceEpoch);
  });
  test('Expiry removes lock even before database reconciliation', () {
    final focus = session();
    final lock = FocusLockWindow.fromSession(focus, start)!;
    expect(lock.blocksAt(start), isTrue);
    expect(lock.blocksAt(focus.endsAt), isFalse);
    expect(FocusLockWindow.fromSession(focus, focus.endsAt), isNull);
  });
}
