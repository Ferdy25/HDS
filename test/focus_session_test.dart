import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/accountability/data/drift_accountability_repository.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/focus/data/focus_lock_platform.dart';
import 'package:hds/features/focus/data/focus_session_providers.dart';
import 'package:hds/features/focus/domain/focus_session.dart';
import 'package:hds/features/focus/presentation/focus_session_host.dart';

void main() {
  late HdsDatabase db;
  late DriftAccountabilityRepository repo;
  late FocusSessionRepository focus;
  late DateTime now;
  AccountabilityTarget target(String id, DateTime date) => AccountabilityTarget(
    occurrenceId: id,
    habitId: id,
    date: date,
    snapshot: const {
      'title': 'Study Flutter',
      'duration': 30,
      'startHour': 8,
      'startMinute': 0,
    },
  );
  setUp(() {
    now = DateTime(2026, 12, 5, 8);
    db = HdsDatabase.forTesting(NativeDatabase.memory());
    repo = DriftAccountabilityRepository(db, clock: () => now);
    focus = FocusSessionRepository(db);
  });
  tearDown(() async => db.close());
  test('Start persists exact focus deadline', () async {
    await repo.transition(target('a', now), AccountabilityAction.start);
    final session = (await focus.watchActive().first)!;
    expect(session.endsAt, now.add(const Duration(minutes: 30)));
  });
  test('Second focus session is rejected', () async {
    await repo.transition(target('a', now), AccountabilityAction.start);
    expect(
      await repo.transition(target('b', now), AccountabilityAction.start),
      isFalse,
    );
  });
  test(
    'Early completion is rejected including direct-complete action',
    () async {
      final habit = target('a', now);
      await repo.transition(habit, AccountabilityAction.start);
      expect(
        await repo.transition(habit, AccountabilityAction.complete),
        isFalse,
      );
      expect(
        await repo.transition(habit, AccountabilityAction.completeDirect),
        isFalse,
      );
    },
  );
  test('Deadline completion clears session and is idempotent', () async {
    final habit = target('a', now);
    await repo.transition(habit, AccountabilityAction.start);
    now = now.add(const Duration(minutes: 30));
    expect(await repo.transition(habit, AccountabilityAction.complete), isTrue);
    expect(await focus.watchActive().first, isNull);
    expect(
      await repo.transition(habit, AccountabilityAction.complete),
      isFalse,
    );
    expect(await db.select(db.habitCompletions).get(), hasLength(1));
  });
  test('Fail action is distinct from missed and completion', () async {
    final habit = target('a', now);
    await repo.transition(habit, AccountabilityAction.start);
    now = now.add(const Duration(minutes: 2));
    expect(
      await repo.transition(habit, AccountabilityAction.cancelSession),
      isTrue,
    );
    expect(await repo.readStatus(habit), AccountabilityStatus.failed);
    expect(await focus.watchActive().first, isNull);
    expect(await db.select(db.habitCompletions).get(), isEmpty);
    expect(
      (await db.select(db.habitEvents).get()).any(
        (e) => e.eventType == 'habit_session_failed',
      ),
      isTrue,
    );
  });
  test(
    'Break pauses countdown, persists extended deadline, resumes automatically',
    () async {
      final habit = target('a', now);
      final start = now;
      await repo.transition(habit, AccountabilityAction.start);
      now = now.add(const Duration(minutes: 10));
      expect(
        await repo.transition(
          habit,
          AccountabilityAction.pauseFocus,
          breakUntil: now.add(const Duration(minutes: 5)),
        ),
        isTrue,
      );
      final session = (await FocusSessionRepository(db).watchActive().first)!;
      expect(session.endsAt, start.add(const Duration(minutes: 35)));
      expect(
        session.remainingAt(now.add(const Duration(minutes: 3))),
        const Duration(minutes: 20),
      );
      expect(
        session.remainingAt(now.add(const Duration(minutes: 6))),
        const Duration(minutes: 19),
      );
      now = start.add(const Duration(minutes: 30));
      expect(
        await repo.transition(habit, AccountabilityAction.complete),
        isFalse,
      );
      now = start.add(const Duration(minutes: 35));
      expect(
        await repo.transition(habit, AccountabilityAction.complete),
        isTrue,
      );
    },
  );
  test('Break is offered only when work and break fit before next habit', () {
    final session = FocusSession(target: target('a', now), startedAt: now);
    final check = now.add(const Duration(minutes: 10));
    expect(
      session.canFitBreak(check, now.add(const Duration(minutes: 35))),
      isTrue,
    );
    expect(
      session.canFitBreak(check, now.add(const Duration(minutes: 34))),
      isFalse,
    );
  });
  test('Reschedule releases active session without completion', () async {
    final habit = target('a', now);
    await repo.transition(habit, AccountabilityAction.start);
    now = now.add(const Duration(minutes: 2));
    expect(
      await repo.transition(
        habit.withStart(600),
        AccountabilityAction.rescheduleFocus,
      ),
      isTrue,
    );
    expect(await repo.readStatus(habit), AccountabilityStatus.rescheduled);
    expect(await focus.watchActive().first, isNull);
    expect(await db.select(db.habitCompletions).get(), isEmpty);
  });
  testWidgets(
    'Focus screen and minimize tooltip are inside Navigator Overlay',
    (tester) async {
      final start = DateTime.now();
      final session = FocusSession(
        target: target('a', start),
        startedAt: start,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // Production obtains this dependency from the active workspace.
            focusLockPlatformProvider.overrideWithValue(
              const FocusLockPlatform(lease: 'test-workspace'),
            ),
            activeFocusSessionProvider.overrideWith(
              (ref) => Stream.value(session),
            ),
          ],
          child: const MaterialApp(
            home: FocusSessionHost(child: Scaffold(body: Text('Home'))),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Minimize session'), findsOneWidget);
      await tester.tap(find.byTooltip('Minimize session'));
      await tester.pump();
      expect(find.text('Home'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
