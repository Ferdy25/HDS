import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hds/features/focus/presentation/standalone_tool_screen.dart';
import 'package:hds/features/home/presentation/widgets/hds_dark_theme.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/accountability/data/drift_accountability_repository.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/focus/data/focus_session_providers.dart';
import 'package:hds/features/focus/data/standalone_session_repository.dart';
import 'package:hds/features/focus/domain/standalone_session.dart';
import 'package:hds/features/habits/domain/habit_execution_policy.dart';
import 'package:hds/core/sync/habit_remote_apply.dart';

void main() {
  final start = DateTime(2026, 12, 19, 9);
  AccountabilityTarget target(String priority) => AccountabilityTarget(
    occurrenceId: 'a',
    habitId: 'a',
    date: start,
    snapshot: {
      'title': 'Study',
      'priority': priority,
      'startHour': 9,
      'startMinute': 0,
      'duration': 30,
    },
  );

  test('Legacy Low always focuses, High forces all features', () {
    final low = HabitExecutionPolicy.effective({
      'focusEnabled': false,
      'reminderEnabled': false,
    }, 'Low');
    expect(low['focusEnabled'], true);
    expect(low['antiInterventionEnabled'], true);
    expect(low['reminderEnabled'], false);
    expect(low['appLockEnabled'], false);
    final high = HabitExecutionPolicy.effective({
      'focusEnabled': false,
      'reminderEnabled': false,
      'appLockEnabled': false,
    }, 'High');
    for (final name in [
      'focusEnabled',
      'reminderEnabled',
      'appLockEnabled',
      'antiInterventionEnabled',
    ]) {
      expect(high[name], true);
    }
    expect(AccountabilityPolicy.shouldAutoStart(target('Low'), start), false);
    expect(
      AccountabilityPolicy.shouldAutoStart(
        target('High'),
        start.subtract(const Duration(seconds: 1)),
      ),
      false,
    );
    expect(AccountabilityPolicy.shouldAutoStart(target('High'), start), true);
    expect(
      AccountabilityPolicy.shouldAutoStart(
        target('High'),
        start.add(const Duration(minutes: 30)),
      ),
      false,
    );
  });

  test('High late automatic start keeps scheduled deadline', () async {
    final db = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    var now = start.subtract(const Duration(seconds: 1));
    final repo = DriftAccountabilityRepository(db, clock: () => now);
    final habit = target('High');
    expect(await repo.transition(habit, AccountabilityAction.start), false);
    now = start.add(const Duration(minutes: 4));
    expect(await repo.transition(habit, AccountabilityAction.start), true);
    final session = (await FocusSessionRepository(db).watchActive().first)!;
    expect(session.startedAt, start);
    expect(session.endsAt, start.add(const Duration(minutes: 30)));
    expect(session.remainingAt(now), const Duration(minutes: 26));
    expect(
      await repo.transition(
        habit,
        AccountabilityAction.pauseFocus,
        breakUntil: now.add(const Duration(minutes: 1)),
      ),
      false,
    );
    expect(
      await repo.transition(habit, AccountabilityAction.cancelSession),
      true,
    );
  });

  test('Early break resume restores unused scheduled break exactly', () async {
    final db = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    var now = start;
    final repo = DriftAccountabilityRepository(db, clock: () => now);
    final habit = target('Low');
    expect(await repo.transition(habit, AccountabilityAction.start), true);
    now = start.add(const Duration(minutes: 10));
    expect(
      await repo.transition(
        habit,
        AccountabilityAction.pauseFocus,
        pausedAt: now,
        breakUntil: now.add(const Duration(minutes: 5)),
      ),
      true,
    );
    now = now.add(const Duration(seconds: 30));
    expect(
      await repo.transition(habit, AccountabilityAction.resumeFocus),
      true,
    );
    final session = (await FocusSessionRepository(db).watchActive().first)!;
    expect(session.breakUntil, isNull);
    expect(session.remainingAt(now), const Duration(minutes: 20));
    expect(session.endsAt, start.add(const Duration(minutes: 30, seconds: 30)));
    expect(
      await repo.transition(habit, AccountabilityAction.resumeFocus),
      false,
    );
  });

  test(
    'Native-verified High end may reconcile; ordinary expired start cannot',
    () async {
      final db = HdsDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final end = start.add(const Duration(minutes: 30));
      final repo = DriftAccountabilityRepository(
        db,
        clock: () => end.add(const Duration(seconds: 2)),
      );
      final habit = target('High');
      expect(await repo.transition(habit, AccountabilityAction.start), false);
      expect(
        await repo.transition(
          habit,
          AccountabilityAction.start,
          verifiedNativeEnd: end.subtract(const Duration(seconds: 1)),
        ),
        false,
      );
      expect(
        await repo.transition(
          habit,
          AccountabilityAction.start,
          verifiedNativeEnd: end,
        ),
        true,
      );
      expect(await repo.transition(habit, AccountabilityAction.complete), true);
    },
  );

  test('Standalone next-day and overnight schedules, elapsed stop and local persistence', () async {
    final session = StandaloneSession.scheduled(
      DateTime(2026, 12, 19, 23),
      22 * 60,
      6 * 60,
    );
    expect(session.start, DateTime(2026, 12, 20, 22));
    expect(session.end, DateTime(2026, 12, 21, 6));
    expect(session.pendingAt(start), true);
    final db = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = StandaloneFocusRepository(db);
    await repo.save(StandaloneSession(start, null));
    final restored = (await repo.watch().first)!;
    expect(restored.end, isNull);
    expect(
      restored.displayAt(start.add(const Duration(seconds: 45))),
      const Duration(seconds: 45),
    );
    expect(await db.select(db.habitOccurrences).get(), isEmpty);
    await repo.save(null);
    expect(await repo.watch().first, isNull);
  });

  testWidgets('Standalone mode switches at small device size', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          standaloneFocusProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Theme(
              data: hdsDarkTheme(context),
              child: const StandaloneToolScreen(appLock: false),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Scheduled'), findsOneWidget);
    await tester.ensureVisible(find.text('Until manually stopped'));
    await tester.tap(find.text('Until manually stopped'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Start Session'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('High legacy raw shared flags do not change on download; local review remains required', () {
    final raw = {
      'priority': 'High',
      'focusEnabled': false,
      'focusScope': 'all',
    };
    expect(
      () => HabitRemoteApply.mergePolicy(raw, null),
      throwsFormatException,
    );
    final result = HabitRemoteApply.mergePolicy(
      raw,
      null,
      approveSharedExecution: true,
    );
    expect(result['focusEnabled'], false);
    expect(
      HabitExecutionPolicy.effective(result, 'High')['focusEnabled'],
      true,
    );
    expect(HabitRemoteApply.mergePolicy(raw, result)['priority'], 'High');
  });
}
